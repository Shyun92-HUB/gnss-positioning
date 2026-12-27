function test_io()
% TEST_IO  결과 파일 쓰기/읽기 왕복 검증 (sol CSV, 잔차 CSV, 메타 JSON, RTKLIB .pos).
%
%   1) 위성 표기·시각 문자열 보조 함수
%   2) 합성 해 → sol CSV → 다시 읽기: 위치 0.1 mm, 공분산 유효숫자 6자리 이내로 복원
%   3) 합성 해 → .pos → read_rtklib_pos: 위치 < 1 mm, 공분산(√ 4자리 반올림) < 1e-3 m²
%   4) 손으로 쓴 RTKLIB 예시 (xyz + week/tow, llh + UTC) 해석
%   5) SEJN 실제 실행(main_run) → 파일 생성, 다시 읽은 값 = 메모리 값

fprintf('test_io\n');
root = fileparts(fileparts(mfilename('fullpath')));
tmp = fullfile(tempdir, 'gnss_test_io');
if ~isfolder(tmp), mkdir(tmp); end

% ---- 1) 보조 함수
sats = [sat_id('G', (1:32)'); sat_id('R', 24); sat_id('E', 36); sat_id('C', 63); sat_id('J', 7)];
s = sat_str(sats);
back = cellfun(@(q) sat_id(q(1), str2double(q(2:3))), s);
check(isequal(back, sats) && strcmp(s{5}, 'G05') && strcmp(s{end}, 'J07'), ...
    'sat_str ↔ sat_id 왕복 (G01..G32, R24, E36, C63, J07)');
t = gpst_str([2447 2447], [172800 172859.9996], 'rtklib');
fprintf('  %s / %s\n', t{:});
check(strcmp(t{1}, '2026/12/01 00:00:00.000') && strcmp(t{2}, '2026/12/01 00:01:00.000'), ...
    'GPST 문자열: week 2447 tow 172800 = 2026-12-01, 59.9996 s → 반올림해 00:01:00.000');

% ---- 2) 합성 해 → sol CSV 왕복
rng(3);
r0 = [-3110081.5340, 4082094.0969, 3775023.5958];
N = 4;
sol = empty_sol(N);
sol.week(:) = 2447; sol.tow = 172800 + 30 * (0:N-1)';
for k = 1:N
    sol.x(k, :) = r0 + randn(1, 3) * 3;
    A = randn(3); P = A * A' + diag([1 2 4]);
    sol.Pxyz(k, :, :) = P;
    sol.clk(k) = -2.5 + k; sol.Pclk(k) = 5.3;
    sol.ns(k) = 7 + k; sol.dop(k, :) = [2.6 2.2 1.1 1.9];
    sol.ssr(k) = 0.123; sol.dof(k) = 4; sol.iter(k) = 3;
    sol.valid(k) = true; sol.q(k) = 5; sol.stat{k} = 'ok';
end
sol.vel(2, :) = [0.01 -0.02 0.003];
sol.x(3, :) = NaN; sol.Pxyz(3, :, :) = NaN; sol.valid(3) = false; sol.q(3) = 0; sol.stat{3} = 'lack';
f = fullfile(tmp, 'syn_sol.csv');
write_sol_csv(f, sol);
s2 = read_sol_csv(f);
q = sol; q.isb_sys = 'E'; q.isb = ones(numel(sol.tow), 1); q.ztd = nan(numel(sol.tow), 2); g = [tempname '.csv']; write_sol_csv(g, q); q = read_sol_csv(g); delete(g);
check(~isfield(q, 'ztd') && isequaln(q, s2), 'SPP 의 시스템 간 Bias, RTK 의 대류권 상태가 있어도 PPP 열을 만들지 않음');
ok = [1 2 4];
dx = max(max(abs(s2.x(ok, :) - sol.x(ok, :))));
dP = 0;
for k = ok
    P1 = reshape(sol.Pxyz(k, :, :), 3, 3); P2 = reshape(s2.Pxyz(k, :, :), 3, 3);
    dP = max(dP, norm(P1 - P2) / norm(P1));
end
fprintf('  sol CSV 왕복: 위치 최대차 %.1e m, 공분산 상대차 %.1e, 속도 %.1e m/s\n', dx, dP, ...
    max(abs(s2.vel(2, :) - sol.vel(2, :))));
check(dx < 1e-4 && dP < 1e-6, 'sol CSV 왕복: 위치 < 0.1 mm, 공분산(ENU 저장 → ECEF 복원) 상대오차 < 1e-6');
check(isequal(s2.stat, sol.stat) && isequal(s2.valid, sol.valid) && all(isnan(s2.x(3, :))) ...
    && all(isnan(s2.nis)) && isequal(s2.tow, sol.tow), '상태 문자열·유효 플래그·NaN·시각 보존');

% ---- 3) 합성 해 → .pos → read_rtklib_pos
cfg = load_config('config/sejn_spp_lsq.json', root);
f = fullfile(tmp, 'syn.pos');
write_pos(f, sol, cfg, []);
p = read_rtklib_pos(f);
dx = max(max(abs(p.x - sol.x(ok, :))));
dP = 0;
for j = 1:numel(ok)
    dP = max(dP, max(max(abs(reshape(p.Pxyz(j, :, :), 3, 3) - reshape(sol.Pxyz(ok(j), :, :), 3, 3)))));
end
fprintf('  .pos 왕복: %d/%d epoch 기록(무효 제외), 위치 최대차 %.1e m, 공분산 최대차 %.1e m²\n', ...
    numel(p.tow), N, dx, dP);
check(numel(p.tow) == 3 && isequal(p.tow, sol.tow(ok)) && all(p.q == 5), ...
    '.pos: 무효 epoch 는 RTKLIB 처럼 기록하지 않음, 시각·Q 보존');
check(dx < 1e-3 && dP < 1e-3, '.pos 왕복: 위치 < 1 mm, 공분산 < 1e-3 m² (sdn 등 4자리 반올림 한계)');

% ---- 4) 손으로 쓴 RTKLIB 예시
f = fullfile(tmp, 'xyz_week.pos');
write_text(f, {
    '% program   : RTKPOST ver.2.4.3 b34'
    '%  GPST                      x-ecef(m)      y-ecef(m)      z-ecef(m)   Q  ns   sdx(m)   sdy(m)   sdz(m)  sdxy(m)  sdyz(m)  sdzx(m) age(s)  ratio'
    '2447 172830.000  -3110081.5340   4082094.0969   3775023.5958   5   8   1.0000   2.0000   3.0000   0.5000  -0.4000   0.3000   0.00    0.0'});
p = read_rtklib_pos(f);
Pexp = [1 0.25 0.09; 0.25 4 -0.16; 0.09 -0.16 9];
check(strcmp(p.posfmt, 'xyz') && p.week == 2447 && p.tow == 172830 && norm(p.x - r0) < 1e-9 ...
    && max(max(abs(reshape(p.Pxyz(1, :, :), 3, 3) - Pexp))) < 1e-12 && p.ns == 8, ...
    'RTKLIB xyz + week/tow 형식: 위치, 공분산(sqvar 역변환 c = s|s|), 위성 수');
f = fullfile(tmp, 'llh_utc.pos');
llh = ecef2llh(r0);
write_text(f, {
    '%  UTC                   latitude(deg) longitude(deg)  height(m)   Q  ns   sdn(m)   sde(m)   sdu(m)  sdne(m)  sdeu(m)  sdun(m) age(s)  ratio'
    sprintf('2026/12/01 00:00:00.000 %14.9f %14.9f %10.4f   5   9   1.0000   1.0000   2.0000   0.0000   0.0000   0.0000   0.00    0.0', ...
        llh(1) * 180 / pi, llh(2) * 180 / pi, llh(3))});
p = read_rtklib_pos(f);
check(strcmp(p.timesys, 'UTC') && p.tow == 172818 && norm(p.x - r0) < 1e-3, ...
    'RTKLIB llh + UTC 형식: UTC 00:00:00 → GPST tow 172818 (윤초 18 s), 위치 < 1 mm');

% ---- 5) SEJN 실제 실행
if ~isfile(fullfile(root, 'data', 'raw', 'daily', 'SEJN00KOR_R_20263350000_01D_30S_MO.crx'))
    fprintf('  [skip] 데이터 없음\n'); return;
end
cfgs = {'config/sejn_spp_lsq.json', 'config/sejn_spp_ekf.json'};
for c = 1:numel(cfgs)
    [sol, res, ~, files] = main_run(cfgs{c});
    s2 = read_sol_csv(files.sol_csv);
    v = sol.valid;
    dx = max(max(abs(s2.x(v, :) - sol.x(v, :))));
    nres = numel(strsplit(strtrim(fileread(files.res_csv)), newline)) - 1;
    meta = jsondecode(fileread(files.meta_json));
    p = read_rtklib_pos(files.pos);
    [~, ia] = ismember(p.tow, sol.tow);
    dpos = max(sqrt(sum((p.x - sol.x(ia, :)).^2, 2)));
    fprintf('  파일 크기: sol %.0f kB, res %.0f kB, meta %.1f kB, pos %.0f kB\n', ...
        fsize(files.sol_csv), fsize(files.res_csv), fsize(files.meta_json), fsize(files.pos));
    check(numel(s2.tow) == numel(sol.tow) && dx < 1e-4 && nres == numel(res.v) ...
        && meta.summary.n_epoch == numel(sol.tow) && numel(p.tow) == sum(v) && dpos < 1e-3, ...
        '%s: sol CSV(%d행)·res CSV(%d행)·meta·pos(%d행) 가 메모리 결과와 일치', ...
        cfgs{c}, numel(s2.tow), nres, numel(p.tow));
end
show_head(files.sol_csv, 3);
show_head(files.res_csv, 3);
show_head(files.pos, 3, true);
end

% ------------------------------------------------------------------------
function sol = empty_sol(N)
sol.week = zeros(N, 1); sol.tow = zeros(N, 1);
sol.x = nan(N, 3); sol.vel = nan(N, 3); sol.clk = nan(N, 1);
sol.Pxyz = nan(N, 3, 3); sol.Pclk = nan(N, 1);
sol.ns = zeros(N, 1); sol.valid = false(N, 1); sol.stat = repmat({''}, N, 1);
sol.dop = nan(N, 4); sol.q = zeros(N, 1);
sol.ssr = nan(N, 1); sol.dof = nan(N, 1); sol.iter = zeros(N, 1);
sol.nis = nan(N, 1); sol.nis_dof = nan(N, 1); sol.nrej = zeros(N, 1); sol.reinit = false(N, 1);
end

function write_text(f, lines)
fid = fopen(f, 'w'); fprintf(fid, '%s\n', lines{:}); fclose(fid);
end

function kb = fsize(f)
d = dir(f); kb = d.bytes / 1024;
end

function show_head(f, n, skip_comment)
if nargin < 3, skip_comment = false; end
L = strsplit(fileread(f), newline);
if skip_comment
    i = find(startsWith(L, '%  GPST'), 1);
    L = L(i:end);
end
[~, nm, ex] = fileparts(f);
fprintf('  --- %s%s (앞 %d행) ---\n', nm, ex, n);
for k = 1:min(n, numel(L))
    fprintf('  %s\n', strtrim(L{k}));
end
end
