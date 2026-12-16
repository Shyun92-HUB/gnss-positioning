function test_glonass()
% TEST_GLONASS  다중 GNSS 3단계 (GLONASS G1 SPP) 검사.
%
%   1) 신호 계획: G1 FDMA 위성별 주파수 1602 + 0.5625k MHz, G1/G2 IF 계수가 k 와 무관, FDMA+CDMA 이중 주파수 거부
%   2) 궤도력: UTC → GPST (+윤초), 채널 번호, GRJ… 로 읽어도 GPS 는 비트 단위로 같음
%   3) 궤도 적분: 앞으로 적분한 뒤 되돌아오면 처음 상태, 이웃 궤도력 겹침, 같은 거리면 새 레코드 선택
%   4) GLONASS 방송궤도 vs CODE 정밀궤도 (SISRE)
%   5) SEJN R, G+R, G+R+E+C SPP (LSQ, EKF)
%   6) RTKLIB 2.4.3 비교 (nav_compat = "rtklib"): G+R (navsys 5) 은 모든 epoch 1 mm 이내, G+R+E+C (navsys 45)
%      RTKLIB 결과 만들기:
%        c = load_config('config/sejn_spp_lsq.json'); c.systems = {'G'; 'R'};   % 또는 {'G'; 'R'; 'E'; 'C'}
%        write_rtklib_conf('data/rtklib/sejn_spp_gr_rtklib.conf', c)
%        rnx2rtkp -k data/rtklib/sejn_spp_gr_rtklib.conf -o data/rtklib/sejn_spp_gr.pos <SEJN .rnx> <BRDC MN .rnx>

fprintf('test_glonass\n');
root = fileparts(fileparts(mfilename('fullpath')));
C = gnss_const();

% ---- 1) 신호 계획
sp = signal_plan(struct('systems', {{'G'; 'R'}}, 'signals', struct('G', 'C1C', 'R', 'C1C'), 'freq_mode', 'single'));
sp.glo_frq = (-7:19)';                     % 시험용 채널: R01 → k = −7, R08 → k = 0
[fr, ~, isc, ~, kn] = signal_rows(sp, sat_id(repmat('R', 3, 1), [1; 8; 14]));
check(abs(fr(1) - (C.f_G1 - 7 * C.df_G1)) < 1 && abs(fr(2) - C.f_G1) < 1 && abs(isc(1) - (C.f_L1 / fr(1))^2) < 1e-12 && all(kn), ...
    'signal_rows: G1 FDMA 주파수 1602 + 0.5625k MHz (k: 궤도력 채널), 전리층 배율 (f_L1/f_G1k)²');
sp0 = sp; sp0 = rmfield(sp0, 'glo_frq');
fr0 = signal_rows(sp0, sat_id('R', 1));
check(isnan(fr0), 'signal_rows: 채널을 모르면 주파수 NaN');
sd = signal_plan(struct('systems', {{'R'}}, 'signals', struct('R', {{'C1C'; 'C2C'}}), 'freq_mode', 'dual'));
k = [-7 0 6]; f1 = C.f_G1 + C.df_G1 * k; f2 = C.f_G2 + C.df_G2 * k;
cf = f1.^2 ./ (f1.^2 - f2.^2);
check(max(abs(cf - sd.coef(1))) < 1e-12, 'G1/G2 IF 계수는 채널 k 와 무관 (f1/f2 = 9/7)');
try
    signal_plan(struct('systems', {{'R'}}, 'signals', struct('R', {{'C1C'; 'C3Q'}}), 'freq_mode', 'dual')); ok = false;
catch
    ok = true;
end
check(ok, 'signal_plan: FDMA(G1) + CDMA(G3) 이중 주파수 → 오류');

% ---- 2) 궤도력
fn = fullfile(root, 'data', 'raw', 'daily', 'BRDC00IGS_R_20263350000_01D_MN.rnx');
if ~isfile(fn)
    fprintf('  [skip] BRDC MN 항법 파일 없음\n'); return;
end
nG = read_rinex_nav(fn);
nA = read_rinex_nav(fn, struct('systems', 'GREJC'));
g = nA.geph;
fprintf('  GLONASS 궤도력: %d 레코드 (사본 제거 전 %d), %d 위성, 건강 이상 %d, 윤초 %d s\n', numel(g.sat), g.n_raw, ...
    numel(unique(g.sat)), sum(g.svh ~= 0), nA.leap_sec);
check(all(mod(g.toe - nA.leap_sec, 1800) == 900), 'UTC → GPST: tb (UTC hh:15, hh:45) + 윤초 18 s');
kc = nA.glo_frq(isfinite(nA.glo_frq));
check(all(kc >= -7 & kc <= 6) && numel(kc) >= 20, '채널 번호 k ∈ [−7, 6]');
w = 2447; t0 = 172800 + 3600 * 5 + 17; s = (1:32)';
[r1, d1] = eph2posclk(nG.eph, select_eph(nG.eph, s, w, t0), w, t0);
[r2, d2] = eph2posclk(nA.eph, select_eph(nA.eph, s, w, t0), w, t0);
ok = isfinite(d1);
check(isequal(r1(ok, :), r2(ok, :)) && isequal(d1(ok), d2(ok)), 'GREJC 로 읽어도 GPS 위치·시계가 G 만 읽은 것과 비트 단위로 같음');

% ---- 3) 궤도 적분
i1 = find(g.svh == 0, 1);
gb = g;
[ra, da] = geph2posclk(g, i1, g.week(i1), g.toe(i1) + 900);
h = 1e-2;                                  % 중앙차분 속도. 1 ms 로 하면 두 적분의 걸음 배치 차이(~1e-5 m)가
                                           % 2h 로 나뉘어 속도 오차가 커지고 왕복 3 cm 가 된다 (10 ms: 1 mm)
gb.pos(i1, :) = ra;
gb.vel(i1, :) = (geph2posclk(g, i1, g.week(i1), g.toe(i1) + 900 + h) - geph2posclk(g, i1, g.week(i1), g.toe(i1) + 900 - h)) / (2 * h);
gb.toe(i1) = g.toe(i1) + 900;
rb = geph2posclk(gb, i1, g.week(i1), g.toe(i1));
fprintf('  적분 왕복 (+900 s → −900 s): 위치 차 %.3f m, 시계 %.3f ns\n', norm(rb - g.pos(i1, :)), (da + g.taun(i1)) * 1e9);
check(norm(rb - g.pos(i1, :)) < 0.01, 'RK4 적분: 900 s 앞으로 갔다 되돌아오면 처음 위치 (< 1 cm)');
dmax = 0;
for sq = unique(g.sat)'
    ii = find(g.sat == sq & g.svh == 0);
    for m = 1:numel(ii) - 1
        ta = g.week(ii(m)) * 604800 + g.toe(ii(m)); tb = g.week(ii(m + 1)) * 604800 + g.toe(ii(m + 1));
        if tb - ta ~= 1800, continue; end
        tm = ta + 900; wm = floor(tm / 604800);
        dmax = max(dmax, norm(geph2posclk(g, ii(m), wm, tm - wm * 604800) - geph2posclk(g, ii(m + 1), wm, tm - wm * 604800)));
    end
end
fprintf('  이웃 궤도력 위치 차 (가운데 시각, 건강 정상): 최대 %.2f m\n', dmax);
check(dmax < 10, '이웃 궤도력 위치 차 < 10 m (시각·적분식이 틀리면 km 단위)');
q = find(g.sat == g.sat(i1));
p = find(diff(g.week(q) * 604800 + g.toe(q)) == 1800, 1);   % 30분 떨어진 이웃 레코드 한 쌍
j = select_geph(g, g.sat(i1), g.week(q(p + 1)), g.toe(q(p + 1)) - 900);   % 두 레코드의 정확히 가운데
check(j == q(p + 1), 'select_geph: 두 레코드와 같은 거리면 새 레코드 (RTKLIB seleph 와 같음)');

% ---- 4) vs CODE 정밀궤도
pd = fullfile(root, 'data', 'products');
f_sp3 = arrayfun(@(d) fullfile(pd, sprintf('COD0OPSFIN_2026%03d0000_01D_05M_ORB.SP3', d)), 334:336, 'UniformOutput', false);
f_atx = fullfile(root, 'data', 'antex', 'igs20.atx');
if all(cellfun(@isfile, f_sp3)) && isfile(f_atx)
    [sis, radc, radp, n] = glo_vs_sp3(g, read_sp3(f_sp3), f_atx);
    fprintf('  GLONASS 방송 vs CODE SP3: 반경 평균 %+.3f m (질량중심), %+.3f m (G1 PCO 더함), SISRE %.3f m (n = %d)\n', radc, radp, sis, n);
    check(n > 2000 && sis < 5, 'GLONASS 방송궤도·시계 SISRE < 5 m');
else
    fprintf('  [skip] CODE SP3 / ANTEX 없음\n');
end

% ---- 5) SEJN SPP
f_obs = fullfile(root, 'data', 'raw', 'daily', 'SEJN00KOR_R_20263350000_01D_30S_MO.crx');
if ~isfile(f_obs)
    fprintf('  [skip] SEJN RINEX 3 관측 없음\n'); return;
end
R = struct();
for est = {'lsq', 'ekf'}
    for sy = {'G', 'R', 'GR', 'GEC', 'GREC'}
        if strcmp(est{1}, 'ekf') && ~any(strcmp(sy{1}, {'GEC', 'GREC'})), continue; end
        c = load_config(['config/sejn_spp_' est{1} '.json'], root);
        c.systems = cellstr(sy{1}')'; c.output.name = '';
        evalc('sol = run_positioning(c);');
        v = sol.valid; en = ecef2enu(sol.x(v, :), c.data.ref_xyz(:)');
        r.hrms = sqrt(mean(sum(en(:, 1:2).^2, 2))); r.urms = sqrt(mean(en(:, 3).^2)); r.umean = mean(en(:, 3));
        r.ns = mean(sol.ns(v)); r.nv = sum(v); r.sol = sol;
        R.([est{1} '_' sy{1}]) = r;
        fprintf('  %s %-4s: 유효 %d, 위성 %4.1f (%s), 수평 RMS %.3f, 높이 평균 %+.2f RMS %.3f m', upper(est{1}), sy{1}, r.nv, ...
            r.ns, strtrim(num2str(mean(sol.ns_sys(v, :), 1), '%.1f ')), r.hrms, r.umean, r.urms);
        if ~isempty(sol.isb_sys)
            fprintf(', ISB %s 평균 %s / 표준편차 %s m', sol.isb_sys, strtrim(num2str(mean(sol.isb(v, :), 1, 'omitnan'), '%.2f ')), ...
                strtrim(num2str(std(sol.isb(v, :), 0, 1, 'omitnan'), '%.2f ')));
        end
        fprintf('\n');
    end
end
check(R.lsq_GR.nv == 2880 && R.lsq_GREC.nv == 2880 && R.ekf_GREC.nv == 2880 && R.lsq_R.nv > 2500, ...
    'G+R, G+R+E+C: 2880 epoch 전부 해, GLONASS 단독 (위성 6 개 안팎) 2500 epoch 이상');
check(R.lsq_R.hrms < 6 && R.lsq_GREC.hrms < 1.0, 'GLONASS 단독 수평 RMS < 6 m, G+R+E+C < 1 m');
fprintf('  참고: GLONASS 를 더하면 수평 RMS 가 오히려 커진다 (G %.3f → G+R %.3f, G+E+C %.3f → G+R+E+C %.3f m). RTKLIB 도 같다.\n', ...
    R.lsq_G.hrms, R.lsq_GR.hrms, R.lsq_GEC.hrms, R.lsq_GREC.hrms);

% ---- 6) RTKLIB 비교
ref = c.data.ref_xyz(:)';
D = struct();
cases = {'GR', 'sejn_spp_gr.pos', 5; 'GREC', 'sejn_spp_grec.pos', 45};
for q = 1:2
    f_rt = fullfile(root, 'data', 'rtklib', cases{q, 2});
    if ~isfile(f_rt)
        fprintf('  [skip] RTKLIB 결과 없음 (%s, navsys = %d)\n', f_rt, cases{q, 3}); continue;
    end
    rt = read_rtklib_pos(f_rt);
    c = load_config('config/sejn_spp_lsq.json', root);
    c.systems = cellstr(cases{q, 1}')'; c.output.name = '';
    for mode = {'rtklib', 'none'}
        c.nav_compat = mode{1};
        if strcmp(mode{1}, 'none'), so = R.(['lsq_' cases{q, 1}]).sol; else, evalc('so = run_positioning(c);'); end
        [tf, j] = ismember(round(so.tow * 10), round(rt.tow * 10)); m = tf & so.valid;
        d = ecef2enu(so.x(m, :), ref) - ecef2enu(rt.x(j(m), :), ref); d3 = sqrt(sum(d.^2, 2));
        fprintf('  vs RTKLIB %-4s (nav_compat %-6s): 공통 %d, 평균 E/N/U %+.4f %+.4f %+.4f, 3D 최대 %.4f m, < 1 mm %.1f%%, 위성 수 같음 %.1f%%\n', ...
            cases{q, 1}, mode{1}, sum(m), mean(d), max(d3), 100 * mean(d3 < 1e-3), 100 * mean(so.ns(m) == rt.ns(j(m))));
        D.([cases{q, 1} '_' mode{1}]) = d3;
    end
end
if isfield(D, 'GR_rtklib')
    check(max(D.GR_rtklib) < 1e-3 && numel(D.GR_rtklib) == 2880, ...
        'G+R nav_compat = "rtklib": RTKLIB 과 모든 epoch 에서 3D 차이 < 1 mm (GLONASS 궤도 적분·시각·FDMA 처리 일치)');
    check(max(D.GR_none) < 0.05, '기본 설정 G+R: 차이는 G1 전리층 분산 배율(s² vs s)만큼 (최대 < 5 cm)');
end
if isfield(D, 'GREC_rtklib')
    check(mean(D.GREC_rtklib < 1e-3) > 0.8 && max(D.GREC_rtklib) < 0.05, ...
        'G+R+E+C nav_compat = "rtklib": 80%% 이상 epoch 에서 < 1 mm, 최대 < 5 cm (남는 차이는 Galileo 궤도력 동순위 처리)');
end
end

% ------------------------------------------------------------------------
function [sis, radc, radp, n] = glo_vs_sp3(g, sp, f_atx)
% GLONASS 방송궤도·시계 vs SP3 (질량중심). 반경 차는 질량중심 기준과 G1 PCO 를 더한 기준 둘 다 계산.
% SISRE = √((dR − c·dT)² + (dA² + dC²)/49),  dT 는 epoch 마다 평균을 뺀 시계 차
C = gnss_const();
j0 = find(sp.tow == 172800 & sp.week == 2447, 1);
sa = read_antex_sat(f_atx, sp.week(j0), sp.tow(j0));
glo = sat_id('R', (1:27)');
X = []; Y = []; EP = [];
for j = j0:3:j0 + 287
    idx = select_geph(g, glo, sp.week(j), sp.tow(j));
    [rb, db] = geph2posclk(g, idx, sp.week(j), sp.tow(j));
    for i = find(idx > 0)'
        ss = glo(i); rr = squeeze(sp.pos(j, ss, :))';
        if any(isnan(rr)) || isnan(sp.clk(j, ss)) || g.svh(idx(i)) ~= 0, continue; end
        vv = (squeeze(sp.pos(j + 1, ss, :))' - rr) / sp.dt;
        er = rr / norm(rr); ec = cross(rr, vv); ec = ec / norm(ec); ea = cross(ec, er);
        de = rb(i, :) - rr;
        pc = [0 0 0];
        if sa(ss).found
            P1 = sa(ss).pco(strcmp(sa(ss).code, 'R01'), :);
            if ~isempty(P1), d = sat_ant_off(rr, sun_pos_ecef(sp.week(j), sp.tow(j)), P1); pc = d(:, :, 1); end
        end
        X = [X; de * er', de * ea', de * ec', db(i) - sp.clk(j, ss)]; %#ok<AGROW>
        Y = [Y; (rb(i, :) - rr - pc) * er']; %#ok<AGROW>
        EP = [EP; j]; %#ok<AGROW>
    end
end
for j = unique(EP)', m = EP == j; X(m, 4) = X(m, 4) - mean(X(m, 4)); end
sis = sqrt(mean((X(:, 1) - C.c * X(:, 4)).^2 + (X(:, 2).^2 + X(:, 3).^2) / 49));
radc = mean(X(:, 1)); radp = mean(Y);
n = size(X, 1);
end
