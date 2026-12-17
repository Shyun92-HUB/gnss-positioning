function test_multi_gnss()
% TEST_MULTI_GNSS  다중 GNSS 1단계 (Galileo, QZSS) 검사.
%
%   1) 시스템·신호 계획: sat_sys, signal_plan 시스템별 주파수와 IF 계수 (E1+E5b), signal_rows
%   2) 상태 배치: state_map(…, 'GE') 의 시스템별 시계(LSQ)·ISB(EKF), rcv_clock 의 위성별 시계 열
%   3) lsq_solve: 위성이 없는 시스템의 시계 열(전부 0)을 빼고 풀고 자유도 = m − (쓴 상태 수)
%   4) 궤도력: GEJ 로 읽어도 GPS 위치·시계가 G 만 읽을 때와 비트 단위로 같음, Galileo I/NAV·AOD 선택 규칙
%   5) Galileo 방송궤도 vs CODE 정밀궤도 (+ ANTEX PCO, E1/E5b IF 위상중심): SISRE (데이터 있을 때)
%   6) SEJN G+E SPP: GPS 만 쓸 때보다 위성 수·수평 정확도, ISB 안정성 (LSQ, EKF)
%   7) RTKLIB 2.4.3 G+E (navsys = 9) 와 비교: nav_compat = "rtklib" 로 대부분 1 mm 이내, 기본 설정과의 차이 설명
%      RTKLIB 결과 만들기:
%        c = load_config('config/sejn_spp_lsq.json'); c.systems = {'G'; 'E'};
%        write_rtklib_conf('data/rtklib/sejn_spp_ge_rtklib.conf', c)
%        rnx2rtkp -k data/rtklib/sejn_spp_ge_rtklib.conf -o data/rtklib/sejn_spp_ge.pos <SEJN .rnx> <BRDC MN .rnx>
%   8) G+E+J: QZSS 시계 처리 (qzss_isb), RTKLIB navsys = 25 (c.systems = {'G';'E';'J'}, sejn_spp_gej.pos) 와 비교
%   9) Galileo BGD: 방송 BGD vs CODE OSB 참값, BGD 유무·레코드 선택에 따른 SEJN E1 잔차 (README 7.11.6)

fprintf('test_multi_gnss\n');
root = fileparts(fileparts(mfilename('fullpath')));
C = gnss_const();

% ---- 1) 시스템·신호 계획
[s, p] = sat_sys([5; 33; 60; 96; 159; 200]);
check(isequal(s', 'GRECJ ') && isequal(p', [5 1 1 1 1 0]), 'sat_sys: G R E C J 구간과 PRN, 범위 밖은 공백·0');
cs = struct('systems', {{'G'; 'E'}}, 'signals', struct('G', {{'C1C'; 'C2W'}}, 'E', {{'C1X'; 'C7X'}}), 'freq_mode', 'dual');
sp = signal_plan(cs);
fe = sp.by.E.freq; ce = sp.by.E.coef;
fprintf('  E1+E5b IF: f = %.3f / %.3f MHz, coef = [%.4f %.4f], amp %.3f\n', fe / 1e6, ce, sp.by.E.amp);
check(isequal(sp.sys, 'GE') && abs(fe(2) - C.f_E5b) < 1 && abs(sum(ce) - 1) < 1e-12 && ...
    abs(sum(ce ./ fe.^2)) < 1e-30, 'signal_plan: Galileo 둘째 주파수 = E5b, IF 계수 합 1, 전리층 1차 항 소거');
check(isequal(sp.codes, {'C1C', 'C2W'}) && abs(sp.freq(2) - C.f_L2) < 1, 'signal_plan: 최상위 필드는 첫 시스템(GPS) 값 (예전 코드 호환)');
[fr, co, ~, ~, kn] = signal_rows(sp, [3; 65; 160]);
check(abs(fr(1, 2) - C.f_L2) < 1 && abs(fr(2, 2) - C.f_E5b) < 1 && isequal(kn', [true true false]) && all(isnan(co(3, :))), ...
    'signal_rows: 위성마다 자기 시스템의 주파수, 계획에 없는 시스템(QZSS)은 NaN');
try
    signal_plan(struct('systems', {{'E'}}, 'signals', struct('E', 'C2X'), 'freq_mode', 'single')); ok = false;
catch
    ok = true;
end
check(ok, 'signal_plan: Galileo 에 없는 대역(C2X) → 오류');

% ---- 2) 상태 배치
sl = state_map('lsq', [], [], 'GE');
se = state_map('ekf', struct('dynamics', 'pv'), [], 'GE');
check(sl.n == 5 && isequal(sl.sysclk, [4 5]) && se.n == 9 && se.isb == 9, 'state_map: LSQ [r, clkG, clkE] n=5, EKF pv [r, v, clk, drift, ISB_E] n=9');
x = (1:9)'; [cd, Hc, ok] = rcv_clock(x, se, [3; 70; 160]);
check(isequal(cd(1:2)', [7, 7 + 9]) && isequal(find(Hc(2, :)), [7 9]) && isequal(ok', [true true false]), ...
    'rcv_clock (EKF): GPS = clk, Galileo = clk + ISB, 상태에 없는 QZSS 는 사용 안 함');
g1 = state_map('lsq'); [cd1, Hc1] = rcv_clock((1:4)', g1, [1; 2]);
check(isequal(cd1', [4 4]) && isequal(Hc1, [0 0 0 1; 0 0 0 1]), 'rcv_clock (GPS 만): 예전과 같이 x(4)');

% ---- 3) lsq_solve: 위성 없는 시스템
rng(3);
G = randn(8, 3); G = G ./ vecnorm(G, 2, 2);
xt = [10; -5; 3; 100; 0];
fun = @(xx) lin_model(xx, xt, G);
[xh, Ph, info] = lsq_solve(fun, zeros(5, 1), struct('max_iter', 10, 'tol_m', 1e-6));
fprintf('  LSQ (Galileo 시계 열 0): dof %d, unobs %s, |dx| %.2e\n', info.dof, mat2str(info.unobs), norm(xh(1:4) - xt(1:4)));
check(info.converged && info.dof == 8 - 4 && isequal(info.unobs, 5) && xh(5) == 0 && all(Ph(5, :) == 0) && ...
    norm(xh(1:4) - xt(1:4)) < 1e-6, 'lsq_solve: 전부 0 인 열은 풀이에서 빼고 x·P 그대로 0, 자유도 m − 4');

% ---- 4) 궤도력
fn = fullfile(root, 'data', 'raw', 'daily', 'BRDC00IGS_R_20263350000_01D_MN.rnx');
if ~isfile(fn)
    fprintf('  [skip] BRDC MN 항법 파일 없음 (4~7 생략)\n'); return;
end
nG = read_rinex_nav(fn);
nA = read_rinex_nav(fn, struct('systems', 'GEJ'));
nE = sum(nA.eph.sys == 'E'); nJ = sum(nA.eph.sys == 'J');
fprintf('  궤도력: G %d, GEJ %d (E %d 레코드 / %d 위성, J %d)\n', numel(nG.eph.sat), numel(nA.eph.sat), nE, ...
    numel(unique(nA.eph.sat(nA.eph.sys == 'E'))), nJ);
w = 2447; t0 = 172800 + 3600 * 5 + 17; s = (1:32)';
[r1, d1] = eph2posclk(nG.eph, select_eph(nG.eph, s, w, t0), w, t0);
[r2, d2] = eph2posclk(nA.eph, select_eph(nA.eph, s, w, t0), w, t0);
ok = isfinite(d1);
check(sum(nA.eph.sys == 'G') == numel(nG.eph.sat) && isequal(r1(ok, :), r2(ok, :)) && isequal(d1(ok), d2(ok)), ...
    'GEJ 로 읽어도 GPS 궤도력·위치·시계가 G 만 읽은 것과 비트 단위로 같음');
gal = sat_id('E', (1:36)');
iI = select_eph(nA.eph, gal, w, t0, [], 'inav');
iF = select_eph(nA.eph, gal, w, t0, [], 'fnav');
e = nA.eph; hI = iI > 0; hF = iF > 0;
check(all(bitand(e.src(iI(hI)), 512) > 0) && all(bitand(e.src(iF(hF)), 256) > 0), ...
    'select_eph: I/NAV 는 data source 비트 9, F/NAV 는 비트 8 레코드만');
tq = w * 604800 + t0;
check(all(e.week(iI(hI)) * 604800 + e.toe(iI(hI)) < tq) && all(tq - (e.week(iI(hI)) * 604800 + e.toe(iI(hI))) <= 14400), ...
    'select_eph: Galileo 는 toe < t (AOD > 0), |t − toe| ≤ 14400 s (RTKLIB seleph)');
check(abs(sisa_variance(3.12) - 2.96^2) < 1e-9 && sisa_variance(-1) == 500^2, ...
    'sisa_variance: SISA 3.12 m → 지수 106 → σ 2.96 m (RTKLIB sisa_index), NAPA → 500 m');

% ---- 5) Galileo vs CODE 정밀궤도
pd = fullfile(root, 'data', 'products');
f_sp3 = arrayfun(@(d) fullfile(pd, sprintf('COD0OPSFIN_2026%03d0000_01D_05M_ORB.SP3', d)), 334:336, 'UniformOutput', false);
f_atx = fullfile(root, 'data', 'antex', 'igs20.atx');
if all(cellfun(@isfile, f_sp3)) && isfile(f_atx)
    [sis, rad, n] = gal_vs_sp3(nA.eph, read_sp3(f_sp3), f_atx);
    fprintf('  Galileo I/NAV vs CODE SP3 (+PCO, E1/E5b IF): 반경 평균 %+.3f m, SISRE RMS %.3f m (n = %d)\n', rad, sis, n);
    check(n > 2000 && abs(rad) < 0.5 && sis < 0.5, 'Galileo 방송궤도 SISRE < 0.5 m, 반경 편향 < 0.5 m (PCO 보정 후)');
else
    fprintf('  [skip] CODE SP3 / ANTEX 없음\n');
end

% ---- 6) SEJN G+E SPP
f_obs = fullfile(root, 'data', 'raw', 'daily', 'SEJN00KOR_R_20263350000_01D_30S_MO.crx');
if ~isfile(f_obs)
    fprintf('  [skip] SEJN RINEX 3 관측 없음\n'); return;
end
R = struct();
for est = {'lsq', 'ekf'}
    for sy = {'G', 'GE'}
        c = load_config(['config/sejn_spp_' est{1} '.json'], root);
        c.systems = cellstr(sy{1}')'; c.output.name = '';
        evalc('sol = run_positioning(c);');
        v = sol.valid;
        en = ecef2enu(sol.x(v, :), c.data.ref_xyz(:)');
        r.hrms = sqrt(mean(sum(en(:, 1:2).^2, 2))); r.urms = sqrt(mean(en(:, 3).^2));
        r.ns = mean(sol.ns(v)); r.nv = sum(v); r.sol = sol;
        R.([est{1} '_' sy{1}]) = r;
        fprintf('  %s %-2s: 유효 %d, 위성 %.1f, 수평 RMS %.3f m, 수직 RMS %.3f m', upper(est{1}), sy{1}, r.nv, r.ns, r.hrms, r.urms);
        if numel(sy{1}) > 1
            fprintf(', ISB_E 평균 %.2f m 표준편차 %.2f m, 위성 G %.1f / E %.1f', mean(sol.isb(v), 'omitnan'), ...
                std(sol.isb(v), 'omitnan'), mean(sol.ns_sys(v, :)));
        end
        fprintf('\n');
    end
end
L = R.lsq_GE; K = R.ekf_GE;
check(L.nv == 2880 && K.nv == 2880, 'G+E SPP: LSQ·EKF 모두 2880 epoch 전부 해');
check(L.ns > R.lsq_G.ns + 5 && L.hrms < R.lsq_G.hrms && K.hrms < R.ekf_G.hrms, ...
    'G+E: 위성 5개 이상 늘고 수평 RMS 가 GPS 만보다 작음 (LSQ, EKF)');
check(std(L.sol.isb, 'omitnan') < 0.5 && std(K.sol.isb, 'omitnan') < 0.5, ...
    'ISB_E (Galileo − GPS 수신기 시계) 하루 표준편차 < 0.5 m (거의 상수)');

% ---- 7) RTKLIB G+E 비교
f_rt = fullfile(root, 'data', 'rtklib', 'sejn_spp_ge.pos');
if ~isfile(f_rt)
    fprintf('  [skip] RTKLIB G+E 결과 없음 (%s)\n', f_rt); return;
end
rt = read_rtklib_pos(f_rt);
c = load_config('config/sejn_spp_lsq.json', root);
ref = c.data.ref_xyz(:)';
c.systems = {'G'; 'E'}; c.output.name = ''; c.nav_compat = 'rtklib';
evalc('solc = run_positioning(c);');
lab = {'nav_compat = "rtklib"', '기본 nav_compat = "none"'};
sols = {solc, L.sol};
d3 = cell(1, 2);
for k = 1:2
    so = sols{k};
    [tf, j] = ismember(round(so.tow * 10), round(rt.tow * 10));
    m = tf & so.valid;
    d = ecef2enu(so.x(m, :), ref) - ecef2enu(rt.x(j(m), :), ref);
    d3{k} = sqrt(sum(d.^2, 2));
    fprintf('  vs RTKLIB G+E (%s): 공통 %d / RTKLIB %d, 평균 E/N/U %+.4f %+.4f %+.4f m, 3D 최대 %.4f m, 위성 수 같음 %.1f%%\n', ...
        lab{k}, sum(m), numel(rt.tow), mean(d), max(d3{k}), 100 * mean(so.ns(m) == rt.ns(j(m))));
end
fprintf('  nav_compat = "rtklib": 3D 차이 < 1 mm 인 epoch %.1f%%, 나머지는 같은 키 궤도력의 af0 반올림 차 (nav_rtklib_uniq 머리말)\n', ...
    100 * mean(d3{1} < 1e-3));
check(mean(d3{1} < 1e-3) > 0.8 && max(d3{1}) < 0.05, ...
    'nav_compat = "rtklib": RTKLIB G+E 와 80%% 이상 epoch 에서 3D 차이 < 1 mm, 최대 < 5 cm (Galileo 모델 구현 일치)');
check(max(d3{2}) < 0.5 && median(d3{2}) < 0.1, ...
    '기본 설정: 차이는 RTKLIB 의 BGD·중복 궤도력 처리 차이만큼 (최대 < 0.5 m, 중앙값 < 0.1 m)');

% ---- 8) QZSS 추가 (G+E+J): 시계 처리
%   RTKLIB 2.4.3 pntpos 는 QZSS 에 시계 상태를 따로 두지 않는다 (GPS 시계 공유).
%   기본(qzss_isb = true)은 QZSS 시계(ISB_J)를 따로 추정한다.
f_rj = fullfile(root, 'data', 'rtklib', 'sejn_spp_gej.pos');
if ~isfile(f_rj)
    fprintf('  [skip] RTKLIB G+E+J 결과 없음 (%s, navsys = 25)\n', f_rj); return;
end
rj = read_rtklib_pos(f_rj);
c = load_config('config/sejn_spp_lsq.json', root);
c.systems = {'G'; 'E'; 'J'}; c.output.name = '';
cases = {'none', true; 'none', false; 'rtklib', false};
dj = cell(1, 3); sj = cell(1, 3);
for k = 1:3
    c.nav_compat = cases{k, 1}; c.qzss_isb = cases{k, 2};
    evalc('so = run_positioning(c);');
    v = so.valid; en = ecef2enu(so.x(v, :), ref);
    [tf, j] = ismember(round(so.tow * 10), round(rj.tow * 10)); m = tf & v;
    d = ecef2enu(so.x(m, :), ref) - ecef2enu(rj.x(j(m), :), ref);
    dj{k} = sqrt(sum(d.^2, 2)); sj{k} = so;
    fprintf('  G+E+J nav_compat %-6s qzss_isb %d: 유효 %d, 위성 J %.1f, 수평 RMS %.3f, 높이 평균 %+.2f RMS %.3f m | vs RTKLIB U 평균 %+.3f, 3D 최대 %.3f m, < 1 mm %.1f%%\n', ...
        cases{k, 1}, cases{k, 2}, sum(v), mean(so.ns_sys(v, 3)), sqrt(mean(sum(en(:, 1:2).^2, 2))), mean(en(:, 3)), ...
        sqrt(mean(en(:, 3).^2)), mean(d(:, 3)), max(dj{k}), 100 * mean(dj{k} < 1e-3));
end
isbj = sj{1}.isb(sj{1}.valid, 2);
fprintf('  ISB_J (QZSS − GPS) 평균 %.2f m, 표준편차 %.2f m\n', mean(isbj, 'omitnan'), std(isbj, 'omitnan'));
check(all(cellfun(@(q) sum(q.valid), sj) == 2880) && isequal(sj{1}.isb_sys, 'EJ') && isequal(sj{2}.isb_sys, 'E'), ...
    'G+E+J: 모든 경우 2880 epoch 해, qzss_isb 에 따라 ISB 상태 E·J / E');
check(mean(dj{3} < 1e-3) > 0.8 && max(dj{3}) < 0.05, ...
    'nav_compat = "rtklib", qzss_isb = false: RTKLIB G+E+J 와 80%% 이상 epoch 에서 < 1 mm, 최대 < 5 cm');
check(max(dj{1}) > 0.5, '기본(QZSS 시계 별도)은 RTKLIB 과 다름: QZSS − GPS 편향을 RTKLIB 은 위치로 흡수');

% ---- 9) Galileo BGD 검증 (README 7.11.6)
%   (a) 방송 BGD(E1,E5a) vs CODE OSB 로 만든 참값: 위성 간 차이가 작으면 값·부호가 맞다
%   (b) 기준좌표에서 E1 잔차: BGD 를 빼지 않으면 잔차가 커져야 한다 (ICD: dts_E1 = dts − BGD)
f_osb = fullfile(root, 'data', 'products', 'COD0OPSFIN_20263350000_01D_01D_OSB.BIA');
if ~isfile(f_osb)
    fprintf('  [skip] CODE OSB 없음 (9 생략)\n'); return;
end
osb = nan(36, 2);                                     % C1X, C5X [ns]
T = cellstr(readlines(f_osb));
for k = 1:numel(T)
    tk = regexp(T{k}, '^ OSB\s+\S+\s+E(\d\d)\s+(C1X|C5X)\s+\S+\s+\S+\s+ns\s+(\S+)', 'tokens', 'once');
    if isempty(tk), continue; end
    osb(str2double(tk{1}), 1 + strcmp(tk{2}, 'C5X')) = str2double(tk{3});
end
bt = (osb(:, 1) - osb(:, 2)) / (1 - (C.f_E1 / C.f_E5a)^2);      % 참 BGD(E1,E5a) = (b1 − b5)/(1 − γ) [ns]
bb = nan(36, 1); e = nA.eph;
for p = 1:36
    r = find(e.sat == sat_id('E', p) & bitand(e.src, 512) > 0);
    if ~isempty(r), bb(p) = median(e.tgd(r)) * 1e9; end
end
dd = bb - bt; dd = dd(isfinite(dd));
fprintf('  BGD(E1,E5a) 방송 − OSB 참값: 평균 %+.2f ns (기준 차, 공통), 위성 간 표준편차 %.2f ns, 참값 크기 최대 %.1f ns (%d 기)\n', ...
    mean(dd), std(dd), max(abs(bt)), numel(dd));
check(numel(dd) >= 20 && std(dd) < 1, '방송 BGD 는 CODE OSB 참값과 위성 간 1 ns 안에서 맞음 (값·부호)');
co = load_config('config/sejn_spp_lsq.json', root); co.systems = {'E'};
ob = read_rinex_obs(co.data.obs, struct('systems', 'E', 'codes', struct('E', {{'C1X'}})));
spE = signal_plan(co); smE = state_map('lsq', [], [], 'E');
nR = nav_rtklib_uniq(nA);
vv = cell(1, 3);
for jj = 1:8:numel(ob.ep_tow)
    k = ob.epoch_idx == jj;
    ep = struct('week', ob.ep_week(jj), 'tow', ob.ep_tow(jj), 'sat', ob.sat(k), 'P', ob.val(k, 1), 'sp', spE);
    s1 = sat_posclk(ep.week, ep.tow, ep.sat, ep.P, nA);
    s0 = s1; s0.tgd(:) = 0;
    s2 = sat_posclk(ep.week, ep.tow, ep.sat, ep.P, nR);
    svs = {s1, s0, s2};
    for q = 1:3
        [v, ~, Rm] = meas_model_spp([ref'; 0], smE, ep, svs{q}, nA, co);
        w = 1 ./ diag(Rm);
        vv{q} = [vv{q}; v - sum(w .* v) / sum(w)];   % epoch 공통 수신기 시계 제거
    end
end
rr = cellfun(@rms, vv);
fprintf('  SEJN E1 잔차 RMS (기준좌표, 시계 제거): 고른 레코드 BGD %.3f, BGD 없음 %.3f, 첫 레코드 BGD (RTKLIB) %.3f m\n', rr);
check(rr(2) > 1.5 * rr(1) && abs(rr(3) - rr(1)) < 0.05, ...
    'E1 잔차: BGD 를 빼면 1.5 배 이상 커짐 (ICD 식·부호 확인), 고른 레코드와 첫 레코드 BGD 는 5 cm 안에서 같음');
end

% ------------------------------------------------------------------------
function [v, H, R, mi] = lin_model(x, xt, G)
% 선형 측정: 8 개 GPS 위성, Galileo 위성 없음 (5번째 상태 열 = 0)
H = [-G, ones(size(G, 1), 1), zeros(size(G, 1), 1)];
v = H * (xt - x);
R = eye(size(G, 1));
mi = struct('sat', (1:size(G, 1))', 'az', zeros(size(G, 1), 1), 'el', ones(size(G, 1), 1));
end

function [sis, rad, n] = gal_vs_sp3(e, sp, f_atx)
% Galileo I/NAV 방송궤도·시계 vs SP3 (위성 질량중심) + ANTEX PCO 의 E1/E5b IF 위상중심.
% SISRE = √((dR − c·dT)² + (dA² + dC²)/49),  dT 는 epoch 마다 평균을 뺀 시계 차 (기준 시각 차 제거)
C = gnss_const();
j0 = find(sp.tow == 172800 & sp.week == 2447, 1);
sa = read_antex_sat(f_atx, sp.week(j0), sp.tow(j0));
gal = sat_id('E', (1:36)');
f1 = C.f_E1; f7 = C.f_E5b; a1 = f1^2 / (f1^2 - f7^2); a2 = -f7^2 / (f1^2 - f7^2);
X = []; EP = [];
for j = j0:3:j0 + 287
    idx = select_eph(e, gal, sp.week(j), sp.tow(j), [], 'inav');
    [rb, db] = eph2posclk(e, idx, sp.week(j), sp.tow(j));
    ok = idx > 0; ok(ok) = e.health(idx(ok)) == 0;
    for i = find(ok)'
        ss = gal(i); rr = squeeze(sp.pos(j, ss, :))';
        if any(isnan(rr)) || ~sa(ss).found || isnan(sp.clk(j, ss)), continue; end
        vv = (squeeze(sp.pos(j + 1, ss, :))' - rr) / sp.dt;
        P1 = sa(ss).pco(strcmp(sa(ss).code, 'E01'), :); P2 = sa(ss).pco(strcmp(sa(ss).code, 'E07'), :);
        d = sat_ant_off(rr, sun_pos_ecef(sp.week(j), sp.tow(j)), cat(3, P1, P2));
        er = rr / norm(rr); ec = cross(rr, vv); ec = ec / norm(ec); ea = cross(ec, er);
        de = rb(i, :) - (rr + a1 * d(:, :, 1) + a2 * d(:, :, 2));
        X = [X; de * er', de * ea', de * ec', db(i) - sp.clk(j, ss)]; %#ok<AGROW>
        EP = [EP; j]; %#ok<AGROW>
    end
end
for j = unique(EP)'
    m = EP == j; X(m, 4) = X(m, 4) - mean(X(m, 4));
end
sis = sqrt(mean((X(:, 1) - C.c * X(:, 4)).^2 + (X(:, 2).^2 + X(:, 3).^2) / 49));
rad = mean(X(:, 1));
n = size(X, 1);
end
