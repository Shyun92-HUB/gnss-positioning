function [az, el] = sat_azel(rs, rr)
% SAT_AZEL  수신기에서 본 위성의 방위각과 고도각.
%
%   [az, el] = sat_azel(rs, rr)
%   입력: rs - N×3 위성 ECEF [m]
%         rr - 1×3 수신기 ECEF [m]
%   출력: az - N×1 방위각 [rad], 북=0, 시계방향(동=pi/2), 범위 [0, 2pi)
%         el - N×1 고도각 [rad]
%
% 수식: 시선 단위벡터 e = (rs - rr)/|rs - rr| 를 ENU 로 돌린 뒤
%       az = atan2(e_E, e_N),  el = asin(e_U)
%
% 설계 이유: LSQ 첫 반복처럼 수신기 위치를 아직 모를 때(rr≈0, 지구 중심) 는
%   고도각이 의미가 없으므로 RTKLIB 처럼 el = 90° 로 두어 고도각 마스크에서
%   위성이 버려지지 않게 한다.

N = size(rs, 1);
if norm(rr) < 1.0                       % 지구 중심 근처 = 위치 미정
    az = zeros(N, 1);
    el = (pi / 2) * ones(N, 1);
    return;
end

llh = ecef2llh(rr(:)');
R = rot_ecef2enu(llh(1), llh(2));
d = rs - rr(:)';
e = d ./ sqrt(sum(d.^2, 2));
enu = e * R';
az = atan2(enu(:,1), enu(:,2));
az(az < 0) = az(az < 0) + 2 * pi;
el = asin(enu(:,3));
end
