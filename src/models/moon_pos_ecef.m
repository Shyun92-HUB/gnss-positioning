function rmoon = moon_pos_ecef(week, tow)
% MOON_POS_ECEF  달의 ECEF 위치 [m] (해석식, 방향 정확도 수 분각(arcmin), 거리 약 500 km).
%
%   rmoon = moon_pos_ecef(week, tow)   (week, tow: GPST, 스칼라 또는 N×1) → N×3
%
% 식 (Montenbruck & Gill, Satellite Orbits, 3.3.2; 그날의 춘분점 기준으로 쓰기 위해 −1.3972° T 세차항은 뺌):
%   T = (JD − 2451545.0)/36525
%   L0 = 218.31617 + 481267.88088 T   달 평균 황경 [deg]
%   l  = 134.96292 + 477198.86753 T   달 평균 근점이각,  l' = 357.52543 + 35999.04944 T  태양 평균 근점이각
%   F  =  93.27283 + 483202.01873 T   승교점 이각,       D  = 297.85027 + 445267.11135 T  태양과의 이각
%   λ = L0 + 22640″ sin l + 769″ sin 2l − 4586″ sin(l − 2D) + 2370″ sin 2D − 668″ sin l' − 412″ sin 2F + … (14항)
%   β = 18520″ sin(F + λ − L0 + 412″ sin 2F + 541″ sin l') − 526″ sin(F − 2D) + … (8항)
%   r = 385000 − 20905 cos l − 3699 cos(2D − l) − 2956 cos 2D − 570 cos 2l + … [km] (9항)
%   황도 → 적도 (ε = 23.43929111° − 0.0130042° T), 적도 → ECEF 는 GMST 회전 (sun_pos_ecef 와 같음, UT = GPST − 18 s)
% 쓰임: 고체조석. 달 조석 변위 최대 약 0.36 m × h2 이므로 방향 0.1° 오차는 1 mm 미만.

[th, n] = gmst_gpst(week, tow); T = n / 36525;
d2r = pi / 180; as = d2r / 3600;
L0 = 218.31617 + 481267.88088 * T;
l  = (134.96292 + 477198.86753 * T) * d2r;
lp = (357.52543 + 35999.04944 * T) * d2r;
F  = (93.27283 + 483202.01873 * T) * d2r;
D  = (297.85027 + 445267.11135 * T) * d2r;
lam = L0 * d2r + as * (22640 * sin(l) + 769 * sin(2 * l) - 4586 * sin(l - 2 * D) + 2370 * sin(2 * D) ...
    - 668 * sin(lp) - 412 * sin(2 * F) - 212 * sin(2 * l - 2 * D) - 206 * sin(l + lp - 2 * D) ...
    + 192 * sin(l + 2 * D) - 165 * sin(lp - 2 * D) + 148 * sin(l - lp) - 125 * sin(D) ...
    - 110 * sin(l + lp) - 55 * sin(2 * F - 2 * D));
bet = as * (18520 * sin(F + lam - L0 * d2r + as * (412 * sin(2 * F) + 541 * sin(lp))) ...
    - 526 * sin(F - 2 * D) + 44 * sin(l + F - 2 * D) - 31 * sin(-l + F - 2 * D) - 25 * sin(-2 * l + F) ...
    - 23 * sin(lp + F - 2 * D) + 21 * sin(-l + F) + 11 * sin(-lp + F - 2 * D));
r = 1e3 * (385000 - 20905 * cos(l) - 3699 * cos(2 * D - l) - 2956 * cos(2 * D) - 570 * cos(2 * l) ...
    + 246 * cos(2 * l - 2 * D) - 205 * cos(lp - 2 * D) - 171 * cos(l + 2 * D) - 152 * cos(l + lp - 2 * D));
eps = (23.43929111 - 0.0130042 * T) * d2r;
xe = r .* cos(bet) .* cos(lam); ye = r .* cos(bet) .* sin(lam); ze = r .* sin(bet);
xi = [xe, cos(eps) .* ye - sin(eps) .* ze, sin(eps) .* ye + cos(eps) .* ze];
rmoon = [cos(th) .* xi(:, 1) + sin(th) .* xi(:, 2), -sin(th) .* xi(:, 1) + cos(th) .* xi(:, 2), xi(:, 3)];
end
