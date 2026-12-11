function enu = ecef2enu(r, r_ref)
% ECEF2ENU  ECEF 위치를 기준점 r_ref 중심의 국지 ENU 좌표로 바꾼다.
%
%   enu = ecef2enu(r, r_ref)
%   입력: r     - N×3 ECEF 위치 [m]
%         r_ref - 1×3 기준점 ECEF [m] (예: 관측소 기준 좌표)
%   출력: enu   - N×3 [동, 북, 천정] [m]
%
% 수식: enu = R(lat_ref, lon_ref) * (r - r_ref)
%   (행 벡터 배열에 적용하므로 코드에서는 (r - r_ref) * R')
% 설계 이유: 오차 분석에서 "추정 위치 - 기준 좌표" 를 수평/수직으로 나눠 봐야
%   기하(VDOP > HDOP)나 대류권·전리층 잔차가 수직에 크게 나타나는 특성을 해석할 수 있다.

llh_ref = ecef2llh(r_ref(:)');
R = rot_ecef2enu(llh_ref(1), llh_ref(2));
enu = (r - r_ref(:)') * R';
end
