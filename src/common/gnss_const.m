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
C.mu_gps   = 3.986005e14;        % GPS·QZSS 지구 중력상수 GM [m^3/s^2] (IS-GPS-200, IS-QZSS)
C.mu_gal   = 3.986004418e14;     % Galileo GM [m^3/s^2] (Galileo OS SIS ICD 5.1.1, RTKLIB MU_GAL)
                                 %   GPS 값과 6.8e5 m^3/s^2 차이 → 평균운동 상대차 8.3e-8,
                                 %   2시간 외삽에서 궤도 따라 수십 cm 이므로 시스템별 값을 반드시 쓴다
C.omega_e_gal = 7.2921151467e-5; % Galileo 지구 자전 각속도 [rad/s] (GPS 값과 같음)
C.mu_bds   = 3.986004418e14;     % BeiDou GM (CGCS2000, BDS-SIS-ICD, RTKLIB MU_CMP)
C.omega_e_bds = 7.292115e-5;     % BeiDou 지구 자전 각속도 [rad/s] (CGCS2000, RTKLIB OMGE_CMP)
                                 %   GPS 값과 1.5e-13 rad/s 차이 → ωe·toe 항에서 수 mm, 그래도 ICD 값을 쓴다
C.mu_glo   = 3.9860044e14;       % GLONASS GM (PZ-90, GLONASS ICD 2008, RTKLIB MU_GLO)
C.j2_glo   = 1.0826257e-3;       % 2차 대역 조화계수 J2 (PZ-90)
C.re_glo   = 6378136.0;          % 장반경 [m] (PZ-90)
C.omega_e_glo = 7.292115e-5;     % 지구 자전 각속도 [rad/s] (PZ-90)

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

% --- Galileo 신호 (Galileo OS SIS ICD) ---
%   E1 = GPS L1, E5a = GPS L5 와 같은 주파수다. RINEX 대역 숫자: 1 E1, 5 E5a, 7 E5b, 8 E5(a+b), 6 E6
C.f_E1  = 1575.42e6;             % E1  [Hz]
C.f_E5a = 1176.45e6;             % E5a [Hz]
C.f_E5b = 1207.14e6;             % E5b [Hz] (118 × 10.23 MHz)
C.f_E5  = 1191.795e6;            % E5 (a+b, AltBOC) [Hz]
C.f_E6  = 1278.75e6;             % E6  [Hz] (125 × 10.23 MHz)

% --- BeiDou 신호 (BDS-SIS-ICD). RINEX 3 대역 숫자: 2 B1I, 7 B2I/B2b, 6 B3I, 1 B1C, 5 B2a, 8 B2(a+b) ---
C.f_B1I = 1561.098e6;            % B1I [Hz] (152.6 × 10.23 MHz). BDS-2·3 공통 공개 신호
C.f_B2I = 1207.14e6;             % B2I/B2b [Hz] (= E5b)
C.f_B3I = 1268.52e6;             % B3I [Hz] (124 × 10.23 MHz). 방송 위성시계의 기준 주파수
C.f_B1C = 1575.42e6;             % B1C [Hz] (= L1, BDS-3)
C.f_B2a = 1176.45e6;             % B2a [Hz] (= L5, BDS-3)
C.f_B2  = 1191.795e6;            % B2 (a+b) [Hz]

% --- GLONASS 신호 (GLONASS ICD). FDMA: 위성마다 채널 k (−7…+6) 로 주파수가 다르다 ---
%   G1 = 1602 + 0.5625·k MHz,  G2 = 1246 + 0.4375·k MHz  (G1/G2 = 9/7 로 k 와 무관)
%   CDMA: G1a(대역 4) 1600.995, G2a(대역 6) 1248.06, G3(대역 3) 1202.025 MHz
C.f_G1  = 1602.0e6;  C.df_G1 = 0.5625e6;
C.f_G2  = 1246.0e6;  C.df_G2 = 0.4375e6;
C.f_G1a = 1600.995e6;
C.f_G2a = 1248.06e6;
C.f_G3  = 1202.025e6;

% --- BeiDou 시각 (BDT) ---
%   BDT 원점 2006-01-01 00:00:00 UTC. GPST − BDT = 14 s (그때까지 누적 윤초), BDT 주 = GPS 주 − 1356
C.bdt_gpst_s    = 14;
C.bdt_week_ofs  = 1356;

% --- 위성 번호 ---
C.max_sat = 168;                 % 내부 위성번호 최대값 (sat_id 표: G 1-32 … J 159-168)

% --- 시간 ---
C.sec_per_week = 604800;         % 1주 [s]
C.sec_per_day  = 86400;          % 1일 [s]
end
