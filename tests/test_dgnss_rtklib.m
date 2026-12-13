function test_dgnss_rtklib()
% TEST_DGNSS_RTKLIB  DGNSS(LSQ) 를 RTKLIB 2.4.3 DGPS 모드와 비교하고, 기선 길이별 정확도를 본다.
%
% RTKLIB 결과 만들기:
%   write_rtklib_conf('data/rtklib/<pair>_dgps_rtklib.conf', load_config('config/<pair>_dgnss_lsq.json'))
%   rnx2rtkp -k <conf> -o data/rtklib/<pair>_dgps.pos <rover obs> <base obs> <BRDC nav>
% 비교 조건과 기대:
%   - RTKLIB DGPS: 코드 이중차분 + EKF (동역학 off → 매 epoch 이동국 SPP 해를 초기값, 분산 30² m²).
%     내 쪽: 단일차분 + 상대 시계 LSQ. 같은 가중이면 DD-LSQ 와 같은 해이고, RTKLIB 의 30 m 사전정보는
%     측정(σ ~0.5 m)에 비해 약해 차이는 mm 이하로 기대.
%   - RTKLIB 은 이동국 SPP 가 실패(valsol χ² 등)한 epoch 를 건너뛴다 → "RTKLIB 누락" 으로 따로 집계.
% 실제 확인된 차이 (원인 분해):
%   (1) SPP 사전정보: RTKLIB 해 ≈ (P⁻¹ + I/30²)⁻¹ (P⁻¹ x_dg + I/30² x_spp) = x_dg + P (P + 900 I)⁻¹ (x_spp − x_dg)
%       기하가 나쁜 epoch (P 큼)·SPP 오차가 큰 epoch 에서 수십 cm 까지 끌려감 → 이 식으로 재현해 비교.
%   (2) 선형화 위치: RTKLIB 은 단 1회 갱신이라 대류권 지연을 SPP 위치(높이 약 −2.6 m)에서 계산 →
%       남는 U 차이가 (SPP U − DGNSS U) 에 비례 (SEJN→CNJU 계수 6e-4, 회귀 후 0.35 mm).
%   내 구현은 사전정보 없는 순수 LSQ(수렴까지 반복)로 두었다: SPP 해의 오차가 DGNSS 해에 섞이지 않게.
% 정확도: 기준 = 이동국 NGII 성과. 해는 안테나 기준점(ARP)이고, 기준국 좌표도 마커 좌표를 그대로 쓴다
%   (CHWN 기준국 안테나 높이 0.047 m, PUSN 이동국 0.045 m → CHWN→PUSN 은 수직 수 mm 영향).

fprintf('test_dgnss_rtklib\n');
root = fileparts(fileparts(mfilename('fullpath')));
pairs = {'sejn_cnju', 'suwn_ansg', 'chwn_pusn', 'sejn_ansg', 'sejn_suwn', 'sejn_chwn'};
for k = 1:numel(pairs)
    if ~isfile(fullfile(root, 'data', 'rtklib', [pairs{k} '_dgps.pos']))
        fprintf('  [skip] RTKLIB 결과 없음: %s\n', pairs{k}); return;
    end
end
fprintf('  기준국→이동국  기선   | RTKLIB 비교: 공통  RTK누락 내누락  3D RMS   3D최대  σ비      | 사전정보 반영 RMS  최대 | 누락 epoch 내 해 |U| 중앙값\n');
R = struct();
for k = 1:numel(pairs)
    p = pairs{k};
    cfg = load_config(['config/' p '_dgnss_lsq.json'], root);
    cfg.dgnss.iono = 'none';                  % RTKLIB DGPS 에는 전리층 보정이 없음 → 같은 조건으로 비교
    cfg.lsq.validate = false;                 % RTKLIB DGPS 는 DGPS 해에 χ² 검사를 하지 않음 → 모든 epoch 출력
    cfg.fde.method = 'none';                  % RTKLIB DGPS(relpos)에는 위성 단위 제외가 없음
    cfg.output.name = '';
    evalc('sol = run_positioning(cfg);');
    ref = cfg.data.ref_xyz(:)';
    rt = read_rtklib_pos(fullfile(root, cfg.data.rtklib_pos));
    C = compare_rtklib(sol, rt, ref);
    ratio = zeros(C.n_common, 1);
    for j = 1:C.n_common
        ratio(j) = sqrt(trace(reshape(sol.Pxyz(C.i_mine(j), :, :), 3, 3)) / ...
                        trace(reshape(rt.Pxyz(C.i_rtk(j), :, :), 3, 3)));
    end
    enu = enu_errors(sol, ref);
    % RTKLIB 이 건너뛴 epoch 에서 내 해의 높이 오차
    km = round((sol.week * 604800 + sol.tow) * 1000);
    kr = round((rt.week * 604800 + rt.tow) * 1000);
    miss = sol.valid & ~ismember(km, kr);
    % (1) RTKLIB 의 SPP 사전정보(30²)를 내 해에 반영해 다시 비교 (이동국 SPP 는 RTKLIB 과 0.1 mm 일치)
    cs = load_config('config/sejn_spp_lsq.json', root);
    cs.data.obs = cfg.data.obs; cs.data.ref_xyz = ref; cs.output.name = '';
    cs.fde.method = 'none';                   % RTKLIB 사전정보 SPP 도 RAIM off (posopt5 = off)
    evalc('sp = run_positioning(cs);');
    d1 = zeros(C.n_common, 1);
    for j = 1:C.n_common
        i = C.i_mine(j);
        P = reshape(sol.Pxyz(i, :, :), 3, 3);
        xp = sol.x(i, :)' + P / (P + 30^2 * eye(3)) * (sp.x(i, :) - sol.x(i, :))';
        d1(j) = norm(xp' - rt.x(C.i_rtk(j), :));
    end
    bl = norm(ref - cfg.data.base_xyz(:)') / 1e3;
    nm = upper(strrep(p, '_', '→'));
    fprintf('  %-12s %5.1f km | %5d  %4d  %4d   %6.2f  %7.2f mm  %.4f  |   %5.2f  %6.2f mm   | %s\n', nm, bl, C.n_common, ...
        C.n_rtk_missing, C.n_mine_missing, 1e3 * C.stats.D3.rms, 1e3 * C.stats.D3.max, median(ratio), ...
        1e3 * sqrt(mean(d1.^2)), 1e3 * max(d1), ...
        ternary(any(miss), sprintf('%.1f m (n=%d)', median(abs(enu(miss, 3))), sum(miss)), '-'));
    % (2) 이상치 epoch: 참값을 쓰지 않는 χ² 검정 (SPP valsol 과 같은 식, 해 자체는 그대로)
    %     vᵀWv > χ²(1−α, m−4) 이면 "측정 모델(σ)로 설명되지 않는 잔차" → 이상치 epoch
    bad = sol.valid & sol.dof > 0 & sol.ssr > arrayfun(@(d) chi2_inv(1 - cfg.lsq.chi2_alpha, max(d, 1)), sol.dof);
    good = sol.valid & ~bad;
    goodc = good(C.i_mine);                         % RTKLIB 공통 epoch 중 χ² 통과
    dc = sqrt(sum((sol.x(C.i_mine, :) - rt.x(C.i_rtk, :)).^2, 2));
    R(k).name = nm; R(k).bl = bl; R(k).C = C; R(k).ratio = median(ratio); R(k).d1 = d1;
    R(k).nbad = sum(bad); R(k).n = sum(sol.valid); R(k).miss_bad = sum(miss & bad); R(k).nmiss = sum(miss);
    R(k).dc_good = dc(goodc); R(k).d1_good = d1(goodc);
    R(k).E_all = enu(sol.valid, :);                 % 전체
    R(k).E_good = enu(good, :);                     % χ² 통과
    R(k).E_com = enu(C.i_mine, :);                  % RTKLIB 과 공통 epoch (내 해)
    R(k).E_rtk = enu_errors(rt, ref);               % RTKLIB 해 자체
    R(k).E_rtk = R(k).E_rtk(rt.valid, :);
end

fprintf('\n  이상치 epoch (χ² 검정 α=%g, 참값 미사용)\n', cfg.lsq.chi2_alpha);
fprintf('  기준국→이동국   제외/전체   RTKLIB누락 중 χ² 제외 | χ² 통과 epoch 의 RTKLIB 차이: 그대로 RMS/최대   사전정보 반영 RMS/최대 [mm]\n');
[~, o] = sort([R.bl]);
for k = o
    fprintf('  %-12s  %4d / %4d (%.1f%%)   %3d / %3d          |   %6.2f / %7.2f           %5.2f / %5.2f\n', R(k).name, ...
        R(k).nbad, R(k).n, 100 * R(k).nbad / R(k).n, R(k).miss_bad, R(k).nmiss, ...
        1e3 * sqrt(mean(R(k).dc_good.^2)), 1e3 * max(R(k).dc_good), 1e3 * sqrt(mean(R(k).d1_good.^2)), 1e3 * max(R(k).d1_good));
end

fprintf('\n  기준(이동국 NGII 성과) 대비 오차 [m]\n');
fprintf('  기준국→이동국  기선    집합            epoch  U평균 | H_RMS U_RMS  H_95 | |U| 50%%  95%%  최대 | |U|>5m\n');
sets = {'E_all', 'DGNSS 전체'; 'E_good', 'DGNSS χ²통과'; 'E_com', 'DGNSS RTK공통'; 'E_rtk', 'RTKLIB DGPS'};
for k = o
    for s = 1:size(sets, 1)
        E = R(k).(sets{s, 1}); S = error_stats(E); U = abs(E(:, 3));
        if s == 1, h = sprintf('%-12s %5.1f km', R(k).name, R(k).bl); else, h = blanks(21); end
        fprintf('  %s  %-14s %5d  %+5.2f | %5.2f %5.2f %5.2f | %5.2f %5.2f %5.1f | %4d\n', h, sets{s, 2}, size(E, 1), ...
            S.U.mean, S.H.rms, S.U.rms, S.H.p95, pctl(U, 50), pctl(U, 95), max(U), sum(U > 5));
    end
end
for k = 1:numel(R)
    Sa = error_stats(R(k).E_all); Sg = error_stats(R(k).E_good);
    check(R(k).nbad / R(k).n < 0.05 && Sg.U.rms <= Sa.U.rms && max(abs(R(k).E_good(:, 3))) < 10, ...
        '%s: χ² 제외 %.1f%% (< 5%%), χ² 통과 U RMS %.2f ≤ 전체 %.2f m, 통과 epoch |U| 최대 %.1f m (< 10 m)', ...
        R(k).name, 100 * R(k).nbad / R(k).n, Sg.U.rms, Sa.U.rms, max(abs(R(k).E_good(:, 3))));
end

for k = 1:numel(R)
    check(R(k).C.n_mine_missing == 0 && sqrt(mean(R(k).d1.^2)) < 0.003 && max(R(k).d1) < 0.015 && abs(R(k).ratio - 1) < 0.01, ...
        '%s: SPP 사전정보 반영 후 RTKLIB 과 3D RMS %.2f mm (< 3 mm), 최대 %.2f mm (< 15 mm), σ 비 %.4f', ...
        R(k).name, 1e3 * sqrt(mean(R(k).d1.^2)), 1e3 * max(R(k).d1), R(k).ratio);
end
end

function s = ternary(t, a, b)
if t, s = a; else, s = b; end
end
