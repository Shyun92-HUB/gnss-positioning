function C = gnss_const()
% GNSS_CONST  프로그램 전체에서 쓰는 물리·측지 상수를 한 곳에 모은다.
%
%   C = gnss_const()
%   출력: C - 상수 struct (모든 단위 SI)
%
% 설계 이유: 상수가 여러 파일에 흩어지면 값이 서로 달라지는 실수가 생긴다.
%   (예: GPS 는 IS-GPS-200 의 mu = 3.986005e14 를 써야 하며, WGS84 의
%    3.986004418e14 를 쓰면 위성 위치가 미세하게 어긋난다.)
%   Python 에서는 constants.py 의 모듈 상수로 그대로 옮긴다.
%
% 참고: IS-GPS-200 (GPS ICD), NIMA TR8350.2 (WGS84)

% --- 기본 물리 상수 ---
C.c        = 299792458.0;        % 광속 [m/s]
C.omega_e  = 7.2921151467e-5;    % 지구 자전 각속도 [rad/s] (IS-GPS-200)
C.mu_gps   = 3.986005e14;        % GPS 지구 중력상수 GM [m^3/s^2] (IS-GPS-200)

% --- WGS84 타원체 ---
C.a_wgs84  = 6378137.0;                    % 장반경 [m]
C.f_wgs84  = 1.0 / 298.257223563;          % 편평률
C.e2_wgs84 = C.f_wgs84 * (2 - C.f_wgs84);  % 제1이심률 제곱 e^2 = f(2-f)

% --- 상대론 보정 상수 F = -2*sqrt(mu)/c^2 [s/m^(1/2)] ---
%   위성 궤도 이심률 때문에 생기는 주기적 시계 보정 dtr = F*e*sqrt(A)*sin(E)
C.F_rel    = -2.0 * sqrt(C.mu_gps) / C.c^2;   % = -4.442807633e-10

% --- GPS 신호 ---
C.f_L1      = 1575.42e6;         % L1 주파수 [Hz] (154 × 10.23 MHz)
C.f_L2      = 1227.60e6;         % L2 주파수 [Hz] (120 × 10.23 MHz)
C.f_L5      = 1176.45e6;         % L5 주파수 [Hz] (115 × 10.23 MHz)
C.lambda_L1 = C.c / C.f_L1;      % L1 파장 [m] (≈ 0.1903)
C.lambda_L2 = C.c / C.f_L2;      % L2 파장 [m] (≈ 0.2442)
C.lambda_L5 = C.c / C.f_L5;      % L5 파장 [m] (≈ 0.2548)

% --- 시간 ---
C.sec_per_week = 604800;         % 1주 [s]
C.sec_per_day  = 86400;          % 1일 [s]
end
