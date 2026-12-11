function test_multistation()
% TEST_MULTISTATION  같은 날(2026-12-01) 세 상시관측소(SEJN, SUWN, CHWN)를 같은 방송궤도·같은 기준선 모델로 처리.
%
% 기준선 = "RTKLIB 2.4.3 단독측위 구현 수준":
%   GPS L1 C/A, Klobuchar, Saastamoinen, 고도각 15°, RTKLIB varerr 가중 (a = b = 0.003, eratio 100)
%   추정기: LSQ (= RTKLIB pntpos), EKF pv + white 시계 (같은 R). 위성 편향 상태는 쓰지 않음.
% 확인 항목
%   1) 관측소마다 내 LSQ 와 RTKLIB 결과가 같은가 (구현 일치가 관측소·RINEX 버전에 무관한가)
%      SEJN: RINEX 3.04 (CRINEX), SUWN·CHWN: RINEX 2.11
%   2) 기준 좌표(NGII 성과) 대비 정확도, 특히 높이 편향이 SEJN 만의 특징인가
% 주의: 해는 안테나 기준점(ARP), 기준 좌표는 마커 좌표(= RINEX 헤더 근사좌표)다.
%   ANTENNA DELTA H: SEJN 0, SUWN 0, CHWN 0.047 m → CHWN 은 해가 4.7 cm 위에 있어야 정상 (SPP 수준에서 무시 가능).
%   RTKLIB 단독측위도 안테나 오프셋을 적용하지 않으므로 비교 조건은 같다.

fprintf('test_multistation\n');
root = fileparts(fileparts(mfilename('fullpath')));
st = {'sejn', 'suwn', 'chwn'};
for k = 1:numel(st)
    if ~isfile(fullfile(root, 'data', 'rtklib', [st{k} '_spp.pos']))
        fprintf('  [skip] %s RTKLIB 결과 없음\n', upper(st{k})); return;
    end
end

fprintf('  관측소  수신기          RINEX  위도     높이[m] | RTKLIB 비교: 공통  누락  3D최대[mm] σ비\n');
T = struct();
for k = 1:numel(st)
    s = st{k};
    cfg = load_config(['config/' s '_spp_lsq.json'], root);
    f_sol = fullfile(root, 'results', [s '_spp_lsq_sol.csv']);
    if ~isfile(f_sol), evalc('main_run([''config/'' s ''_spp_lsq.json''])'); end
    f_ekf = fullfile(root, 'results', [s '_spp_ekf_sol.csv']);
    if ~isfile(f_ekf), evalc('main_run([''config/'' s ''_spp_ekf.json''])'); end
    sol = read_sol_csv(f_sol); ekf = read_sol_csv(f_ekf);
    ref = cfg.data.ref_xyz(:)';
    rt = read_rtklib_pos(fullfile(root, cfg.data.rtklib_pos));
    C = compare_rtklib(sol, rt, ref);
    ratio = zeros(C.n_common, 1);
    for j = 1:C.n_common
        ratio(j) = sqrt(trace(reshape(sol.Pxyz(C.i_mine(j), :, :), 3, 3)) / ...
                        trace(reshape(rt.Pxyz(C.i_rtk(j), :, :), 3, 3)));
    end
    hdr = read_obs_header(fullfile(root, cfg.data.obs));
    llh = ecef2llh(ref);
    fprintf('  %-5s  %-14s  %4.2f  %6.3f°  %7.1f | %4d  %d/%d  %8.3f  %.5f\n', upper(s), hdr.rec_type, hdr.version, ...
        llh(1) * 180 / pi, llh(3), C.n_common, C.n_rtk_missing, C.n_mine_missing, 1e3 * C.stats.D3.max, median(ratio));

    [enu, Pe] = enu_errors(sol, ref);
    v = sol.valid;
    T(k).name = upper(s); T(k).enu = enu(v, :); T(k).tow = sol.tow(v); T(k).S = error_stats(enu(v, :));
    T(k).Se = error_stats(enu_errors(ekf, ref));
    T(k).sU = mean(sqrt(Pe(v, 3, 3)));
    T(k).C = C; T(k).ratio = median(ratio); T(k).n = numel(sol.tow);
    T(k).dH = hdr.ant_delta_hen(1);
end

fprintf('\n  기준(NGII 성과) 대비 LSQ 오차 [m]\n');
fprintf('  관측소   E평균  N평균  U평균  U중앙  U표준  U_RMS  H_RMS  H_95  | EKF U평균 U_RMS H_RMS | U<0 비율 30분블록 음수\n');
for k = 1:numel(T)
    U = T(k).enu(:, 3);
    blk = accumarray(floor(mod(T(k).tow, 86400) / 1800) + 1, U, [], @mean);
    T(k).blk_neg = sum(blk < 0); T(k).nblk = numel(blk);
    S = T(k).S; Se = T(k).Se;
    fprintf('  %-5s  %+6.2f %+6.2f %+6.2f %+6.2f  %5.2f  %5.2f  %5.2f  %5.2f | %+6.2f %5.2f %5.2f | %5.1f%%   %2d/%2d\n', ...
        T(k).name, S.E.mean, S.N.mean, S.U.mean, median(U), S.U.std, S.U.rms, S.H.rms, S.H.p95, ...
        Se.U.mean, Se.U.rms, Se.H.rms, 100 * mean(U < 0), T(k).blk_neg, T(k).nblk);
end

fprintf('\n  시간대(GPST, 한국시 = +9)별 LSQ U 평균 [m]\n  시각 ');
fprintf('%6s', T.name); fprintf('\n');
H = zeros(24, numel(T));
for h = 0:23
    for k = 1:numel(T)
        H(h + 1, k) = mean(T(k).enu(floor(mod(T(k).tow, 86400) / 3600) == h, 3));
    end
end
for h = 0:23
    fprintf('  %02d시 ', h); fprintf('%6.2f', H(h + 1, :)); fprintf('\n');
end
cc = corrcoef(H);
fprintf('  시간대별 U 평균의 관측소 간 상관: SEJN-SUWN %.2f, SEJN-CHWN %.2f, SUWN-CHWN %.2f\n', cc(1, 2), cc(1, 3), cc(2, 3));

for k = 1:numel(T)
    check(T(k).C.n_common == T(k).n && T(k).C.n_rtk_missing == 0 && T(k).C.n_mine_missing == 0 ...
        && T(k).C.stats.D3.max < 1e-3 && abs(T(k).ratio - 1) < 0.01, ...
        '%s: RTKLIB 과 epoch 전부 일치, 3D 최대 차이 %.3f mm, σ 비 %.5f', T(k).name, 1e3 * T(k).C.stats.D3.max, T(k).ratio);
end
end

function hdr = read_obs_header(file)
% 헤더만 빠르게 읽기 (CRINEX 는 캐시 .rnx 가 있으면 그것을 사용)
[p, n, e] = fileparts(file);
if strcmpi(e, '.crx'), file = fullfile(p, [n '.rnx']); end
fid = fopen(file, 'r'); c = onCleanup(@() fclose(fid));
hdr = struct('version', NaN, 'rec_type', '', 'ant_delta_hen', [0 0 0]);
while true
    ln = fgetl(fid);
    if ~ischar(ln), break; end
    ln = [ln repmat(' ', 1, max(0, 80 - numel(ln)))];
    lab = strtrim(ln(61:end));
    switch lab
        case 'RINEX VERSION / TYPE', hdr.version = str2double(ln(1:9));
        case 'REC # / TYPE / VERS', hdr.rec_type = strtrim(ln(21:40));
        case 'ANTENNA: DELTA H/E/N', hdr.ant_delta_hen = sscanf(ln(1:42), '%f')';
        case 'END OF HEADER', break;
    end
end
end
