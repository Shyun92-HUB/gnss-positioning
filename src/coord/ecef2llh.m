function llh = ecef2llh(r)
% ECEF2LLH  ECEF 직교좌표를 WGS84 측지좌표(위도, 경도, 타원체고)로 바꾼다.
%
%   llh = ecef2llh(r)
%   입력: r   - N×3 ECEF [m]
%   출력: llh - N×3 [위도 rad, 경도 rad, 타원체고 m]
%
% 수식 (RTKLIB ecef2pos 와 같은 고정점 반복):
%   p^2 = x^2 + y^2,  처음 z_k = z
%   반복: sin(phi) = z_k / sqrt(p^2 + z_k^2)
%         N        = a / sqrt(1 - e^2 sin^2(phi))       (묘유선 곡률반경)
%         z_k      = z + N e^2 sin(phi)
%   수렴 후: phi = atan(z_k / p),  lambda = atan2(y, x),  h = sqrt(p^2 + z_k^2) - N
%
% 설계 이유: z_k 는 "점을 지나는 타원체 법선이 z 축과 만나는 점" 을 기준으로 한 높이로,
%   이 반복은 지표 부근에서 3~4 회면 μm 수준으로 수렴한다. 유도가 직관적이라
%   설명하기 쉽고 극(p≈0)에서도 atan2 를 쓰면 안정적이다.

C = gnss_const();
a = C.a_wgs84; e2 = C.e2_wgs84;

x = r(:,1); y = r(:,2); z = r(:,3);
p2 = x.^2 + y.^2;
zk = z;
N  = a * ones(size(z));
for it = 1:20
    sinp = zk ./ sqrt(p2 + zk.^2);
    sinp(~isfinite(sinp)) = 0;            % 원점 입력 보호
    N = a ./ sqrt(1 - e2 * sinp.^2);
    zk_new = z + N .* e2 .* sinp;
    done = max(abs(zk_new - zk)) < 1e-6;  % 1 μm 수준에서 정지
    zk = zk_new;
    if done, break; end
end

lat = atan2(zk, sqrt(p2));                % atan(zk/p) 와 같되 p=0 에서도 안전
lon = atan2(y, x);
h   = sqrt(p2 + zk.^2) - N;
llh = [lat, lon, h];
end
