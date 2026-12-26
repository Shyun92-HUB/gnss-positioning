function write_sol_csv(file, sol)
% WRITE_SOL_CSV  epoch 별 해를 CSV 로 저장한다 (이 프로그램의 기본 결과 형식).
%
%   write_sol_csv(file, sol)        % sol: run_positioning 결과
%
% 열 (이름에 단위 포함, 한 행 = 한 epoch, 첫 행 = 열 이름):
%   time_gpst, stat              GPST 달력(ISO 8601), 해 상태 문자열
%   week, tow_s                  GPS 주 / 주중 초 (계산용 정확한 시각)
%   valid, q, ns                 유효 여부(0/1), RTKLIB 식 품질(5=single, 0=없음), 사용 위성 수
%   x_m, y_m, z_m                ECEF 위치
%   lat_deg, lon_deg, h_m        WGS84 위도·경도·타원체고
%   vx_mps, vy_mps, vz_mps       ECEF 속도 (EKF-PV 만, 나머지 NaN)
%   clk_m, sd_clk_m              수신기 시계 c·dtr 와 그 σ
%   c_ee_m2 … c_nu_m2            위치 공분산의 ENU 6 성분 (해 위치의 국지 좌표계)
%   gdop, pdop, hdop, vdop
%   ssr, dof                     LSQ: 가중 잔차제곱합 vᵀWv 와 자유도 m-4
%   nis, nis_dof, nrej, reinit   EKF: NIS = νᵀS⁻¹ν, 자유도 m, 게이팅 제외 수, 재초기화 여부
%   iter                         LSQ 반복 횟수
%   (RTK 만) ratio, n_ar, n_fixed   LAMBDA ratio, 고정 대상 미지정수 수, 고정한 수
%            n_reset, fix_rejected, iono_est   재시작한 미지정수 수, 고정 후 잔차 검사로 거부, 전리층 상태를 추정한 epoch
%   (PPP 만) ztd_m, zwd_m, n_amb, n_init   천정 총지연·습윤지연, 추정 중인 모호 수, 새로 시작한 모호 수
%            isb_<시스템>_m      시스템 간 Bias (기준 시스템의 수신기 시계에 대한 차, 예: isb_E_m)
%   n_excl                       위성 단위 FDE 로 제외한 위성 수 (cfg.fde, 어느 위성인지는 _res.csv excluded)
%
% 설계 이유:
%   - 공분산을 "부호 붙인 제곱근"(RTKLIB sdne) 대신 분산·공분산 원값으로 저장 → 읽을 때
%     변환 없이 행렬을 복원한다. ENU 로 저장하는 이유는 사람이 읽기 쉬워서이며, 회전행렬이
%     직교이므로 ECEF 로 정확히 되돌릴 수 있다 (Pxyz = Rᵀ Penu R).
%   - 결측은 'NaN' 문자열 → MATLAB textscan/readmatrix, pandas.read_csv 가 그대로 NaN 으로 읽는다.
%   - 정밀도: 위치 0.1 mm(%.4f), 위경도 1e-9 deg(≈0.1 mm), 공분산 유효숫자 7자리.

N = numel(sol.tow);
ts = gpst_str(sol.week, sol.tow, 'iso');
llh = nan(N, 3);
Cenu = nan(N, 6);
ok = find(all(isfinite(sol.x), 2));
llh(ok, :) = ecef2llh(sol.x(ok, :));
for k = ok'
    R = rot_ecef2enu(llh(k, 1), llh(k, 2));
    P = R * reshape(sol.Pxyz(k, :, :), 3, 3) * R';
    Cenu(k, :) = [P(1, 1), P(2, 2), P(3, 3), P(1, 2), P(1, 3), P(2, 3)];
end
llh(:, 1:2) = llh(:, 1:2) * 180 / pi;

hdr = {'time_gpst', 'stat', 'week', 'tow_s', 'valid', 'q', 'ns', ...
       'x_m', 'y_m', 'z_m', 'lat_deg', 'lon_deg', 'h_m', ...
       'vx_mps', 'vy_mps', 'vz_mps', 'clk_m', 'sd_clk_m', ...
       'c_ee_m2', 'c_nn_m2', 'c_uu_m2', 'c_en_m2', 'c_eu_m2', 'c_nu_m2', ...
       'gdop', 'pdop', 'hdop', 'vdop', 'ssr', 'dof', 'nis', 'nis_dof', 'nrej', 'reinit', 'iter', 'n_excl'};
fmt = ['%s,%s,%d,%.3f,%d,%d,%d,' ...
       '%.4f,%.4f,%.4f,%.9f,%.9f,%.4f,' ...
       '%.5f,%.5f,%.5f,%.4f,%.4f,' ...
       '%.6e,%.6e,%.6e,%.6e,%.6e,%.6e,' ...
       '%.3f,%.3f,%.3f,%.3f,%.4f,%g,%.4f,%g,%d,%d,%d,%d'];
if isfield(sol, 'n_excl'), n_excl = sol.n_excl; else, n_excl = zeros(N, 1); end

rk = isfield(sol, 'ratio');
if rk, hdr = [hdr, {'ratio', 'n_ar', 'n_fixed', 'n_reset', 'fix_rejected', 'iono_est'}]; end
pp = isfield(sol, 'zwd');                     % PPP 만 있는 필드 (ztd 는 RTK, isb 는 SPP·DGNSS 해에도 있다)
if pp, hdr = [hdr, {'ztd_m', 'zwd_m', 'n_amb', 'n_init'}, arrayfun(@(s) ['isb_' s '_m'], sol.isb_sys, 'UniformOutput', false)]; end

ensure_dir(file);
fid = fopen(file, 'w');
if fid < 0, error('write_sol_csv:open', '파일을 열 수 없습니다: %s', file); end
c = onCleanup(@() fclose(fid));
fprintf(fid, '%s\n', strjoin(hdr, ','));
for k = 1:N
    fprintf(fid, fmt, ts{k}, sol.stat{k}, sol.week(k), sol.tow(k), sol.valid(k), sol.q(k), sol.ns(k), ...
        sol.x(k, :), llh(k, :), sol.vel(k, :), sol.clk(k), sqrt(sol.Pclk(k)), Cenu(k, :), ...
        sol.dop(k, :), sol.ssr(k), sol.dof(k), sol.nis(k), sol.nis_dof(k), ...
        sol.nrej(k), sol.reinit(k), sol.iter(k), n_excl(k));
    if rk, fprintf(fid, ',%.4f,%d,%d,%d,%d,%d', sol.ratio(k), sol.nb(k), sol.nfix(k), sol.n_reset(k), sol.n_fixrej(k), sol.ion_on(k)); end
    if pp, fprintf(fid, ',%.4f,%.4f,%d,%d', sol.ztd(k), sol.zwd(k), sol.n_amb(k), sol.n_init(k)); fprintf(fid, ',%.4f', sol.isb(k, 1:numel(sol.isb_sys))); end
    fprintf(fid, '\n');
end
end

function ensure_dir(file)
d = fileparts(file);
if ~isempty(d) && ~isfolder(d), mkdir(d); end
end
