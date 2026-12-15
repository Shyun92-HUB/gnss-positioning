function test_lsq_synthetic()
% TEST_LSQ_SYNTHETIC  모델과 똑같이 만든 합성 의사거리로 LSQ 를 검증한다.
%
% 방법: SEJN 실제 위성 배치(12월 1일, 10 epoch 간격 288 epoch)에서
%   참값 x_true = [헤더 좌표, c·dtr = 100 m] 로 의사거리를 "측정 모델 그대로" 만든다.
%     P_sim = h(x_true) + ε,   ε ~ N(0, R)  (R = 측정 모델이 쓰는 바로 그 분산)
%   h(x_true) 는 P - v(x_true) 로 얻고, 송신시각이 P 에 의존하므로 3회 반복해 자기일관성을 맞춘다.
% 기대: 모델·가중치가 완전히 맞으므로
%   1) 잡음이 없으면 해 = 참값 (반복 수렴 확인)
%   2) 위치 NEES = eᵀP⁻¹e 의 평균 ≈ 3 (χ²(3)),  가중 잔차제곱합 Σ vᵀWv / Σ dof ≈ 1
%   3) ENU 오차 RMS ≈ 공분산이 예측한 σ (= σ × DOP 의 일반화)

fprintf('test_lsq_synthetic\n');
root = fileparts(fileparts(mfilename('fullpath')));
if ~isfile(fullfile(root, 'data', 'raw', 'daily', 'SEJN00KOR_R_20263350000_01D_30S_MO.crx'))
    fprintf('  [skip] 데이터 없음\n'); return;
end
cfg = load_config('config/sejn_spp_lsq.json', root);
nav = read_rinex_nav(fullfile(root, cfg.data.nav));
obs = read_rinex_obs(fullfile(root, cfg.data.obs), struct('systems', 'G', 'codes', {{'C1C'}}));
sm = struct('pos', 1:3, 'clk', 4, 'n', 4);
x_true = [obs.header.approx_xyz(:); 100];
llh = ecef2llh(x_true(1:3)');
Renu = rot_ecef2enu(llh(1), llh(2));

rng(7);
eps_sel = 1:10:numel(obs.ep_tow);
N = numel(eps_sel);
err0 = nan(N, 1); it0 = nan(N, 1);
nees = nan(N, 1); ssr = nan(N, 1); dof = nan(N, 1);
E = nan(N, 3); Penu = nan(N, 3); dops = nan(N, 4);
for j = 1:N
    i = eps_sel(j);
    r = find(obs.epoch_idx == i);
    ep.week = obs.ep_week(i); ep.tow = obs.ep_tow(i); ep.sat = obs.sat(r);
    P = obs.val(r, 1);
    for it = 1:3                                   % 무잡음 합성 의사거리 (자기일관)
        ep.P = P;
        sv = sat_posclk(ep.week, ep.tow, ep.sat, P, nav);
        [v, ~, R, mi] = meas_model_spp(x_true, sm, ep, sv, nav, cfg);
        P = nan(numel(r), 1);
        P(mi.idx) = ep.P(mi.idx) - v;
    end
    % 1) 무잡음
    ep.P = P;
    sv = sat_posclk(ep.week, ep.tow, ep.sat, ep.P, nav);
    [x, ~, info] = lsq_solve(@(x) meas_model_spp(x, sm, ep, sv, nav, cfg), zeros(4, 1), cfg.lsq);
    err0(j) = norm(x - x_true);
    it0(j) = info.iter;
    % 2) 잡음 추가
    ep.P = P;
    ep.P(mi.idx) = P(mi.idx) + sqrt(diag(R)) .* randn(numel(mi.idx), 1);
    sv = sat_posclk(ep.week, ep.tow, ep.sat, ep.P, nav);
    [x, Pc, info] = lsq_solve(@(x) meas_model_spp(x, sm, ep, sv, nav, cfg), zeros(4, 1), cfg.lsq);
    e = x(1:3) - x_true(1:3);
    Pp = Pc(1:3, 1:3);
    nees(j) = e' / Pp * e;
    ssr(j) = info.ssr; dof(j) = info.dof;
    E(j, :) = (Renu * e)';
    Penu(j, :) = diag(Renu * Pp * Renu')';
    dops(j, :) = compute_dop(info.model.az, info.model.el);
end

fprintf('  합성 epoch %d개, 위성 수 평균 %.1f, GDOP 평균 %.2f / PDOP %.2f / HDOP %.2f / VDOP %.2f\n', ...
    N, mean(dof) + 4, mean(dops));
fprintf('  무잡음: 지구 중심(0) 초기값에서 반복 %d~%d회, 최대 오차 %.1e m\n', min(it0), max(it0), max(err0));
check(max(err0) < 1e-4 && max(it0) <= 10, '무잡음 합성 데이터 → 참값으로 수렴');

lo = chi2_inv(0.025, 3 * N) / N; hi = chi2_inv(0.975, 3 * N) / N;
fprintf('  위치 NEES 평균 %.3f (기대 3, 95%% 구간 [%.3f, %.3f])\n', mean(nees), lo, hi);
check(mean(nees) > lo && mean(nees) < hi, 'NEES 평균이 χ² 95%% 구간 안 (공분산 (HᵀWH)⁻¹ 이 실제 오차와 일치)');

D = sum(dof);
lo = chi2_inv(0.025, D) / D; hi = chi2_inv(0.975, D) / D;
fprintf('  Σ vᵀWv / Σ dof = %.3f (기대 1, 95%% 구간 [%.3f, %.3f])\n', sum(ssr) / D, lo, hi);
check(sum(ssr) / D > lo && sum(ssr) / D < hi, '가중 잔차제곱합 / 자유도 ≈ 1');

rms_e = sqrt(mean(E.^2));
rms_p = sqrt(mean(Penu));
fprintf('  ENU 오차 RMS   [E N U] = [%.3f %.3f %.3f] m\n', rms_e);
fprintf('  공분산 예측 σ  [E N U] = [%.3f %.3f %.3f] m\n', rms_p);
check(all(abs(rms_e ./ rms_p - 1) < 0.15), '실제 오차 RMS 와 예측 σ 가 15%% 이내로 일치');
end
