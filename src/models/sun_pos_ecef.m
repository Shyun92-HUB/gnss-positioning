function rsun = sun_pos_ecef(week, tow)
% SUN_POS_ECEF  태양의 ECEF 위치 [m] (저정밀 해석식, 방향 정확도 약 0.01°).
%
%   rsun = sun_pos_ecef(week, tow)   (week, tow: GPST, 스칼라 또는 N×1) → N×3
%
% 식 (Astronomical Almanac 저정밀 태양 위치, 1950–2050 에서 약 0.01°):
%   n = JD − 2451545.0 (J2000 기준 일수)
%   L = 280.460° + 0.9856474° n            평균 황경
%   g = 357.528° + 0.9856003° n            평균 근점이각
%   λ = L + 1.915° sin g + 0.020° sin 2g   황경,   ε = 23.439° − 4e-7° n   황도경사
%   r = 1.00014 − 0.01671 cos g − 0.00014 cos 2g  [AU]
%   적도 좌표(그날의 춘분점 기준): [r cos λ, r cos ε sin λ, r sin ε sin λ]
%   ECEF = R_z(−θ) · 적도 좌표,  θ = GMST = 280.46061837° + 360.98564736629° d  (d = JD − 2451545.0)
% 시간: UT ≈ UTC = GPST − 18 s (윤초, 2017 이후 값). GMST 는 18 s 에 0.075° 돌기 때문에 빼야 한다.
%   (태양 자체 위치는 18 s 에 0.0002° 라 무관). UT1−UTC (< 0.9 s), 장동·극운동은 생략.
% 쓰임: 위성 고정 좌표축(태양 방향), 위상 wind-up, 고체조석. 위성 PCO 1~2.6 m 에 0.01° 방향 오차는 0.5 mm 미만.
%   (RTKLIB sunmoonpos 는 IERS 기반 고정밀식이지만 이 용도에서는 같은 결과)

[th, n] = gmst_gpst(week, tow);                         % GMST 와 J2000 기준 일수 (UT = GPST − 18 s)
L = mod(280.460 + 0.9856474 * n, 360);
g = mod(357.528 + 0.9856003 * n, 360) * pi / 180;
lam = (L + 1.915 * sin(g) + 0.020 * sin(2 * g)) * pi / 180;
eps = (23.439 - 4e-7 * n) * pi / 180;
r = (1.00014 - 0.01671 * cos(g) - 0.00014 * cos(2 * g)) * 1.495978707e11;
xi = [r .* cos(lam), r .* cos(eps) .* sin(lam), r .* sin(eps) .* sin(lam)];
rsun = [cos(th) .* xi(:, 1) + sin(th) .* xi(:, 2), -sin(th) .* xi(:, 1) + cos(th) .* xi(:, 2), xi(:, 3)];
end
