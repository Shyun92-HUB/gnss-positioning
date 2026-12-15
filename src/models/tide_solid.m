function dr = tide_solid(rr, rsun, rmoon, gmst)
% TIDE_SOLID  고체조석(solid earth tide)에 의한 관측소 변위 [m, ECEF] (IERS Conventions 2010 7.1.1, RTKLIB tide_solid 와 같은 항).
%
%   dr = tide_solid(rr, rsun, rmoon, gmst)
%   입력: rr - 1×3 관측소 ECEF [m],  rsun, rmoon - 1×3 태양·달 ECEF [m] (sun_pos_ecef, moon_pos_ecef; [0 0 0] 이면 그 천체 생략)
%         gmst - 그리니치 평균 항성시 [rad] (2단계 K1 항에 씀)
%   출력: dr - 1×3 변위 (실제 위치 = 조석 없는 좌표(ITRF) + dr)
%
% 1단계 (시간 영역, 천체 j = 태양·달; R̂ = 천체 방향 단위벡터, r̂ = 관측소 방향 단위벡터, a = R̂·r̂):
%   K2 = (GM_j/GM_E) R_E⁴/R_j³,  K3 = K2 R_E/R_j
%   Δr = K2 [ h2 r̂ (3/2 a² − 1/2) + 3 l2 a (R̂ − a r̂) ]
%      + K3 [ h3 r̂ (5/2 a³ − 3/2 a) + l3 (15/2 a² − 3/2)(R̂ − a r̂) ]
%   h2 = 0.6078 − 0.0006 (3 sin²φ − 1)/2,  l2 = 0.0847 + 0.0002 (3 sin²φ − 1)/2,  h3 = 0.292,  l3 = 0.015
%   위상 밖(out-of-phase, 맨틀 비탄성) 반경 항: 일주기 +3/4·0.0025 K2 sin2Φ sin2φ sin(λ−Λ), 반일주기 +3/4·0.0022 K2 cos²Φ cos²φ sin2(λ−Λ)
%   (Φ, Λ: 천체 위도·경도, φ, λ: 관측소)  — 1 mm 미만
% 2단계 (주파수 영역): 가장 큰 K1 항만, 반경 −0.012 sin2φ sin(GMST + λ)  (RTKLIB 과 같은 단순화; 최대 약 12 mm)
% 영구조석: ITRF 는 "conventional tide free" 좌표이므로 영구 변형 성분을 빼지 않는다 (IERS 권고, RTKLIB 기본과 같음).
% 크기: 반경 최대 약 ±30 cm (달 ≈ 2/3, 태양 ≈ 1/3), 수평 최대 약 5 cm. 하루 주기라 정지 PPP 에서도 평균으로 사라지지 않고
%   (특히 일평균 높이 수 cm 편향, 위도 의존 영구 성분), 이동체·시간별 해에는 그대로 들어간다.
% 바다조석 하중(ocean tide loading)은 BLQ 계수가 따로 필요해 여기서 다루지 않는다.

GME = 3.986004415e14; GMS = 1.327124e20; GMM = 4.902801e12; RE = 6378137.0;
rr = rr(:)';
llh = ecef2llh(rr); lat = llh(1); lon = llh(2);
eu = rr / norm(rr);                                       % IERS: 지심 방향 단위벡터
dr = tide_pl(eu, rsun(:)', GMS / GME, lat, lon, RE) + tide_pl(eu, rmoon(:)', GMM / GME, lat, lon, RE);
R = rot_ecef2enu(lat, lon);
du = -0.012 * sin(2 * lat) * sin(gmst + lon);             % 2단계 K1
dr = dr + du * R(3, :);
end

function dr = tide_pl(eu, rp, gm, lat, lon, RE)
H3 = 0.292; L3 = 0.015;
dr = zeros(1, 3);
r = norm(rp);
if r <= 0, return; end
ep = rp / r;
K2 = gm * RE^4 / r^3; K3 = K2 * RE / r;
latp = asin(ep(3)); lonp = atan2(ep(2), ep(1));
p = (3 * sin(lat)^2 - 1) / 2;
H2 = 0.6078 - 0.0006 * p; L2 = 0.0847 + 0.0002 * p;
a = ep * eu';
dp = K2 * 3 * L2 * a + K3 * L3 * (7.5 * a^2 - 1.5);                       % R̂ 방향 계수
du = K2 * (H2 * (1.5 * a^2 - 0.5) - 3 * L2 * a^2) ...
   + K3 * (H3 * (2.5 * a^3 - 1.5 * a) - L3 * (7.5 * a^2 - 1.5) * a);      % r̂ 방향 계수
du = du + 0.75 * 0.0025 * K2 * sin(2 * latp) * sin(2 * lat) * sin(lon - lonp) ...
        + 0.75 * 0.0022 * K2 * cos(latp)^2 * cos(lat)^2 * sin(2 * (lon - lonp));
dr = dp * ep + du * eu;
end
