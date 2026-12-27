function [sol, col] = read_sol_csv(file)
% READ_SOL_CSV  write_sol_csv 로 저장한 해 CSV 를 sol 구조로 다시 읽는다.
%
%   [sol, col] = read_sol_csv(file)
%   출력: sol - run_positioning 의 sol 과 같은 필드 (분석 함수에 그대로 넣을 수 있음)
%         col - 열 이름별 원시 열 (struct)
%   위치 공분산은 저장된 ENU 6 성분을 해 위치의 회전행렬로 되돌린다:  Pxyz = Rᵀ Penu R
%
% 설계 이유: 열 순서가 아니라 첫 행의 열 이름으로 찾으므로, 나중에 열을 추가해도
%   기존 파일·코드가 깨지지 않는다 (Python 에선 pandas.read_csv 한 줄로 같은 결과).

fid = fopen(file, 'r');
if fid < 0, error('read_sol_csv:open', '파일을 열 수 없습니다: %s', file); end
c = onCleanup(@() fclose(fid));
hdr = strsplit(strtrim(fgetl(fid)), ',');
ntext = 2;                                    % time_gpst, stat
fmt = [repmat('%s', 1, ntext), repmat('%f', 1, numel(hdr) - ntext)];
C = textscan(fid, fmt, 'Delimiter', ',', 'EmptyValue', NaN, 'CollectOutput', false);
col = struct();
for k = 1:numel(hdr)
    col.(hdr{k}) = C{k};
end

N = numel(col.week);
sol.week = col.week; sol.tow = col.tow_s;
sol.x = [col.x_m, col.y_m, col.z_m];
sol.vel = [col.vx_mps, col.vy_mps, col.vz_mps];
sol.clk = col.clk_m; sol.Pclk = col.sd_clk_m.^2;
sol.ns = col.ns; sol.valid = col.valid ~= 0; sol.stat = col.stat;
sol.dop = [col.gdop, col.pdop, col.hdop, col.vdop]; sol.q = col.q;
sol.ssr = col.ssr; sol.dof = col.dof; sol.iter = col.iter;
sol.nis = col.nis; sol.nis_dof = col.nis_dof; sol.nrej = col.nrej; sol.reinit = col.reinit ~= 0;
if isfield(col, 'n_excl'), sol.n_excl = col.n_excl; else, sol.n_excl = zeros(N, 1); end   % 이전 파일 호환
if isfield(col, 'ratio')                      % RTK
    sol.ratio = col.ratio; sol.nb = col.n_ar; sol.nfix = col.n_fixed; sol.n_reset = col.n_reset;
    sol.n_fixrej = col.fix_rejected; sol.ion_on = col.iono_est ~= 0;
end
if isfield(col, 'ztd_m')                      % PPP
    sol.ztd = col.ztd_m; sol.zwd = col.zwd_m; sol.n_amb = col.n_amb; sol.n_init = col.n_init;
    q = hdr(startsWith(hdr, 'isb_')); sol.isb_sys = cellfun(@(s) s(5), q); sol.isb = nan(N, numel(q));
    if isempty(q), sol.isb_sys = ''; end
    for k = 1:numel(q), sol.isb(:, k) = col.(q{k}); end
end
sol.Pxyz = nan(N, 3, 3);
lat = col.lat_deg * pi / 180; lon = col.lon_deg * pi / 180;
for k = find(isfinite(lat) & isfinite(col.c_ee_m2))'
    R = rot_ecef2enu(lat(k), lon(k));
    Pe = [col.c_ee_m2(k), col.c_en_m2(k), col.c_eu_m2(k);
          col.c_en_m2(k), col.c_nn_m2(k), col.c_nu_m2(k);
          col.c_eu_m2(k), col.c_nu_m2(k), col.c_uu_m2(k)];
    sol.Pxyz(k, :, :) = R' * Pe * R;
end
end
