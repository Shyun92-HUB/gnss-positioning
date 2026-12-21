function test_rtk_multi()
% TEST_RTK_MULTI  다중 GNSS (GPS + Galileo) 이중 주파수 RTK 와 부분 모호정수 결정 검사 (실데이터, 2026-12-01).
%
% 모델 (meas_model_rtk, rtk_fix):
%   이중차분은 같은 시스템 안에서만 만든다: 시스템마다 기준 위성 r_sys 를 하나씩 잡아
%     DD_s = SD_s − SD_{r_sys(s)},  SD = 이동국 − 기준국.
%   시스템이 다르면 수신기 쪽 신호 지연 (ISB) 과 반송파 주파수가 달라 시스템 간 DD 의 모호정수는 정수가 아니다
%   (GPS L1 과 Galileo E1 은 주파수가 같지만 수신기 위상 편향이 같다는 보장이 없음) → 시스템별 기준 위성.
%   신호: GPS C1C/C2W (L1/L2), Galileo C1X/C7X (E1/E5b).
%
% 데이터:
%   SEJN→CNJU 18 km (config/sejn_cnju_rtk.json, NGII 성과 기준)
%   CHWN→PUSN 35 km (NGII RINEX 3.05, test_dgnss_multi 와 같은 파일)
%
% 검사:
%   1) 이중차분 구조: 고정한 모든 DD 의 위성과 기준 위성이 같은 시스템, 한 epoch 에 시스템마다 기준 위성 하나
%   2) G+E 정지·이동 (SEJN→CNJU): fix 수 하한, 오고정 0, G+E 고정해가 G 단독보다 정밀 (정지 수평 RMS)
%   3) 부분 모호정수 결정 (rtk.ar_subset = "success_rate", CHWN→PUSN G 정지):
%      - ar_mode = continuous 는 고정 결과를 필터에 되먹이지 않으므로 float 경로가 같다
%        → 전체 고정한 epoch 는 'full' 과 위치가 비트 단위로 같고, 부분 고정은 전체 고정이 실패한 epoch 에서만 생긴다
%      - 부분 고정 epoch: 고정 조합 수 nfix < nb, 고정 조합 T 는 정수 행렬
%      - fix 수가 'full' 의 1.2 배 이상, 오고정 0
%   4) QZSS (CHWN→PUSN G+J 정지): 시스템 내부 DD, QZSS DD 동시 고정 ≥ 90 %, fix ≥ 800, 오고정 0
%   5) 세 시스템 (CHWN→PUSN G+E+J 정지): 시스템 내부 DD, G·E·J 동시 고정 ≥ 90 %, fix ≥ 300, 오고정 0
%   6) BeiDou GEO·IGSO float 유지 (CHWN→PUSN C B1I+B3I 정지, rtk.bds_geo_igso_ar):
%      bds_geo_igso 위성 목록, 고정 DD 에 GEO·IGSO 없음, fix ≥ 1000 이고 'fix' 의 10 배 이상, 오고정 0
%   7) 다중 GNSS 안테나 보정 (6) 의 C 정지에 rtk.ant_corr = 'pco_pcv', ANTEX C02/C06): 실행됨, fix 유지, 오고정 0
%
% 오고정 판정: 그 실행의 fix 해 중앙값 대비 수평 > 5 cm 또는 높이 > 10 cm, 또는 NGII 성과 대비 3D > 15 cm.
%   (실험 2026-12-17: 성공률 0.999 는 35 km 이동 모드에서 오고정이 늘어 기본값은 'full'. 여기서는 정지만 검사)

fprintf('test_rtk_multi\n');
root = fileparts(fileparts(mfilename('fullpath')));
c0 = load_config('config/sejn_cnju_rtk.json', root);
if ~isfile(fullfile(root, c0.data.obs)) || ~isfile(fullfile(root, c0.data.base_obs))
    fprintf('  [skip] SEJN/CNJU 관측 파일 없음\n'); return;
end
c0.output.name = '';
sig = struct('G', {{'C1C', 'C2W'}}, 'E', {{'C1X', 'C7X'}});

% ---- 1), 2) SEJN→CNJU: G 정지, G+E 정지, G+E 이동
fprintf('  SEJN→CNJU %.1f km, 2880 epoch (30 s)\n', norm(c0.data.ref_xyz(:) - c0.data.base_xyz(:)) / 1e3);
fprintf('  경우         fix  오고정  NGII>15cm | 고정해 RMS E/N/U [mm]\n');
R = struct();
cases = {'G_static', 'G', 'static'; 'GE_static', 'GE', 'static'; 'GE_kinematic', 'GE', 'kinematic'};
for q = 1:size(cases, 1)
    c = c0; c.systems = cellstr(cases{q, 2}')'; c.rtk.dynamics = cases{q, 3};
    c.signals = sig; if ~any(cases{q, 2} == 'E'), c.signals = rmfield(c.signals, 'E'); end
    evalc('s = run_positioning(c);');
    R.(cases{q, 1}) = fix_stats(s, c.data.ref_xyz);
    r = R.(cases{q, 1});
    fprintf('  %-12s %4d  %4d   %4d     | %5.1f %5.1f %5.1f\n', cases{q, 1}, r.nfix, r.nbad, r.nbad15, 1e3 * r.rms);
    if q == 2, sge = s; end
end

% 1) 이중차분 구조 (G+E 정지)
fx = find(sge.q == 1);
same = true; one_ref = true; both = 0;
for i = fx(:)'
    f = sge.fix{i};
    ss = sat_sys(f.sat); sr = sat_sys(f.ref);
    same = same && all(ss == sr);
    for y = unique(ss)'
        one_ref = one_ref && numel(unique(f.ref(ss == y))) == 1;
    end
    both = both + (any(ss == 'G') && any(ss == 'E'));
end
check(same, 'G+E: 고정한 DD %d epoch 모두 위성과 기준 위성이 같은 시스템 (시스템 간 DD 없음)', numel(fx));
check(one_ref, 'G+E: 한 epoch 에 시스템마다 기준 위성 하나');
check(both >= 0.9 * numel(fx), 'G+E: fix epoch 의 %.1f %% 가 GPS 와 Galileo DD 를 함께 고정', 100 * both / max(numel(fx), 1));

% 2) fix 수·오고정·정밀도
check(R.G_static.nbad == 0 && R.G_static.nbad15 == 0, 'G 정지: 오고정 0 (fix %d)', R.G_static.nfix);
for k = {'GE_static', 'GE_kinematic'}
    r = R.(k{1});
    check(r.nfix >= 1000 && r.nbad == 0 && r.nbad15 == 0, '%s: fix %d (≥ 1000), 오고정 0', k{1}, r.nfix);
end
hg = norm(R.G_static.rms(1:2)); hge = norm(R.GE_static.rms(1:2));
check(hge < hg, 'G+E 정지 고정해 수평 RMS %.1f mm < G 단독 %.1f mm (위성 기하 개선)', 1e3 * hge, 1e3 * hg);
fprintf('  참고: G+E fix 수가 G 보다 적다 (ratio 검정의 차원 효과, 모호정수 G 12 → G+E 24 개 안팎)\n');

% ---- 3) 부분 모호정수 결정: CHWN→PUSN G 정지
obs_r3 = @(st) sprintf('data/raw/daily/%s00KOR_R_20263350000_01D_30S_MO.rnx', st);
if ~isfile(fullfile(root, obs_r3('PUSN'))) || ~isfile(fullfile(root, obs_r3('CHWN')))
    fprintf('  [skip] CHWN/PUSN RINEX 3 관측 파일 없음 (부분 고정 검사)\n'); return;
end
c = c0; c.systems = {'G'}; c.signals = rmfield(sig, 'E'); c.rtk.dynamics = 'static';
c.data.obs = obs_r3('PUSN'); c.data.base_obs = obs_r3('CHWN');
c.data.ref_xyz = [-3287592.1890, 4049012.0930, 3659187.9850];      % PUSN (NGII 성과)
c.data.base_xyz = [-3260411.2940, 4070678.4190, 3659345.2850];     % CHWN (NGII 성과)
evalc('sf = run_positioning(c);');
c.rtk.ar_subset = 'success_rate';
evalc('sp = run_positioning(c);');
F = fix_stats(sf, c.data.ref_xyz); P = fix_stats(sp, c.data.ref_xyz);
fprintf('  CHWN→PUSN %.1f km G 정지: full fix %d (오고정 %d) → success_rate fix %d (부분 %d, 오고정 %d, NGII>15cm %d)\n', ...
    norm(c.data.ref_xyz(:) - c.data.base_xyz(:)) / 1e3, F.nfix, F.nbad, P.nfix, sum(sp.par), P.nbad, P.nbad15);
ff = sf.q == 1;
check(isequal(sp.x(ff, :), sf.x(ff, :)) && all(sp.q(ff) == 1) && ~any(sp.par(ff)), ...
    '전체 고정 epoch %d 개는 full 과 위치가 같음 (continuous: float 경로 공유, 부분 고정은 전체 실패 epoch 에서만)', sum(ff));
ip = find(sp.par);
okT = all(arrayfun(@(i) sp.nfix(i) < sp.nb(i) && isequal(size(sp.fix{i}.T), [sp.nfix(i), sp.nb(i)]) && ...
    all(sp.fix{i}.T(:) == round(sp.fix{i}.T(:))), ip));
check(~isempty(ip) && okT, '부분 고정 %d epoch: 고정 조합 수 < nb (중앙 %d / %d), T 는 정수 행렬', numel(ip), ...
    round(median(sp.nfix(ip))), round(median(sp.nb(ip))));
check(P.nfix >= 1.2 * F.nfix && P.nbad == 0 && P.nbad15 == 0, ...
    'success_rate: fix %d ≥ 1.2 × full %d, 오고정 0', P.nfix, F.nfix);

% ---- 4) QZSS (G+J 정지, CHWN→PUSN): QZSS 는 GPS 와 따로 기준 위성을 잡는다 (RTKLIB 2.4.3 도 별도 시스템).
%   신호: QZSS 는 L2W 가 없어 L1 C1C + L2C (C2X). 실험 2026-12-19: G 1344 → G+J 934 fix (모호정수 12 → 16 개,
%   ratio 차원 효과), 오고정 0, float 수평 2.6 → 2.0 cm.
c.rtk.ar_subset = 'full'; c.systems = {'G', 'J'};
c.signals = struct('G', {{'C1C', 'C2W'}}, 'J', {{'C1C', 'C2X'}});
evalc('sj = run_positioning(c);');
J = fix_stats(sj, c.data.ref_xyz);
fx = find(sj.q == 1); same = true; withj = 0; one_ref = true;
for i = fx(:)'
    f = sj.fix{i}; ss = sat_sys(f.sat);
    same = same && all(ss == sat_sys(f.ref));
    for y = unique(ss)', one_ref = one_ref && numel(unique(f.ref(ss == y))) == 1; end
    withj = withj + any(ss == 'J');
end
fprintf('  CHWN→PUSN G+J 정지: fix %d (G 단독 %d), 오고정 %d, NGII>15cm %d, 고정해 RMS E/N/U %.1f %.1f %.1f mm\n', ...
    J.nfix, F.nfix, J.nbad, J.nbad15, 1e3 * J.rms);
check(same && one_ref, 'G+J: 고정한 DD %d epoch 모두 시스템 내부 DD, 시스템마다 기준 위성 하나', numel(fx));
check(withj >= 0.9 * numel(fx), 'G+J: fix epoch 의 %.1f %% 가 QZSS DD 를 함께 고정', 100 * withj / max(numel(fx), 1));
check(J.nfix >= 800 && J.nbad == 0 && J.nbad15 == 0, 'G+J: fix %d (≥ 800), 오고정 0', J.nfix);

% ---- 5) 세 시스템 (G+E+J 정지, CHWN→PUSN): 기준 위성 상관 블록·상태 배치가 시스템 3 개에서도 맞는지.
%   실험 2026-12-19: fix 368 (모호정수 28 개), 오고정 0.
c.systems = {'G', 'E', 'J'};
c.signals = struct('G', {{'C1C', 'C2W'}}, 'E', {{'C1X', 'C7X'}}, 'J', {{'C1C', 'C2X'}});
evalc('s3 = run_positioning(c);');
T3 = fix_stats(s3, c.data.ref_xyz);
fx = find(s3.q == 1); same = true; one_ref = true; all3 = 0;
for i = fx(:)'
    f = s3.fix{i}; ss = sat_sys(f.sat);
    same = same && all(ss == sat_sys(f.ref));
    for y = unique(ss)', one_ref = one_ref && numel(unique(f.ref(ss == y))) == 1; end
    all3 = all3 + all(ismember('GEJ', ss));
end
fprintf('  CHWN→PUSN G+E+J 정지: fix %d, 오고정 %d, NGII>15cm %d, 고정해 RMS E/N/U %.1f %.1f %.1f mm\n', ...
    T3.nfix, T3.nbad, T3.nbad15, 1e3 * T3.rms);
check(same && one_ref, 'G+E+J: 고정한 DD %d epoch 모두 시스템 내부 DD, 시스템마다 기준 위성 하나', numel(fx));
check(all3 >= 0.9 * numel(fx), 'G+E+J: fix epoch 의 %.1f %% 가 G·E·J DD 를 함께 고정', 100 * all3 / max(numel(fx), 1));
check(T3.nfix >= 300 && T3.nbad == 0 && T3.nbad15 == 0, 'G+E+J: fix %d (≥ 300), 오고정 0', T3.nfix);

% ---- 6) BeiDou GEO·IGSO float 유지 (rtk.bds_geo_igso_ar, C 정지 B1I+B3I, CHWN→PUSN, 전리층 상태 추정 켜짐)
%   GEO·IGSO 는 기하가 거의 변하지 않아 코드 다중경로가 오래 같고, 그만큼 전리층 상태 오차가 모호정수로 샌다
%   (run_rtk 4d 주석). 실험 2026-12-20: 'fix' 6 → GEO+BDS-2 IGSO float 1841, 오고정 0.
gi = bds_geo_igso();
check(numel(gi) == 20 && all(ismember(sat_id('C', [1 5 6 13 16 38 40 59 63]), gi)) && ...
    ~any(ismember(sat_id('C', [11 12 14 19 37 41]), gi)), 'bds_geo_igso: GEO 10 + IGSO 10 기, MEO 는 빠짐');
c.systems = {'C'}; c.signals = struct('C', {{'C2I', 'C6I'}});
c.rtk.bds_geo_igso_ar = 'fix';
evalc('sc0 = run_positioning(c);');
c.rtk.bds_geo_igso_ar = 'float';
evalc('sc1 = run_positioning(c);');
B0 = fix_stats(sc0, c.data.ref_xyz); B1 = fix_stats(sc1, c.data.ref_xyz);
fx = find(sc1.q == 1); nogi = true;
for i = fx(:)'
    nogi = nogi && ~any(ismember([sc1.fix{i}.sat(:); sc1.fix{i}.ref(:)], gi));
end
fprintf('  CHWN→PUSN C 정지 B1I+B3I: GEO·IGSO 고정 fix %d → float 유지 fix %d (오고정 %d, NGII>15cm %d, 모호정수 중앙 %d), 고정해 RMS E/N/U %.1f %.1f %.1f mm\n', ...
    B0.nfix, B1.nfix, B1.nbad, B1.nbad15, round(median(sc1.nb(fx))), 1e3 * B1.rms);
check(nogi, 'float 유지: 고정한 DD %d epoch 에 GEO·IGSO 위성·기준 위성 없음', numel(fx));
check(B1.nfix >= 1000 && B1.nfix >= 10 * max(B0.nfix, 1) && B1.nbad == 0 && B1.nbad15 == 0, ...
    'float 유지: fix %d (≥ 1000, GEO·IGSO 고정 %d 의 10 배 이상), 오고정 0', B1.nfix, B0.nfix);

% ---- 7) 다중 GNSS 수신기 안테나 보정 (rtk.ant_corr = 'pco_pcv', BeiDou 는 ANTEX C02/C06)
%   CHWN·PUSN 은 같은 안테나 (TRM59800.00 SCIS, 높이 47 / 45 mm) 라 보정이 거의 상쇄된다
%   → 보정 전후 고정해 중앙값 차이가 작고 (< 1 cm), fix 수·오고정이 유지되는지 본다.
%   (예전에는 BeiDou 가 첫 시스템이면 GPS 주파수 표에서 B1I 를 못 찾아 멈췄다)
fa = fullfile(root, 'data', 'antex', 'igs20.atx');
if ~isfile(fa), fprintf('  [skip] 7) %s 없음\n', fa); return; end
c.data.antex = fa; c.rtk.ant_corr = 'pco_pcv';
evalc('sc2 = run_positioning(c);');
B2 = fix_stats(sc2, c.data.ref_xyz);
e1 = ecef2enu(sc1.x(sc1.q == 1, :), c.data.ref_xyz(:)'); e2 = ecef2enu(sc2.x(sc2.q == 1, :), c.data.ref_xyz(:)');
dmed = median(e2, 1) - median(e1, 1);
fprintf('  CHWN→PUSN C 정지 pco_pcv: fix %d (보정 없음 %d), 오고정 %d, 중앙값 차 E/N/U %+.1f %+.1f %+.1f mm\n', ...
    B2.nfix, B1.nfix, B2.nbad, 1e3 * dmed);
check(B2.nfix >= 0.95 * B1.nfix && B2.nbad == 0 && B2.nbad15 == 0 && all(abs(dmed) < 0.01), ...
    'C pco_pcv: 실행됨, fix %d (≥ 보정 없음의 95 %%), 오고정 0, 같은 안테나라 중앙값 차 < 1 cm', B2.nfix);
end

function r = fix_stats(s, ref)
% 고정해 통계: fix 수, 오고정 (중앙값 기준 수평 5 cm / 높이 10 cm, NGII 3D 15 cm), 오고정 뺀 ENU RMS
e = ecef2enu(s.x, ref(:)'); fx = s.q == 1;
r.nfix = sum(fx);
if r.nfix == 0, r.nbad = 0; r.nbad15 = 0; r.rms = nan(1, 3); return; end
d = e - median(e(fx, :), 1);
bad = fx & (sqrt(sum(d(:, 1:2).^2, 2)) > 0.05 | abs(d(:, 3)) > 0.10);
r.nbad = sum(bad);
r.nbad15 = sum(fx & sqrt(sum(e.^2, 2)) > 0.15);
r.rms = sqrt(mean(d(fx & ~bad, :).^2, 1));
end
