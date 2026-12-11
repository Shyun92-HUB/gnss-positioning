function [dtrp, var] = trop_saastamoinen(llh, el, humi)
% TROP_SAASTAMOINEN  표준대기 + Saastamoinen 모델로 대류권 지연(경사 방향)을 계산한다.
%
%   [dtrp, var] = trop_saastamoinen(llh, el)
%   [dtrp, var] = trop_saastamoinen(llh, el, humi)
%   입력: llh  - 1×3 수신기 [위도 rad, 경도 rad, 타원체고 m]
%         el   - N×1 고도각 [rad]
%         humi - 상대습도 0~1 (기본 0.7, RTKLIB pntpos 의 REL_HUMI)
%   출력: dtrp - N×1 대류권 지연 [m]
%         var  - N×1 모델 오차 분산 [m²] = (0.3 / (sin el + 0.1))²  (RTKLIB ERR_SAAS = 0.3 m)
%
% 표준대기 (기상 관측값이 없으므로 높이 h 로부터 추정):
%   P = 1013.25 (1 - 2.2557e-5 h)^5.2568            기압 [hPa]
%   T = 15 - 6.5e-3 h + 273.16                       기온 [K]
%   e = 6.108 · humi · exp((17.15 T - 4684)/(T - 38.45))   수증기압 [hPa]
% Saastamoinen (천정각 z = 90° - el):
%   건조(정역학) 지연  = 0.0022768 P / (1 - 0.00266 cos 2φ - 0.00028 h[km]) / cos z
%   습윤 지연          = 0.002277 (1255/T + 0.05) e / cos z
%
% 해석: 천정 지연은 해수면에서 약 2.3 m(건조 ~90%) + 0.1~0.3 m(습윤)이다.
%   매핑을 단순한 1/cos z = 1/sin el 로 두므로 낮은 고도각에서 오차가 커진다.
%   그래서 오차 분산을 고도각이 낮을수록 크게 둔다.
%   (RTKLIB tropmodel 과 같은 식·상수. 높이는 지오이드고가 아닌 타원체고를 그대로 쓴다 —
%    한국은 지오이드고가 약 25 m 라 영향은 수 mm 수준)

if nargin < 3 || isempty(humi), humi = 0.7; end
el = el(:);
N = numel(el);
dtrp = zeros(N, 1);
var = zeros(N, 1);
h = llh(3);
if h < -100 || h > 1e4, return; end

ok = el > 0;
hgt = max(h, 0);
P = 1013.25 * (1 - 2.2557e-5 * hgt)^5.2568;
T = 15.0 - 6.5e-3 * hgt + 273.16;
e = 6.108 * humi * exp((17.15 * T - 4684.0) / (T - 38.45));
cosz = cos(pi / 2 - el(ok));
trph = 0.0022768 * P / (1 - 0.00266 * cos(2 * llh(1)) - 0.00028 * hgt / 1e3) ./ cosz;
trpw = 0.002277 * (1255 / T + 0.05) * e ./ cosz;
dtrp(ok) = trph + trpw;
var(ok) = (0.3 ./ (sin(el(ok)) + 0.1)).^2;
end
