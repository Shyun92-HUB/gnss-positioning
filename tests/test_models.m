function test_models()
% TEST_MODELS  보정 모델(Klobuchar, Saastamoinen, 측정 분산) 검증
%
%  A) 식 자체: 손계산 값과 모델의 성질(밤 하한, 14시 최대, 대칭, 경사계수, 매핑)
%  B) SEJN 하루 실측: 헤더 근사좌표(정밀 좌표 대용)에서
%       r = P - ρ + c(dts - TGD)            (보정 전)
%       r' = r - I_klob - T_saas            (보정 후)
%     를 epoch 마다 중앙값(= 수신기 시계 + 공통 오차)을 빼고 보면, 남는 것은 위성별 오차다.
%     대기 보정이 맞다면 고도각에 따른 체계적 편향이 줄어야 한다.

fprintf('test_models\n');
C = gnss_const();
d2r = pi / 180;
llh_sejn = ecef2llh([-3110081.5340, 4082094.0969, 3775023.5958]);

% ================= A-1) Saastamoinen
% 손계산 (h = 0, 위도 36.4°, humi = 0.7):
%   P = 1013.25 hPa, T = 288.16 K
%   건조 = 0.0022768·1013.25/(1 - 0.00266·cos72.8°) = 2.30697/0.999213 = 2.3088 m
%   e = 6.108·0.7·exp((17.15·288.16 - 4684)/(288.16 - 38.45)) = 4.2756·e^1.0328 = 12.01 hPa
%   습윤 = 0.002277·(1255/288.16 + 0.05)·12.01 = 0.1205 m → 천정 합계 2.429 m
z0 = trop_saastamoinen([36.4 * d2r, 0, 0], pi / 2);
fprintf('  Saastamoinen 천정(h=0, 36.4°N) = %.4f m (손계산 2.429 m)\n', z0);
check(abs(z0 - 2.429) < 2e-3, 'Saastamoinen 천정 지연이 손계산과 일치');
zs = trop_saastamoinen(llh_sejn, [90; 30; 15; 5] * d2r);
fprintf('  SEJN(h=%.0f m) 고도각 90/30/15/5° = %.3f / %.3f / %.3f / %.3f m\n', llh_sejn(3), zs);
check(abs(zs(2) / zs(1) - 2) < 1e-12, '매핑함수 1/sin(el): 30°에서 정확히 천정의 2배');
z1k = trop_saastamoinen([36.4 * d2r, 0, 1000], pi / 2);
check(z1k < z0 && z1k / z0 > 0.85 && z1k / z0 < 0.92, ...
    '높이 1000 m 에서 천정지연 %.1f%% 감소 (대기 척도고 ~8 km)', 100 * (1 - z1k / z0));

% ================= A-2) Klobuchar
f = @(E) 1 + 16 * (0.53 - E).^3;   % 경사계수 (E: semicircle)
nav = [];
root = fileparts(fileparts(mfilename('fullpath')));
fnav = fullfile(root, 'data', 'raw', 'daily', 'BRDC00IGS_R_20263350000_01D_MN.rnx');
if isfile(fnav)
    nav = read_rinex_nav(fnav);
    a = nav.ion_alpha; b = nav.ion_beta;
else
    a = [NaN NaN NaN NaN]; b = a;                % → RTKLIB 기본 계수
end
lam_sc = llh_sejn(2) / pi;
t_mid = 172800 + mod(-43200 * lam_sc, 86400);     % 관측소 지방시 0시가 되는 tow
I_night = iono_klobuchar(t_mid, llh_sejn, 0, pi / 2, a, b);
fprintf('  Klobuchar 밤(지방시 0시) 천정 = %.5f m (손계산 c·5ns·F(0.5) = %.5f m)\n', ...
    I_night, C.c * 5e-9 * f(0.5));
check(abs(I_night - C.c * 5e-9 * f(0.5)) < 1e-4, '밤 하한값 = c × 5 ns × 경사계수');
I5 = iono_klobuchar(t_mid, llh_sejn, 0, 5 * d2r, a, b);
check(abs(I5 / I_night - f(5 / 180) / f(0.5)) < 1e-4, ...
    '경사계수: 고도각 5°/90° 비 = %.4f (F 식 %.4f)', I5 / I_night, f(5 / 180) / f(0.5));

tw = t_mid + (0:60:86400 - 60)';                  % 지방시 하루, 1분 간격
Iz = arrayfun(@(t) iono_klobuchar(t, llh_sejn, 0, pi / 2, a, b), tw);
[Imax, kmax] = max(Iz);
loc_h = (tw(kmax) - t_mid) / 3600;
fprintf('  천정 지연 하루 변화: 최소 %.2f m, 최대 %.2f m (지방시 %.2f시)\n', min(Iz), Imax, loc_h);
check(abs(loc_h - 14) < 1 / 60 + 1e-9, '최대값이 IPP 지방시 14시');
k14 = kmax; dk = 120;                             % 14시 ± 2시간 대칭
check(abs(Iz(k14 - dk) - Iz(k14 + dk)) < 1e-9, '14시 기준 대칭 (반 코사인)');

% ================= A-3) 측정 분산 (RTKLIB 가중)
w = struct('type', 'rtklib', 'a', 0.003, 'b', 0.003, 'eratio', 100, 'efact_gps', 1, 'cbias', 0.3);
[v, vn] = meas_variance([90; 30] * d2r, w, [0; 0], [0; 0], [0; 0]);
fprintf('  RTKLIB 가중: 잡음 σ² 천정 %.3f, 30° %.3f m² / 코드편향 포함 %.3f, %.3f m²\n', vn, v);
check(all(abs(vn - [0.18; 0.27]) < 1e-12) && all(abs(v - [0.27; 0.36]) < 1e-12), ...
    '100²(0.003² + 0.003²/sin el) + 0.3² : 천정 0.27, 30° 0.36 m²');

% ================= B) SEJN 하루 실측
fobs = fullfile(root, 'data', 'raw', 'daily', 'SEJN00KOR_R_20263350000_01D_30S_MO.crx');
if isempty(nav) || ~isfile(fobs)
    fprintf('  [skip] 실측 점검: data/raw/daily 파일 없음\n');
    return;
end
rr = llh2ecef(llh_sejn);
o = read_rinex_obs(fobs, struct('systems', 'G', 'codes', {{'C1C'}}));
ne = numel(o.ep_tow);
R0 = []; R1 = []; EL = []; CLK = nan(ne, 1); IZ = nan(ne, 1);
tic;
for ep = 1:ne
    r = find(o.epoch_idx == ep);
    P = o.val(r, 1);
    sv = sat_posclk(o.ep_week(ep), o.ep_tow(ep), o.sat(r), P, nav);
    [rho, ~] = geodist(sv.rs, rr);
    [az, el] = sat_azel(sv.rs, rr);
    I = iono_klobuchar(o.ep_tow(ep), llh_sejn, az, el, nav.ion_alpha, nav.ion_beta);
    T = trop_saastamoinen(llh_sejn, el);
    use = sv.ok & el > 15 * d2r & ~isnan(P);
    if sum(use) < 4, continue; end
    r0 = P - rho + C.c * (sv.dts - sv.tgd);
    r1 = r0 - I - T;
    c0 = median(r0(use)); c1 = median(r1(use));
    CLK(ep) = c1;
    IZ(ep) = iono_klobuchar(o.ep_tow(ep), llh_sejn, 0, pi / 2, nav.ion_alpha, nav.ion_beta);
    R0 = [R0; r0(use) - c0]; %#ok<AGROW>
    R1 = [R1; r1(use) - c1]; %#ok<AGROW>
    EL = [EL; el(use)];      %#ok<AGROW>
end
fprintf('  SEJN %d epoch 처리 %.1f s, 측정 %d개 (고도각 15° 이상)\n', ne, toc, numel(EL));
bins = [15 30 45 60 90];
fprintf('     고도각     개수   보정 전 평균/RMS [m]   보정 후 평균/RMS [m]\n');
m0 = zeros(1, 4); m1 = m0;
for k = 1:4
    s = EL >= bins(k) * d2r & EL < bins(k + 1) * d2r;
    m0(k) = mean(R0(s)); m1(k) = mean(R1(s));
    fprintf('     %2d~%2d°  %6d     %6.2f / %5.2f          %6.2f / %5.2f\n', bins(k), bins(k + 1), ...
        sum(s), m0(k), sqrt(mean(R0(s).^2)), m1(k), sqrt(mean(R1(s).^2)));
end
fprintf('  전체 RMS: 보정 전 %.2f m → 보정 후 %.2f m\n', sqrt(mean(R0.^2)), sqrt(mean(R1.^2)));
fprintf('  고도각별 평균의 폭(최대-최소): 보정 전 %.2f m → 보정 후 %.2f m\n', ...
    max(m0) - min(m0), max(m1) - min(m1));
check(max(m1) - min(m1) < 0.5 * (max(m0) - min(m0)), '대기 보정 후 고도각 의존 편향이 절반 이하로 감소');
check(sqrt(mean(R1.^2)) < sqrt(mean(R0.^2)), '대기 보정 후 위성 간 잔차 RMS 감소');
fprintf('  Klobuchar 천정 지연(SEJN) 하루: %.2f ~ %.2f m\n', min(IZ), max(IZ));
fprintf('  공통 성분(대기 보정 후, ≈ 수신기 시계 c·dtr): 평균 %.2f m, 표준편차 %.2f m, 범위 %.2f ~ %.2f m\n', ...
    mean(CLK, 'omitnan'), std(CLK, 'omitnan'), min(CLK), max(CLK));
dclk = diff(CLK);
fprintf('  공통 성분 epoch 간 변화 최대 |Δ| = %.2f m (ms 점프라면 ~3e5 m)\n', max(abs(dclk)));
end
