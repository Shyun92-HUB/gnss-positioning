function test_beidou()
% TEST_BEIDOU  다중 GNSS 2단계 (BeiDou B1I SPP) 검사.
%
%   1) 신호 계획: C2I → B1I 1561.098 MHz, Klobuchar 배율 (f_L1/f_B1I)², spp 는 B1I 만 허용
%   2) 궤도력: BDT → GPST (toe = toes + 14 s), GEJC 로 읽어도 GPS 는 비트 단위로 같음,
%      시계만 갱신한 레코드(같은 toe, 다른 toc)를 사본으로 지우지 않음
%   3) 궤도 계산: 이웃한 두 궤도력으로 가운데 시각 위치를 계산해 서로 맞는지 (GEO 5° 회전식 포함),
%      GEO 는 고도 ≈ 35786 km, 위도 ≈ 0°, 동경 58.75°–160°
%   4) SEJN C, G+C, G+E+C SPP (LSQ, EKF): 위성 수, 수평 RMS, ISB_C 안정성
%   5) RTKLIB 2.4.3 비교 (nav_compat = "rtklib"):
%      G+C (navsys 33) 은 모든 epoch 에서 1 mm 이내, G+E+C (navsys 41) 은 Galileo 쪽 차이만 남음
%      RTKLIB 결과 만들기:
%        c = load_config('config/sejn_spp_lsq.json'); c.systems = {'G'; 'C'};   % 또는 {'G'; 'E'; 'C'}
%        write_rtklib_conf('data/rtklib/sejn_spp_gc_rtklib.conf', c)
%        rnx2rtkp -k data/rtklib/sejn_spp_gc_rtklib.conf -o data/rtklib/sejn_spp_gc.pos <SEJN .rnx> <BRDC MN .rnx>

fprintf('test_beidou\n');
root = fileparts(fileparts(mfilename('fullpath')));
C = gnss_const();

% ---- 1) 신호 계획
sp = signal_plan(struct('systems', {{'G'; 'C'}}, 'signals', struct('G', 'C1C', 'C', 'C2I'), 'freq_mode', 'single'));
[fr, ~, isc] = signal_rows(sp, [5; 100]);
fprintf('  B1I: f = %.3f MHz, Klobuchar 배율 %.4f\n', fr(2) / 1e6, isc(2));
check(abs(fr(2) - C.f_B1I) < 1 && abs(isc(2) - (C.f_L1 / C.f_B1I)^2) < 1e-12 && isc(1) == 1, ...
    'signal_plan: BeiDou 대역 2 = B1I 1561.098 MHz, 전리층 배율 (f_L1/f_B1I)², GPS L1 은 1');
c = load_config('config/sejn_spp_lsq.json', root);
c.systems = {'G'; 'C'}; c.signals.C = 'C1P';
try
    load_config_check(c); ok = false;
catch ME
    ok = strcmp(ME.identifier, 'load_config:badValue') && contains(ME.message, 'B1I');
end
check(ok, 'load_config: spp 에서 BeiDou B1C(C1P) 는 거부 (방송 TGD 는 B1I 기준)');

% ---- 2) 궤도력
fn = fullfile(root, 'data', 'raw', 'daily', 'BRDC00IGS_R_20263350000_01D_MN.rnx');
if ~isfile(fn)
    fprintf('  [skip] BRDC MN 항법 파일 없음\n'); return;
end
nG = read_rinex_nav(fn);
nA = read_rinex_nav(fn, struct('systems', 'GEJC'));
e = nA.eph; isC = e.sys == 'C';
fprintf('  궤도력: BeiDou %d 레코드 / %d 위성 (GEO %d)\n', sum(isC), numel(unique(e.sat(isC))), ...
    numel(unique(e.sat(isC & (e.prn <= 5 | e.prn >= 59)))));
dt = mod(e.toe(isC) - e.toes(isC), 604800);
check(all(abs(dt - 14) < 1e-9) && all(e.toe(~isC) == e.toes(~isC)), 'BDT → GPST: toe = toes + 14 s (BeiDou), 다른 시스템은 toes = toe');
w = 2447; t0 = 172800 + 3600 * 5 + 17; s = (1:32)';
[r1, d1] = eph2posclk(nG.eph, select_eph(nG.eph, s, w, t0), w, t0);
[r2, d2] = eph2posclk(e, select_eph(e, s, w, t0), w, t0);
ok = isfinite(d1);
check(isequal(r1(ok, :), r2(ok, :)) && isequal(d1(ok), d2(ok)), 'GEJC 로 읽어도 GPS 위치·시계가 G 만 읽은 것과 비트 단위로 같음');
k = find(e.sat == sat_id('C', 28) & abs(e.toe - (198000 + 14)) < 1);
fprintf('  C28 toe 07:00 BDT 레코드 %d 개, toc %s, af0 차 %.2f ns\n', numel(k), mat2str(e.toc_tow(k)'), 1e9 * (max(e.af0(k)) - min(e.af0(k))));
check(numel(k) == 2 && numel(unique(e.toc_tow(k))) == 2, '시계만 갱신한 레코드 (같은 toe·AODE, 다른 toc) 는 사본이 아니므로 남김');
j = select_eph(e, sat_id('C', 28), w, 196230);
check(e.toc_tow(j) == 198720 + 14, 'select_eph: 같은 toe 면 ttr 이 늦은 (새 시계) 레코드 (RTKLIB seleph 와 같음)');

% ---- 3) 궤도 계산: 이웃 궤도력 겹침, GEO
sc = unique(e.sat(isC));
dmax = zeros(numel(sc), 1); geo = false(numel(sc), 1);
for q = 1:numel(sc)
    ii = find(e.sat == sc(q));
    [~, o] = unique(e.week(ii) * 604800 + e.toe(ii)); ii = ii(o);     % toe 마다 하나
    geo(q) = e.prn(ii(1)) <= 5 || e.prn(ii(1)) >= 59;
    for m = 1:numel(ii) - 1
        ta = e.week(ii(m)) * 604800 + e.toe(ii(m)); tb = e.week(ii(m + 1)) * 604800 + e.toe(ii(m + 1));
        if tb - ta > 3700, continue; end
        tm = (ta + tb) / 2; wm = floor(tm / 604800);
        ra = eph2posclk(e, ii(m), wm, tm - wm * 604800);
        rb = eph2posclk(e, ii(m + 1), wm, tm - wm * 604800);
        dmax(q) = max(dmax(q), norm(ra - rb));
    end
end
fprintf('  이웃 궤도력 위치 차 (가운데 시각): GEO 최대 %.2f m, IGSO/MEO 최대 %.2f m\n', max(dmax(geo)), max(dmax(~geo)));
check(max(dmax) < 10, 'BeiDou 이웃 궤도력 위치 차 < 10 m (GEO 회전식·BDT 시각이 틀리면 km 단위)');
ig = sc(geo); jg = select_eph(e, ig, w, t0); ig = ig(jg > 0); jg = jg(jg > 0);
rg = eph2posclk(e, jg, w, t0);
llh = zeros(numel(jg), 3);
for q = 1:numel(jg), llh(q, :) = ecef2llh(rg(q, :)); end
fprintf('  GEO %d 개: 고도 %.0f–%.0f km, 위도 |%.2f|° 이하, 경도 %.1f–%.1f°E\n', numel(jg), min(llh(:, 3)) / 1e3, ...
    max(llh(:, 3)) / 1e3, max(abs(llh(:, 1))) * 180 / pi, min(llh(:, 2)) * 180 / pi, max(llh(:, 2)) * 180 / pi);
check(numel(jg) >= 3 && all(abs(llh(:, 3) - 35786e3) < 100e3) && all(abs(llh(:, 1)) < 5 * pi / 180) && ...
    all(llh(:, 2) > 55 * pi / 180 & llh(:, 2) < 165 * pi / 180), 'GEO: 고도 35786 ± 100 km, |위도| < 5°, 동경 55°–165°');

% ---- 4) SEJN SPP
f_obs = fullfile(root, 'data', 'raw', 'daily', 'SEJN00KOR_R_20263350000_01D_30S_MO.crx');
if ~isfile(f_obs)
    fprintf('  [skip] SEJN RINEX 3 관측 없음\n'); return;
end
R = struct();
for est = {'lsq', 'ekf'}
    for sy = {'G', 'C', 'GC', 'GE', 'GEC'}
        if strcmp(est{1}, 'ekf') && ~any(strcmp(sy{1}, {'GE', 'GEC'})), continue; end
        c = load_config(['config/sejn_spp_' est{1} '.json'], root);
        c.systems = cellstr(sy{1}')'; c.output.name = '';
        evalc('sol = run_positioning(c);');
        v = sol.valid; en = ecef2enu(sol.x(v, :), c.data.ref_xyz(:)');
        r.hrms = sqrt(mean(sum(en(:, 1:2).^2, 2))); r.urms = sqrt(mean(en(:, 3).^2)); r.umean = mean(en(:, 3));
        r.ns = mean(sol.ns(v)); r.nv = sum(v); r.sol = sol;
        R.([est{1} '_' sy{1}]) = r;
        fprintf('  %s %-3s: 유효 %d, 위성 %4.1f (%s), 수평 RMS %.3f, 높이 평균 %+.2f RMS %.3f m', upper(est{1}), sy{1}, r.nv, ...
            r.ns, strtrim(num2str(mean(sol.ns_sys(v, :), 1), '%.1f ')), r.hrms, r.umean, r.urms);
        if ~isempty(sol.isb_sys)
            fprintf(', ISB %s 평균 %s / 표준편차 %s m', sol.isb_sys, strtrim(num2str(mean(sol.isb(v, :), 1, 'omitnan'), '%.2f ')), ...
                strtrim(num2str(std(sol.isb(v, :), 0, 1, 'omitnan'), '%.2f ')));
        end
        fprintf('\n');
    end
end
check(all(structfun(@(q) q.nv, R) == 2880), 'C, G+C, G+E, G+E+C: LSQ·EKF 모두 2880 epoch 전부 해');
check(R.lsq_C.ns > 8 && R.lsq_C.hrms < 1.5, 'BeiDou 단독: 위성 8 개 이상, 수평 RMS < 1.5 m');
check(R.lsq_GEC.hrms < R.lsq_GE.hrms && R.ekf_GEC.hrms < R.ekf_GE.hrms && R.lsq_GC.hrms < R.lsq_G.hrms, ...
    'BeiDou 를 더하면 수평 RMS 감소 (G → G+C, G+E → G+E+C; LSQ, EKF)');
ib = R.lsq_GEC.sol.isb(R.lsq_GEC.sol.valid, 2); ik = R.ekf_GEC.sol.isb(R.ekf_GEC.sol.valid, 2);
check(std(ib, 'omitnan') < 0.5 && std(ik, 'omitnan') < 0.5, 'ISB_C (BeiDou − GPS 수신기 시계) 하루 표준편차 < 0.5 m');

% ---- 5) RTKLIB 비교
ref = c.data.ref_xyz(:)';
D = struct();
cases ={'GC', 'sejn_spp_gc.pos', 33; 'GEC', 'sejn_spp_gec.pos', 41};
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
        fprintf('  vs RTKLIB %-3s (nav_compat %-6s): 공통 %d, 평균 E/N/U %+.4f %+.4f %+.4f, 3D 최대 %.4f m, < 1 mm %.1f%%, 위성 수 같음 %.1f%%\n', ...
            cases{q, 1}, mode{1}, sum(m), mean(d), max(d3), 100 * mean(d3 < 1e-3), 100 * mean(so.ns(m) == rt.ns(j(m))));
        D.([cases{q, 1} '_' mode{1}]) = d3;
    end
end
if isfield(D, 'GC_rtklib')
    check(max(D.GC_rtklib) < 1e-3 && numel(D.GC_rtklib) == 2880, ...
        'G+C nav_compat = "rtklib": RTKLIB 과 모든 epoch 에서 3D 차이 < 1 mm (BeiDou 모델 구현 일치)');
    check(max(D.GC_none) < 0.05, '기본 설정 G+C: 차이는 B1I 전리층 분산 배율(s² vs s)만큼 (최대 < 5 cm)');
end
if isfield(D, 'GEC_rtklib')
    check(mean(D.GEC_rtklib < 1e-3) > 0.8 && max(D.GEC_rtklib) < 0.05, ...
        'G+E+C nav_compat = "rtklib": 80%% 이상 epoch 에서 < 1 mm, 최대 < 5 cm (남는 차이는 Galileo 궤도력 동순위 처리)');
end
end

% ------------------------------------------------------------------------
function load_config_check(c)
% load_config 의 신호 검사만 다시 돌린다 (파일 없이 구조체로)
f = [tempname '.json'];
fid = fopen(f, 'w'); fwrite(fid, jsonencode(c)); fclose(fid);
cl = onCleanup(@() delete(f));
load_config(f);
end
