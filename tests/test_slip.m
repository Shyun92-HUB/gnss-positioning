function test_slip()
% TEST_SLIP  사이클 슬립 검출 (detect_slip): LLI, GF, MW(TurboEdit), 공백.
%
% 1) 실데이터(SEJN RINEX 3, CNJU RINEX 2.11, 30 s, 하루)에서 원인별 검출 수,
%    슬립 아닌 epoch 의 GF 선형 예측 잔차 분포와 MW 검출 비율 (오경보 상한)
% 2) 인위 슬립 삽입: 슬립 없는 연속 구간 가운데에 (ΔN₁, ΔN₂) 를 더해 'gf' 와 'turboedit' 비교
%    이론: ΔGF = λ₁ΔN₁ − λ₂ΔN₂,  ΔMW = ΔN₁ − ΔN₂ [WL cycle]
%      (1,0) 190 mm / 1,  (0,1) −244 mm / −1,  (1,1) −54 mm / 0 (GF 경계, MW 못 봄),
%      (9,7) 3 mm / 2,  (4,3) 29 mm / 1,  (5,4) −25 mm / 1  → GF 는 못 보고 MW 만 볼 수 있음
% 3) LLI 만 있는 경우(단일 주파수), 공백 후 재등장

fprintf('test_slip\n');
root = fileparts(fileparts(mfilename('fullpath')));
if ~isfile(fullfile(root, 'data', 'raw', 'daily', 'SEJN00KOR_R_20263350000_01D_30S_MO.crx'))
    fprintf('  [skip] 데이터 없음\n'); return;
end
C = gnss_const();
lam = [C.lambda_L1, C.lambda_L2];
def = jsondecode(fileread(fullfile(root, 'config', 'default.json')));
opt = def.rtk;                                  % 기본값 = turboedit
optg = opt; optg.slip_method = 'gf';
fprintf('  설정: GF 임계 %.2f m, MW k = %g, σ 하한 %.2f (초기 %.2f, n < %d), 망각 τ %g s\n', opt.slip_gf_m, ...
    opt.slip_mw_k, opt.slip_mw_sig_min, opt.slip_mw_sig_init, opt.slip_mw_min_n, opt.slip_mw_tau_s);
codes = {'C1C', 'L1C', 'C2W', 'L2W'};
files = {'SEJN', fullfile(root, 'data', 'raw', 'daily', 'SEJN00KOR_R_20263350000_01D_30S_MO.crx');
         'CNJU', fullfile(root, 'data', 'raw', 'daily', 'CNJU3350.26o')};

% ---- 1) 실데이터 (turboedit)
fprintf('  관측소  위성·epoch  처음보임  공백  LLI   GF   MW | GF 예측 잔차(슬립 아님, 고도 ≥ 15°) [mm] 95%%  99.9%%  최대 | MW 검출/epoch (고도 ≥ 15°)\n');
D = struct();
for k = 1:size(files, 1)
    obs = read_rinex_obs(files{k, 2}, struct('systems', 'G', 'codes', {codes}));
    P = obs.val(:, [1 3]); L = obs.val(:, [2 4]); lli = obs.lli(:, [2 4]);
    t = (obs.ep_week(obs.epoch_idx) - obs.ep_week(1)) * 604800 + obs.ep_tow(obs.epoch_idx);
    st = []; src = zeros(numel(obs.sat), 1); dgf = nan(numel(obs.sat), 1);
    first = find([true; diff(obs.epoch_idx) ~= 0]); last = [first(2:end) - 1; numel(obs.epoch_idx)];
    for j = 1:numel(first)
        r = first(j):last(j);
        [~, st, info] = detect_slip(st, t(r(1)), obs.sat(r), L(r, :), P(r, :), lli(r, :), lam, opt);
        src(r) = info.src; dgf(r) = info.dgf;
    end
    [~, ia] = unique(obs.sat, 'first');
    first_seen = sum(src(ia) == 3);
    el = sat_elev(obs, root);
    hi = src == 0 & isfinite(dgf) & el >= 15;
    a = abs(dgf(hi)) * 1e3;
    q = el >= 15 & all(isfinite(L) & L ~= 0, 2);
    mwr = sum(src == 4 & q) / sum(q);
    fprintf('  %-6s %9d %8d %6d %5d %4d %4d | %33.1f %6.1f %5.1f | %d / %d = %.5f\n', files{k, 1}, ...
        sum(any(isfinite(L) & L ~= 0, 2)), first_seen, sum(src == 3) - first_seen, sum(src == 1), sum(src == 2), ...
        sum(src == 4), pctl(a, 95), pctl(a, 99.9), max(a), sum(src == 4 & q), sum(q), mwr);
    D(k).obs = obs; D(k).L = L; D(k).P = P; D(k).src = src; D(k).t = t; D(k).dgf = dgf; D(k).el = el; D(k).mwr = mwr;
end
check(all(arrayfun(@(d) pctl(abs(d.dgf(d.src == 0 & isfinite(d.dgf) & d.el >= 15)), 99.9) < opt.slip_gf_m, D)), ...
    '고도각 15° 이상에서 슬립 아닌 epoch 의 GF 예측 잔차 99.9%% 값 < 임계값 0.05 m');
check(all([D.mwr] < 1e-3), ...
    'MW 검출(GF·LLI 가 못 본 것) 비율 < 0.1 %% / 위성·epoch (실제 슬립 포함 → 오경보율의 상한)');

% ---- 2) 인위 슬립 삽입 (SEJN·CNJU, 고도각 ≥ 15°, turboedit 기준 슬립 없는 연속 구간)
pairs = [1 0; 0 1; 1 1; -1 -1; 2 2; 9 7; 4 3; 5 4];
methods = {optg, opt}; mname = {'gf', 'turboedit'};
R = zeros(size(pairs, 1), 2, 2); FA = zeros(2, 1); NE = 0;
segs = {};
for k = 1:numel(D)
    sg = clean_segments(D(k), 40);
    segs = [segs, cellfun(@(r) struct('k', k, 'r', r), sg, 'uni', 0)]; %#ok<AGROW>
end
fprintf('  인위 슬립 삽입: 연속 구간 %d개 (40 epoch 이상, 고도각 ≥ 15°, 두 관측소), 구간 가운데에 삽입\n', numel(segs));
fprintf('   (ΔN₁, ΔN₂)  ΔGF [mm]  ΔMW [cyc] |  gf: 검출  정확 epoch | turboedit: 검출  정확 epoch (원인 GF / MW)\n');
for p = 1:size(pairs, 1)
    cnt = zeros(2, 2); why = zeros(1, 2);
    for q = 1:numel(segs)
        d = D(segs{q}.k); rows = segs{q}.r;
        Lq = d.L(rows, :); Pq = d.P(rows, :);
        kk = floor(numel(rows) / 2);
        Lq(kk:end, 1) = Lq(kk:end, 1) + pairs(p, 1);
        Lq(kk:end, 2) = Lq(kk:end, 2) + pairs(p, 2);
        for m = 1:2
            st = []; flag = false(numel(rows), 1); sr = zeros(numel(rows), 1);
            for j = 1:numel(rows)
                [s, st, inf1] = detect_slip(st, d.t(rows(j)), d.obs.sat(rows(j)), Lq(j, :), Pq(j, :), [NaN NaN], lam, methods{m});
                flag(j) = any(s) && j > 1; sr(j) = inf1.src;
            end
            cnt(m, 1) = cnt(m, 1) + flag(kk);
            cnt(m, 2) = cnt(m, 2) + (flag(kk) && ~any(flag(kk + 1:end)));
            if m == 2 && flag(kk), why = why + [sr(kk) == 2, sr(kk) == 4]; end
            % 오경보: 삽입 전 구간(1 .. kk−1) 만 센다 (삽입 뒤는 지연 검출과 구별이 어려움)
            FA(m) = FA(m) + sum(flag(2:kk - 1));
            if m == 1, NE = NE + (kk - 2); end
        end
    end
    R(p, :, :) = reshape(cnt / numel(segs), 1, 2, 2);
    fprintf('   (%3d, %3d) %9.1f  %8d  |     %6.3f   %6.3f     |       %6.3f   %6.3f      (%d / %d)\n', pairs(p, 1), pairs(p, 2), ...
        1e3 * (lam(1) * pairs(p, 1) - lam(2) * pairs(p, 2)), pairs(p, 1) - pairs(p, 2), ...
        R(p, 1, 1), R(p, 1, 2), R(p, 2, 1), R(p, 2, 2), why(1), why(2));
end
FA = FA / size(pairs, 1); NE = NE / size(pairs, 1);
fprintf('  삽입 전 구간 오경보: gf %d, turboedit %d (위성·epoch %d 중)\n', FA(1), FA(2), NE);
dth = abs(lam(1) * pairs(:, 1) - lam(2) * pairs(:, 2));
dwl = abs(pairs(:, 1) - pairs(:, 2));
big = dth > 2 * opt.slip_gf_m; small = dth < opt.slip_gf_m;
check(all(R(big, 1, 1) == 1) && all(R(big, 1, 2) == 1) && all(R(small, 1, 1) < 0.5), ...
    'gf: |ΔGF| > 0.1 m 슬립은 모두 정확한 epoch 에서 검출, (9,7)·(4,3)·(5,4) 는 못 찾음 (이론과 같음)');
check(all(R(big, 2, 1) == 1) && all(R(:, 2, 1) >= R(:, 1, 1)), ...
    'turboedit: |ΔGF| > 0.1 m 슬립 모두 검출, 모든 경우 검출률 ≥ gf');
check(all(R(small & dwl == 2, 2, 1) >= 0.9) && all(R(small & dwl == 1, 2, 1) >= 0.5), ...
    'turboedit: GF 가 못 보는 슬립 중 ΔWL = 2 (9,7) 는 90 %% 이상, ΔWL = 1 (4,3)·(5,4) 는 50 %% 이상 검출 (MW)');
check(FA(2) / NE < 1e-3, 'turboedit: 삽입 전 구간 오경보율 < 0.1 %%');
fprintf('  (1,1) 은 ΔWL = 0 이라 MW 로 못 보고, |ΔGF| 54 mm 가 GF 임계값 50 mm 경계라 검출률이 잡음에 좌우됨\n');

% ---- 3) 단일 주파수(LLI 만), 공백
st = [];
[s1, st] = detect_slip(st, 0, 5, 1e7, [], NaN, lam(1), opt);
[s2, st] = detect_slip(st, 30, 5, 1e7 + 10, [], 0, lam(1), opt);
[s3, st] = detect_slip(st, 60, 5, 1e7 + 20, [], 1, lam(1), opt);
[s4, st] = detect_slip(st, 90, 5, 1e7 + 30, [], 2, lam(1), opt);
[s5, ~, i5] = detect_slip(st, 300, 5, 1e7 + 40, [], 0, lam(1), opt);
check(s1 && ~s2 && s3 && s4 && s5 && i5.src == 3, ...
    '단일 주파수: 처음 보임 → 슬립, LLI 0 → 없음, LLI bit0(1)·bit1(2) → 슬립, 210 s 공백(> 150 s) → 슬립');

% ---- 4) LLI 확인 (slip_lli = 'verify'), 합성 1 s 이중 주파수 한 위성
%   1 s 실데이터에서 본 형태: 약한 위성에서 L2(또는 L1)가 몇 초 빠졌다가 LLI 표시와 함께 돌아온다.
%   표시만 있고 실제 슬립이 없으면 유지, 실제 슬립이면 (GF 또는 MW 로) 슬립이어야 한다.
optv = opt; optv.slip_lli = 'verify';
optr = opt; optr.slip_lli = 'reset';
fprintf('  LLI 확인 (verify, 합성 1 s): 경우                          슬립(L1 L2)  유지  미룸\n');
cases = {
  % 이름,                                 빠지는 주파수, 표시 주파수, (ΔN₁, ΔN₂), 기대 슬립
  'L2 3 s 빠짐 → 표시와 함께 복귀, 슬립 없음', 2, 2, [0 0], false
  'L2 3 s 빠짐 → 복귀, 실제 (0,1) 슬립',       2, 2, [0 1], true
  'L1 3 s 빠짐, L2 에 표시 → 복귀, 슬립 없음',  1, 2, [0 0], false
  'L1 빠짐, L2 표시 → 복귀, 실제 (1,0) 슬립',   1, 2, [1 0], true
  'L2 빠짐 → 복귀, (9,7) 슬립 (GF 3 mm)',       2, 2, [9 7], true
  'L2 빠짐 → 복귀, (1,1) 슬립 (MW 0)',          2, 2, [1 1], true
  'L2 빠짐 → 복귀, (4,3) 슬립 (GF 29 mm)',      2, 2, [4 3], true};
ok = true;
for k = 1:size(cases, 1)
    [sl, kept, held] = verify_case(optv, lam, cases{k, 2}, cases{k, 3}, cases{k, 4});
    fprintf('    %-44s  %d %d          %d     %d\n', cases{k, 1}, sl(1), sl(2), kept, held);
    if cases{k, 5}
        ok = ok && any(sl) && ~kept;
    else
        ok = ok && ~any(sl) && kept && held;
    end
end
check(ok, 'verify: 표시만 있으면 미뤘다가 유지, 실제 슬립 (0,1)(1,0)(9,7)(1,1)(4,3) 은 모두 슬립');
sl = verify_case(optr, lam, 2, 2, [0 0]);
check(sl(2), 'reset: 같은 표시 → 바로 슬립 (RTKLIB 과 같음)');

% ---- 5) 'lli' (LLI 만), 'gf_mw' (LLI 를 보지 않음): 같은 합성 자료
%   표시만 있는 경우: lli 는 슬립, gf_mw 는 유지.  표시 없이 실제 슬립만 있는 경우: lli 는 놓치고 gf_mw 는 찾는다
%   L2 가 3 s 빠진 사이의 (0,1) 슬립도 gf_mw 는 이력을 유지했다가 찾아야 한다
opl = opt; opl.slip_method = 'lli'; opm = opt; opm.slip_method = 'gf_mw';
dNs = [1 0; 0 1; 9 7; 4 3; 1 1];
f1 = method_case(opl, lam, true, [0 0], false); f2 = method_case(opm, lam, true, [0 0], false);
m1 = false(5, 1); m2 = m1; m3 = m1;
for k = 1:5
    m1(k) = method_case(opl, lam, false, dNs(k, :), false); m2(k) = method_case(opm, lam, false, dNs(k, :), false);
    m3(k) = method_case(opm, lam, false, dNs(k, :), true);
end
check(f1 && ~f2, 'LLI 표시만 있을 때: lli 는 슬립, gf_mw 는 무시');
check(~any(m1) && all(m2), '표시 없는 실제 슬립 5가지: lli 는 모두 놓치고 gf_mw 는 모두 찾음');
check(all(m3) && ~method_case(opm, lam, false, [0 0], true), 'gf_mw: L2 가 3 s 빠진 사이의 슬립도 찾고, 슬립이 없으면 유지');
end

function s = method_case(opt, lam, flag, dN, drop)
% 1 s 이중 주파수 한 위성 120 epoch, 100번째에 LLI 표시(flag)나 슬립 dN. drop: 97~99 번째에 L2 가 빠짐.  s: 100번째 이후 슬립 검출 여부
rng(3); st = []; s = false; N = [1000 2000];
for k = 1:120
    if k == 100, N = N + dN; end
    r = 2.2e7 + 500 * k; I = 3 + 1e-3 * k; g = [1, (lam(2) / lam(1))^2];
    L = (r - g * I) ./ lam + N + 0.003 * randn(1, 2); P = r + g * I + 0.1 * randn(1, 2);
    if drop && k >= 97 && k < 100, L(2) = NaN; P(2) = NaN; end
    q = [0 0]; if flag && k == 100, q = [1 1]; end
    [z, st] = detect_slip(st, k, 5, L, P, q, lam, opt);
    if k >= 100, s = s || any(z); end
end
end

function [slip_any, kept, held] = verify_case(opt, lam, drop_f, flag_f, dN)
% 합성 위성: 60 s 연속 → drop_f 주파수가 3 s 빠짐 (그동안 flag_f 쪽에 표시가 날 수 있음) → 복귀 epoch 에 표시 + dN
c = 299792458; f = c ./ lam; g = (f(1) / f(2))^2;
st = []; slip_any = false(1, 2); kept = false; held = false;
for t = 0:70
    rho = 2.2e7 + 300 * t; I1 = 5 + 2e-4 * t;                 % 거리, L1 전리층 [m] (천천히 변함)
    N = [100 80] + (t >= 64) * dN;
    L = [(rho - I1) / lam(1) + N(1), (rho - g * I1) / lam(2) + N(2)];
    P = [rho + I1, rho + g * I1] + 0.3 * sin(0.7 * t + [0 1]);   % 결정적 코드 잡음 (MW σ 추정용)
    lli = [0 0];
    if t >= 61 && t <= 63, L(drop_f) = NaN; P(drop_f) = NaN; end
    if t == 61 && drop_f ~= flag_f, lli(flag_f) = 1; end         % 빠진 동안 남은 주파수에 표시
    if t == 64, lli(flag_f) = 1; end                              % 복귀 epoch 표시
    [s, st, inf1] = detect_slip(st, t, 7, L, P, lli, lam, opt);
    if t >= 61
        slip_any = slip_any | s;
        kept = kept | inf1.lli_kept;
        held = held | any(inf1.hold);
    end
end
if drop_f == flag_f, held = true; end      % 복귀 epoch 에 바로 확인 (미룰 필요 없음)
end

% ========================================================================
function segs = clean_segments(d, minlen)
% 위성별로 슬립 표시 없이(src = 0, 첫 행 제외) 30 s 간격으로 이어지는 고도각 ≥ 15° 구간 (코드·위상 모두 있음)
segs = {};
for s = unique(d.obs.sat)'
    r = find(d.obs.sat == s & all(isfinite(d.L) & d.L ~= 0 & isfinite(d.P) & d.P ~= 0, 2) & d.el >= 15);
    if numel(r) < minlen, continue; end
    brk = [true; diff(d.t(r)) > 31 | d.src(r(2:end)) ~= 0];
    b = [find(brk); numel(r) + 1];
    for q = 1:numel(b) - 1
        rr = r(b(q):b(q + 1) - 1);
        if numel(rr) >= minlen, segs{end + 1} = rr; end %#ok<AGROW>
    end
end
end

function el = sat_elev(obs, root)
% 관측 행별 위성 고도각 [deg] (헤더 근사 좌표, 방송 궤도력)
nav = read_rinex_nav(fullfile(root, 'data', 'raw', 'daily', 'BRDC00IGS_R_20263350000_01D_MN.rnx'));
rr = obs.header.approx_xyz(:)';
el = nan(numel(obs.sat), 1);
first = find([true; diff(obs.epoch_idx) ~= 0]); last = [first(2:end) - 1; numel(obs.epoch_idx)];
P = obs.val(:, 1);
for j = 1:numel(first)
    r = first(j):last(j);
    i = obs.epoch_idx(r(1));
    sv = sat_posclk(obs.ep_week(i), obs.ep_tow(i), obs.sat(r), P(r), nav);
    k = sv.ok;
    [~, e] = sat_azel(sv.rs(k, :), rr);
    el(r(k)) = e * 180 / pi;
end
end

function v = pctl(x, p)
x = sort(x(isfinite(x)));
if isempty(x), v = NaN; return; end
v = x(max(1, ceil(p / 100 * numel(x))));
end
