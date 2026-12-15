function test_ekf_synthetic()
% TEST_EKF_SYNTHETIC  모델과 똑같이 만든 합성 데이터로 EKF 구현과 일관성(NEES/NIS)을 검증한다.
%
% 방법 (SEJN 실제 위성 배치, 30 s 간격):
%   참 상태를 EKF 의 과정 모델 그대로 전파:   x_{k+1} = F x_k + w,  w ~ N(0, Q)
%   측정도 측정 모델 그대로 생성:             P = h(x_k) + ε,      ε ~ N(0, R)
%   필터 초기값도 초기 공분산과 일치하게:      x̂_0 = x_0 + N(0, P_0)
% 이 "모델이 완벽히 맞는" 상황에서는 이론상
%   NEES = (x̂ - x)ᵀ P⁻¹ (x̂ - x) ~ χ²(n),   NIS = νᵀ S⁻¹ ν ~ χ²(m)
%
% 검정: 독립 Monte Carlo M 회의 "앙상블 평균" (Bar-Shalom, Li & Kirubarajan, 2001, §5.4)
%   epoch k 의 평균 NEES ε̄_k = (1/M) Σ_runs ε_k  →  M·ε̄_k ~ χ²(nM)
%   95% 구간 [χ²(0.025, nM)/M, χ²(0.975, nM)/M] 안에 epoch 의 약 95% 가 들어와야 한다.
% 왜 한 번의 긴 실행의 "시간평균" 이 아닌가:
%   추정오차는 시간상관이 있다(특히 과정잡음이 작은 정지 모델, 시계 드리프트). 시간평균 구간
%   χ²(nK)/K 는 epoch 간 독립을 가정하므로 너무 좁아져 정상 필터도 탈락한다.
%   (처음 단일 실행 시간평균으로 검정했을 때 static 이 NEES 5.61 > 상한 5.29 로 탈락했던 이유)
%
% 경우: (1) PV + Allan 시계 (기본 설계),  (2) static + Allan 시계

fprintf('test_ekf_synthetic\n');
root = fileparts(fileparts(mfilename('fullpath')));
if ~isfile(fullfile(root, 'data', 'raw', 'daily', 'SEJN00KOR_R_20263350000_01D_30S_MO.crx'))
    fprintf('  [skip] 데이터 없음\n'); return;
end
base = load_config('config/sejn_spp_ekf.json', root);
nav = read_rinex_nav(fullfile(root, base.data.nav));
obs = read_rinex_obs(fullfile(root, base.data.obs), struct('systems', 'G', 'codes', {{'C1C'}}));
r0 = obs.header.approx_xyz(:);

M = 25;      % Monte Carlo 횟수
K = 120;     % epoch 수 (1시간)

% 위성 배치(송신 시각 포함)는 실행마다 같으므로, 측정 생성에 필요한 epoch 정보를 미리 준비
EP = cell(K, 1);
for k = 1:K
    r = find(obs.epoch_idx == k);
    EP{k} = struct('week', obs.ep_week(k), 'tow', obs.ep_tow(k), 'sat', obs.sat(r), 'P', obs.val(r, 1));
end

cases = {'pv', 'static'};
for c = 1:numel(cases)
    cfg = base;
    cfg.ekf.dynamics = cases{c};
    cfg.ekf.clock_model = 'allan';
    cfg.ekf.q_acc_h = 1e-4; cfg.ekf.q_acc_v = 1e-4;  % 합성용 (참 동역학 = 필터 모델)
    cfg.ekf.q_pos_static = 1e-3;
    cfg.ekf.gate_sigma = 1e9;                         % 게이팅 끔 (통계 왜곡 방지)
    sm = state_map('ekf', cfg.ekf);
    n = sm.n;
    P0 = zeros(n);
    P0(sm.pos, sm.pos) = 25 * eye(3);
    if ~isempty(sm.vel), P0(sm.vel, sm.vel) = eye(3); end
    P0(sm.clk, sm.clk) = 100; P0(sm.drift, sm.drift) = 1;

    NEES = nan(K, M); NEESp = nan(K, M); NIS = nan(K, M); DOF = nan(K, M);
    rng(100 + c);
    for run = 1:M
        xt = zeros(n, 1); xt(sm.pos) = r0; xt(sm.clk) = 100; xt(sm.drift) = 0.5;
        xh = xt + chol(P0)' * randn(n, 1);
        Ph = P0;
        for k = 1:K
            if k > 1
                [F, Q] = process_model(cfg.ekf, 30, xt, sm);
                xt = F * xt + chol(Q + 1e-12 * eye(n))' * randn(n, 1);
                [F, Q] = process_model(cfg.ekf, 30, xh, sm);
                [xh, Ph] = ekf_predict(xh, Ph, F, Q);
            end
            % 참 상태에서 측정 생성 (송신시각 자기일관 반복)
            ep = EP{k};
            P = ep.P;
            for it = 1:2
                ep.P = P;
                sv = sat_posclk(ep.week, ep.tow, ep.sat, P, nav);
                [v, ~, R, mi] = meas_model_spp(xt, sm, ep, sv, nav, cfg);
                P = nan(numel(ep.sat), 1);
                P(mi.idx) = ep.P(mi.idx) - v;
            end
            P(mi.idx) = P(mi.idx) + sqrt(diag(R)) .* randn(numel(mi.idx), 1);
            ep.P = P;
            sv = sat_posclk(ep.week, ep.tow, ep.sat, P, nav);
            [xh, Ph, ui] = ekf_update(xh, Ph, @(x) meas_model_spp(x, sm, ep, sv, nav, cfg), cfg.ekf);

            e = xh - xt;
            NEES(k, run) = e' * (Ph \ e);
            e3 = e(sm.pos);
            NEESp(k, run) = e3' * (Ph(sm.pos, sm.pos) \ e3);
            NIS(k, run) = ui.nis; DOF(k, run) = ui.dof;
        end
    end

    fprintf('  [%s + allan] 상태 %d개, Monte Carlo %d회 × %d epoch, 위성 평균 %.1f\n', ...
        cases{c}, n, M, K, mean(DOF(:)));
    report('전체 상태 NEES', mean(NEES, 2), n, M, cases{c});
    report('위치 NEES', mean(NEESp, 2), 3, M, cases{c});
    % NIS: epoch 마다 m 이 같으므로(같은 배치) 정규화 없이 앙상블 평균
    mk = DOF(:, 1);
    nis_bar = mean(NIS, 2);
    lo = chi2_inv(0.025, mk * M) / M; hi = chi2_inv(0.975, mk * M) / M;
    inb = mean(nis_bar > lo & nis_bar < hi);
    fprintf('    NIS 앙상블 평균/m 의 평균 %.3f (기대 1), 95%% 구간 안 epoch 비율 %.1f%%\n', ...
        mean(nis_bar ./ mk), 100 * inb);
    check(inb >= 0.90, '%s: NIS 앙상블 평균이 epoch 의 %.0f%% 에서 χ² 95%% 구간 안 (≥ 90%%)', cases{c}, 100 * inb);
end
end

function report(name, nbar, n, M, cname)
lo = chi2_inv(0.025, n * M) / M; hi = chi2_inv(0.975, n * M) / M;
inb = mean(nbar > lo & nbar < hi);
fprintf('    %s: 앙상블 평균의 평균 %.3f (기대 %d), 구간 [%.2f, %.2f] 안 epoch 비율 %.1f%%\n', ...
    name, mean(nbar), n, lo, hi, 100 * inb);
check(inb >= 0.90 && abs(mean(nbar) / n - 1) < 0.1, ...
    '%s: %s 가 epoch 의 %.0f%% 에서 χ²(%d) 95%% 구간 안, 평균 오차 < 10%%', cname, name, 100 * inb, n);
end
