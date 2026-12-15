function test_ekf_bias_synthetic()
% TEST_EKF_BIAS_SYNTHETIC  위성별 편향(FOGM) 상태를 가진 EKF 를 합성 데이터로 검증하고,
%   같은 데이터에서 "편향을 백색잡음으로 취급한" 필터가 과신하는 것을 재현한다.
%
% 참 모델 (SEJN 실제 위성 배치, 30 s, 240 epoch = 2시간, Monte Carlo 20회):
%   위치 정지(랜덤워크 1e-6 m²/s), Allan 시계, 위성 편향 b_s ~ FOGM(σ_b = 1 m, τ = 1800 s),
%   P = h(x) + b_s + ε,  ε ~ N(0, a_w² + b_w²/sin²el)   (a_w, b_w: SEJN 에서 식별한 값)
% 필터
%   A: 같은 모델 (static + allan + 위성 편향 상태)            → NEES 가 χ² 경계 안이어야 함
%   B: 편향 상태 없이 R = 백색잡음 + σ_b² (편향을 매 epoch 독립 잡음으로 취급)
%      → 같은 분산 크기를 R 에 넣었는데도 시간평균으로 줄어든다고 믿어 NEES ≫ 3 (실데이터 static 의 재현)

fprintf('test_ekf_bias_synthetic\n');
root = fileparts(fileparts(mfilename('fullpath')));
if ~isfile(fullfile(root, 'data', 'raw', 'daily', 'SEJN00KOR_R_20263350000_01D_30S_MO.crx'))
    fprintf('  [skip] 데이터 없음\n'); return;
end
base = load_config('config/sejn_spp_ekf.json', root);
nav = read_rinex_nav(fullfile(root, base.data.nav));
obs = read_rinex_obs(fullfile(root, base.data.obs), struct('systems', 'G', 'codes', {{'C1C'}}));
r0 = base.data.ref_xyz(:);

M = 20; K = 240;
cfg = base;
cfg.ekf.dynamics = 'static'; cfg.ekf.clock_model = 'allan';
cfg.ekf.q_pos_static = 1e-6; cfg.ekf.gate_sigma = 1e9;
cfg.ekf.sat_bias.enable = true; cfg.ekf.sat_bias.sigma_m = 1.0; cfg.ekf.sat_bias.tau_s = 1800;
sb = cfg.ekf.sat_bias;
sm = state_map('ekf', cfg.ekf);                  % 참 모델·필터 A (5 + 32 상태)
cfgB = cfg; cfgB.ekf.sat_bias.enable = false;
smB = state_map('ekf', cfgB.ekf);                % 필터 B (5 상태)
sb2 = sat_bias_var([], sb);
n = sm.n; nB = smB.n;

EP = cell(K, 1);
for k = 1:K
    r = find(obs.epoch_idx == k);
    EP{k} = struct('week', obs.ep_week(k), 'tow', obs.ep_tow(k), 'sat', obs.sat(r), 'P', obs.val(r, 1));
end

P0 = zeros(n);
P0(1:3, 1:3) = 25 * eye(3); P0(sm.clk, sm.clk) = 100; P0(sm.drift, sm.drift) = 1;
P0(sub2ind([n n], sm.bias, sm.bias)) = sb2';
P0B = P0([1:3 sm.clk sm.drift], [1:3 sm.clk sm.drift]);

NA = nan(K, M); NB = nan(K, M); NISA = nan(K, M); DOF = nan(K, M);
sigA = nan(K, M); sigB = nan(K, M); errA = nan(K, M); errB = nan(K, M);
rng(21);
for run = 1:M
    xt = zeros(n, 1); xt(1:3) = r0; xt(sm.clk) = 100; xt(sm.drift) = 0.5;
    xt(sm.bias) = sqrt(sb2) .* randn(32, 1);
    e0 = chol(P0(1:5, 1:5))' * randn(5, 1);
    xa = zeros(n, 1); xa(1:5) = xt(1:5) + e0; Pa = P0;      % 편향 초기 추정 0 (참값 ~ N(0, σ_b²))
    xb = xa(1:5); Pb = P0B;
    for k = 1:K
        if k > 1
            [F, Q] = process_model(cfg.ekf, 30, xt, sm, sb2);
            xt = F * xt + chol(Q + 1e-12 * eye(n))' * randn(n, 1);
            [F, Q] = process_model(cfg.ekf, 30, xa, sm, sb2);
            [xa, Pa] = ekf_predict(xa, Pa, F, Q);
            [F, Q] = process_model(cfgB.ekf, 30, xb, smB);
            [xb, Pb] = ekf_predict(xb, Pb, F, Q);
        end
        ep = EP{k};
        P = ep.P;
        for it = 1:2
            ep.P = P;
            sv = sat_posclk(ep.week, ep.tow, ep.sat, P, nav);
            [v, ~, R, mi] = meas_model_spp(xt, sm, ep, sv, nav, cfg);
            P = nan(numel(ep.sat), 1);
            P(mi.idx) = ep.P(mi.idx) - v;                       % h(x_t) + b_s (편향 포함)
        end
        P(mi.idx) = P(mi.idx) + sqrt(diag(R)) .* randn(numel(mi.idx), 1);
        ep.P = P;
        sv = sat_posclk(ep.week, ep.tow, ep.sat, P, nav);
        [xa, Pa, ua] = ekf_update(xa, Pa, @(x) meas_model_spp(x, sm, ep, sv, nav, cfg), cfg.ekf);
        [xb, Pb] = ekf_update(xb, Pb, @(x) model_white_bias(x, smB, ep, sv, nav, cfgB, sb), cfgB.ekf);

        ea = xa(1:3) - xt(1:3); eb = xb(1:3) - xt(1:3);
        NA(k, run) = ea' / Pa(1:3, 1:3) * ea;
        NB(k, run) = eb' / Pb(1:3, 1:3) * eb;
        NISA(k, run) = ua.nis; DOF(k, run) = ua.dof;
        sigA(k, run) = sqrt(trace(Pa(1:3, 1:3))); sigB(k, run) = sqrt(trace(Pb(1:3, 1:3)));
        errA(k, run) = norm(ea); errB(k, run) = norm(eb);
    end
end

lo = chi2_inv(0.025, 3 * M) / M; hi = chi2_inv(0.975, 3 * M) / M;
na = mean(NA, 2); nb = mean(NB, 2);
fprintf('  상태: 참 모델/필터 A %d개 (5 + 위성 편향 32), 필터 B %d개, Monte Carlo %d × %d epoch\n', n, nB, M, K);
fprintf('  필터 A (편향 상태):  위치 NEES 앙상블 평균 %.2f (기대 3), 경계 [%.2f, %.2f] 안 epoch %.1f%%\n', ...
    mean(na), lo, hi, 100 * mean(na > lo & na < hi));
fprintf('                       3D 오차 RMS %.2f m, 필터 σ_3D 평균 %.2f m\n', ...
    sqrt(mean(errA(:).^2)), mean(sigA(:)));
fprintf('  필터 B (편향=백색):  위치 NEES 앙상블 평균 %.2f, 마지막 30분 %.2f, 경계 안 epoch %.1f%%\n', ...
    mean(nb), mean(nb(end-59:end)), 100 * mean(nb > lo & nb < hi));
fprintf('                       3D 오차 RMS %.2f m, 필터 σ_3D 평균 %.2f m (마지막 %.2f m)\n', ...
    sqrt(mean(errB(:).^2)), mean(sigB(:)), mean(sigB(end, :)));
D = sum(DOF(:));
fprintf('  필터 A NIS: ΣNIS/Σm = %.3f (기대 1)\n', sum(NISA(:)) / D);

check(mean(na > lo & na < hi) >= 0.9 && abs(mean(na) / 3 - 1) < 0.15, ...
    '필터 A: 위치 NEES 가 epoch 의 90%% 이상에서 χ² 95%% 구간 안 (편향 상태 모델 구현 일치)');
check(abs(sum(NISA(:)) / D - 1) < 0.05, '필터 A: NIS/m ≈ 1');
check(mean(nb(end-59:end)) > 3 * hi, '필터 B: 편향을 백색잡음으로 두면 시간이 지날수록 NEES ≫ 3 (과신 재현)');
end

function [v, H, R, mi] = model_white_bias(x, sm, ep, sv, nav, cfg, sb)
% 편향 상태 없이, 편향 분산 σ_b² 을 백색잡음처럼 R 에 더한 측정 모델 (필터 B)
[v, H, ~, mi] = meas_model_spp(x, sm, ep, sv, nav, cfg);
R = diag(sb.white_a^2 + sb.white_b^2 ./ sin(mi.el).^2 + sb.sigma_m^2);
end
