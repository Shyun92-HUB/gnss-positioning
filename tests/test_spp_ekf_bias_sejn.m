function test_spp_ekf_bias_sejn()
% TEST_SPP_EKF_BIAS_SEJN  SEJN 실데이터: 위성 편향 상태 EKF 를 기존 방식과 비교 (기준: NGII 성과).
%   관찰 지표: 정확도(RMS), 필터가 말하는 σ 와 실제 오차의 일치(NEES, 95% 타원 포함률), NIS/m.

fprintf('test_spp_ekf_bias_sejn\n');
root = fileparts(fileparts(mfilename('fullpath')));
if ~isfile(fullfile(root, 'data', 'raw', 'daily', 'SEJN00KOR_R_20263350000_01D_30S_MO.crx'))
    fprintf('  [skip] 데이터 없음\n'); return;
end
cfgs = {'config/sejn_spp_lsq.json', 'config/sejn_spp_ekf.json', 'config/sejn_spp_ekf_static.json', ...
        'config/sejn_spp_ekf_bias.json', 'config/sejn_spp_ekf_static_bias.json'};
names = {'LSQ', 'EKF pv white', 'EKF static', 'EKF pv white + 편향', 'EKF static + 편향'};
k2 = chi2_inv(0.95, 2);
fprintf('  %-20s %6s %6s %6s %6s %7s %7s %8s %7s %7s %8s %6s\n', '방식', 'H_rms', 'H_95', 'U_rms', 'U_std', ...
    'σH평균', 'σU평균', 'NEES', 'NEES*', 'NIS/m', '타원안%', '시간s');
R = struct();
for c = 1:numel(cfgs)
    cfg = load_config(cfgs{c}, root);
    t0 = tic;
    [sol, res, aux, files] = run_quiet(cfgs{c}); %#ok<ASGLU>
    t = toc(t0);
    [enu, Pe, nees] = enu_errors(sol, cfg.data.ref_xyz(:)');
    S = error_stats(enu);
    v = sol.valid;
    sH = sqrt(Pe(v, 1, 1) + Pe(v, 2, 2)); sU = sqrt(Pe(v, 3, 3));
    inside = 0;
    iv = find(v);
    for j = iv'
        e = enu(j, 1:2)'; P2 = reshape(Pe(j, 1:2, 1:2), 2, 2);
        inside = inside + (e' / P2 * e <= k2);
    end
    inside = inside / numel(iv);
    if strcmpi(cfg.estimator, 'ekf')
        q = isfinite(sol.nis); nis = sum(sol.nis(q)) / sum(sol.nis_dof(q));
    else
        q = v & sol.dof > 0; nis = sum(sol.ssr(q)) / sum(sol.dof(q));
    end
    % 평균(하루 동안 일정한 편향)을 뺀 NEES: 필터가 "변동 성분" 의 크기를 맞게 아는지
    ed = enu(v, :) - mean(enu(v, :), 1);
    nd = zeros(numel(iv), 1);
    for j = 1:numel(iv)
        nd(j) = ed(j, :) / reshape(Pe(iv(j), :, :), 3, 3) * ed(j, :)';
    end
    fprintf('  %-20s %6.2f %6.2f %6.2f %6.2f %7.2f %7.2f %8.2f %7.2f %7.3f %8.1f %6.1f\n', names{c}, S.H.rms, S.H.p95, ...
        S.U.rms, S.U.std, mean(sH), mean(sU), mean(nees, 'omitnan'), mean(nd), nis, 100 * inside, t);
    R(c).S = S; R(c).nees = mean(nees, 'omitnan'); R(c).nees_d = mean(nd); R(c).nis = nis; R(c).inside = inside;
    R(c).mean_enu = mean(enu(v, :), 1);
    R(c).sol = sol; R(c).res = res;
end
fprintf(['  (σH = √(σE²+σN²). NEES 기대 3. NEES* = 하루 평균 오차를 뺀 NEES (변동 성분만, 기대 3).\n' ...
         '   NIS/m 기대 1 (LSQ 는 vᵀWv/(m-4)). 타원안%% = 예측 95%% 수평 타원 안 epoch 비율 (기대 95))\n']);
for c = [3 5]
    fprintf('  %-20s 하루 평균 오차 ENU = [%+.2f %+.2f %+.2f] m\n', names{c}, R(c).mean_enu);
end
rb = R(5).res;
fprintf('  static + 편향: 사후 잔차 RMS %.3f m (편향 제거 후 = 백색 성분, 식별값 σ_w 0.11~0.33 m)\n', sqrt(mean(rb.v.^2)));

check(R(5).nees < R(3).nees / 3, 'static + 편향: NEES %.0f → %.1f (위성 편향 상태로 과신 감소)', R(3).nees, R(5).nees);
check(R(5).nees_d > 1 && R(5).nees_d < 6, 'static + 편향: 평균 제거 NEES* %.2f ≈ 3 (변동 성분의 크기는 필터가 맞게 앎)', R(5).nees_d);
check(R(4).nees > 1.5 && R(4).nees < 6 && R(4).inside > 0.9, ...
    'pv + 편향: NEES %.2f (기존 %.2f), 타원 포함률 %.1f%% — σ 가 실제 오차에 맞게 줄어듦', R(4).nees, R(2).nees, 100 * R(4).inside);
check(R(4).nis > 5 * R(2).nis, 'pv + 편향: NIS/m %.3f → %.3f (R 을 백색 성분만으로 줄임)', R(2).nis, R(4).nis);
end

function [sol, res, aux, files] = run_quiet(cfg_file)
evalc('[sol, res, aux, files] = main_run(cfg_file);');
end
