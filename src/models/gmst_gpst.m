function [th, n] = gmst_gpst(week, tow)
% GMST_GPST  GPST 시각의 그리니치 평균 항성시 GMST [rad] 와 J2000 기준 일수 n.
%
%   [th, n] = gmst_gpst(week, tow)
%   UT ≈ UTC = GPST − 18 s (윤초, 2017-01-01 이후 값; UT1−UTC < 0.9 s 는 생략)
%   n  = JD_UT − 2451545.0,   JD(GPS 원점 1980-01-06 00:00) = 2444244.5
%   θ  = 280.46061837° + 360.98564736629° n   (IAU 1982 근사, 0.1″ 수준)
% 18 s 를 빼지 않으면 θ 가 0.075° 틀어진다 (지구가 18 s 에 도는 각).
% sun_pos_ecef, moon_pos_ecef (관성계 → ECEF 회전)와 tide_solid 의 K1 항에서 쓴다.

n = 2444244.5 + week(:) * 7 + (tow(:) - 18) / 86400 - 2451545.0;
th = mod(280.46061837 + 360.98564736629 * n, 360) * pi / 180;
end
