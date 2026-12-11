function r = llh2ecef(llh)
% LLH2ECEF  WGS84 측지좌표를 ECEF 직교좌표로 바꾼다.
%
%   r = llh2ecef(llh)
%   입력: llh - N×3 [위도 rad, 경도 rad, 타원체고 m]
%   출력: r   - N×3 ECEF [m]
%
% 수식:
%   N = a / sqrt(1 - e^2 sin^2(phi))
%   x = (N + h) cos(phi) cos(lambda)
%   y = (N + h) cos(phi) sin(lambda)
%   z = (N (1 - e^2) + h) sin(phi)

C = gnss_const();
lat = llh(:,1); lon = llh(:,2); h = llh(:,3);
N = C.a_wgs84 ./ sqrt(1 - C.e2_wgs84 * sin(lat).^2);
r = [(N + h) .* cos(lat) .* cos(lon), ...
     (N + h) .* cos(lat) .* sin(lon), ...
     (N * (1 - C.e2_wgs84) + h) .* sin(lat)];
end
