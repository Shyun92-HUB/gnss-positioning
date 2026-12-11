function R = rot_ecef2enu(lat, lon)
% ROT_ECEF2ENU  기준점 (lat, lon) 에서 ECEF 벡터를 ENU 벡터로 돌리는 회전행렬.
%
%   R = rot_ecef2enu(lat, lon)
%   입력: lat, lon - 기준점 측지 위도·경도 [rad]
%   출력: R - 3×3,  d_enu = R * d_ecef (열벡터 기준)
%
% 수식: R 의 각 행이 기준점에서의 동·북·천정 단위벡터(ECEF 성분)이다.
%   e = [-sin(lon),            cos(lon),           0       ]
%   n = [-sin(lat)cos(lon), -sin(lat)sin(lon),  cos(lat)]
%   u = [ cos(lat)cos(lon),  cos(lat)sin(lon),  sin(lat)]
%
% 활용: 공분산도 같은 행렬로 P_enu = R * P_ecef * R' 로 돌린다(오차타원, sdn/sde/sdu).
%       R 은 직교행렬이므로 역변환은 R' 이다.

sl = sin(lon); cl = cos(lon);
sp = sin(lat); cp = cos(lat);
R = [ -sl,      cl,      0;
      -sp*cl,  -sp*sl,   cp;
       cp*cl,   cp*sl,   sp ];
end
