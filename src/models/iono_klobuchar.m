function [dion, var] = iono_klobuchar(tow, llh, az, el, alpha, beta)
% IONO_KLOBUCHAR  GPS 방송 Klobuchar 모델로 L1 전리층 지연(경사 방향)을 계산한다.
%
%   [dion, var] = iono_klobuchar(tow, llh, az, el, alpha, beta)
%   입력: tow   - GPS 주중 초 [s] (수신 시각)
%         llh   - 1×3 수신기 [위도 rad, 경도 rad, 높이 m]
%         az,el - N×1 위성 방위각·고도각 [rad]
%         alpha, beta - 방송 계수 각 1×4 (항법 파일 헤더). NaN/0 이면 RTKLIB 기본값 사용
%   출력: dion - N×1 L1 전리층 지연 [m] (의사거리에 더해지는 양, 항상 ≥ 0)
%         var  - N×1 모델 오차 분산 [m²] = (0.5·dion)²  (RTKLIB ERR_BRDCI = 0.5)
%
% 모델 (IS-GPS-200 20.3.3.5.2.5, 각도 단위는 semicircle = π rad):
%   ψ   = 0.0137/(E + 0.11) - 0.022                 지구중심각 (E: 고도각 [sc])
%   φi  = φu + ψ cos A,  |φi| ≤ 0.416                전리층 관통점(IPP, 고도 350 km) 위도
%   λi  = λu + ψ sin A / cos φi                      IPP 경도
%   φm  = φi + 0.064 cos(λi - 1.617)                 지자기 위도
%   t   = 43200 λi + tow  (mod 86400)                IPP 지방시 [s]
%   F   = 1 + 16 (0.53 - E)^3                        경사계수 (천정 지연 → 경사 지연)
%   AMP = Σ αn φm^n (≥ 0),   PER = Σ βn φm^n (≥ 72000 s)
%   x   = 2π (t - 50400) / PER                       지방시 14시에 최대
%   I   = c·F·[5 ns + AMP (1 - x²/2 + x⁴/24)]   (|x| < 1.57, 낮)
%       = c·F·5 ns                                   (그 외, 밤)
%
% 해석: 낮 동안의 전리층 전자밀도를 "반 코사인" 모양으로, 밤은 상수 5 ns(≈1.5 m)로 둔다.
%   계수 8개는 매일 방송되며, 실제 전리층 지연의 약 50% (RMS)를 보정한다고 알려져 있다.
%   그래서 잔여 오차의 표준편차를 지연량의 50%로 둔다(RTKLIB 과 동일).
%   cos 은 4차 테일러 근사를 쓴다(규격서 그대로 — RTKLIB 과 결과를 맞추기 위함).

C = gnss_const();
az = az(:); el = el(:);
N = numel(el);
dion = zeros(N, 1);
var = zeros(N, 1);

a = alpha(:)'; b = beta(:)';
if any(~isfinite([a b])) || norm([a b]) <= 0
    % RTKLIB ion_default (2004/1/1)
    a = [0.1118e-07, -0.7451e-08, -0.5961e-07, 0.1192e-06];
    b = [0.1167e+06, -0.2294e+06, -0.1311e+06, 0.1049e+07];
end
if llh(3) < -1e3, return; end

ok = el > 0;
E   = el(ok) / pi;                              % semicircle
A   = az(ok);
psi = 0.0137 ./ (E + 0.11) - 0.022;
phi = llh(1) / pi + psi .* cos(A);
phi = min(max(phi, -0.416), 0.416);
lam = llh(2) / pi + psi .* sin(A) ./ cos(phi * pi);
phi = phi + 0.064 * cos((lam - 1.617) * pi);    % 지자기 위도
tt  = 43200 * lam + tow;
tt  = tt - floor(tt / 86400) * 86400;           % 0 <= tt < 86400
F   = 1 + 16 * (0.53 - E).^3;
amp = a(1) + phi .* (a(2) + phi .* (a(3) + phi .* a(4)));
per = b(1) + phi .* (b(2) + phi .* (b(3) + phi .* b(4)));
amp = max(amp, 0);
per = max(per, 72000);
x   = 2 * pi * (tt - 50400) ./ per;
day = abs(x) < 1.57;
d = 5e-9 * ones(size(x));
d(day) = 5e-9 + amp(day) .* (1 + x(day).^2 .* (-0.5 + x(day).^2 / 24));
dion(ok) = C.c * F .* d;
var(ok) = (0.5 * dion(ok)).^2;
end
