function [sol, res, aux] = run_positioning(cfg)
% RUN_POSITIONING  설정에 따라 관측·항법 파일을 읽고 epoch 마다 위치를 추정한다.
%
%   [sol, res, aux] = run_positioning(cfg)
%   입력: cfg - load_config 결과
%   출력: sol - epoch 별 해 (N×1 / N×3 / N×3×3 배열)
%               week, tow, x (ECEF), vel (EKF-PV), clk (c·dtr [m]), Pxyz (위치 공분산 ECEF), Pclk,
%               ns (사용 위성 수), valid, stat, dop (N×4), q (RTKLIB 품질: 5=single, 0=없음)
%               LSQ: ssr (vᵀWv), dof (m-4), iter
%               EKF: nis (νᵀS⁻¹ν), nis_dof (m), nrej (게이팅 제외 수), reinit (재초기화 epoch)
%         res - 사후 잔차 long table: epoch, sat, el, az, v, sigma
%         aux - obs, nav, cfg, sm (분석·테스트용)
%
% 처리 흐름 (epoch 마다):
%   1) sat_posclk : 송신 시각의 위성 위치·시계 (수신기 위치와 무관 → 한 번만)
%   2) 측정 모델 핸들 fun(x) = meas_model_<mode>(x, sm, ep, sv, nav, cfg)
%   3) 추정기
%      'lsq': lsq_solve(fun, x0) + 품질 검사 (RTKLIB valsol)
%             - vᵀWv > χ²(1-α, m-4) → 'chi2',  GDOP > max_gdop → 'gdop'
%             RTKLIB 은 이런 epoch 를 출력하지 않는다. 여기서는 valid=false, q=0 으로 표시만 한다.
%      'ekf': (첫 epoch / 공백 > max_gap / 게이팅 실패 시) LSQ 로 초기화
%             그 외: 예측 → (allan 시계) 시계 점프 검사 → 갱신
%   4) 해·잔차 저장
%
% 설계 이유: 측위 방식(mode)은 측정 모델 함수로, 추정기(estimator)는 별도 함수로 분리하고
%   이 파일의 루프만 공통으로 둔다. RTK/PPP 는 mode 분기와 state_map 만 추가하면 된다.

root = cfg.root;
nav = read_rinex_nav(abs_path(root, cfg.data.nav));
pr_code = cfg.signals.G;
snr_code = ['S' pr_code(2:3)];
obs = read_rinex_obs(abs_path(root, cfg.data.obs), ...
    struct('systems', 'G', 'codes', {{pr_code, snr_code}}));

switch lower(cfg.mode)
    case 'spp'
        model = @meas_model_spp;
    otherwise
        error('run_positioning:mode', '지원하지 않는 mode: %s', cfg.mode);
end
est = lower(cfg.estimator);
sm = state_map(est, cfg.ekf);
sm_lsq = state_map('lsq');

ne = numel(obs.ep_tow);
sol.week = obs.ep_week; sol.tow = obs.ep_tow;
sol.x = nan(ne, 3); sol.vel = nan(ne, 3); sol.clk = nan(ne, 1);
sol.Pxyz = nan(ne, 3, 3); sol.Pclk = nan(ne, 1);
sol.ns = zeros(ne, 1); sol.valid = false(ne, 1); sol.stat = repmat({''}, ne, 1);
sol.dop = nan(ne, 4); sol.q = zeros(ne, 1);
sol.ssr = nan(ne, 1); sol.dof = nan(ne, 1); sol.iter = zeros(ne, 1);
sol.nis = nan(ne, 1); sol.nis_dof = nan(ne, 1); sol.nrej = zeros(ne, 1);
sol.reinit = false(ne, 1);
n_clkjump = 0;

cap = numel(obs.sat);
res.epoch = zeros(cap, 1); res.sat = zeros(cap, 1); res.el = nan(cap, 1);
res.az = nan(cap, 1); res.v = nan(cap, 1); res.sigma = nan(cap, 1);
nr = 0;

first = find([true; diff(obs.epoch_idx) ~= 0]);
last = [first(2:end) - 1; numel(obs.epoch_idx)];
ep_of = obs.epoch_idx(first);

x0 = zeros(4, 1);            % LSQ 초기값 (직전 해)
xk = []; Pk = []; t_prev = [];
sb2 = [];                    % 위성별 편향 정상상태 분산 (sat_bias 사용 시)
for j = 1:numel(first)
    i = ep_of(j);
    r = first(j):last(j);
    ep.week = obs.ep_week(i); ep.tow = obs.ep_tow(i);
    ep.sat = obs.sat(r); ep.P = obs.val(r, 1); ep.snr = obs.val(r, 2);
    sv = sat_posclk(ep.week, ep.tow, ep.sat, ep.P, nav);
    fun_lsq = @(x) model(x, sm_lsq, ep, sv, nav, cfg);

    % ---------------- LSQ (LSQ 모드, 또는 EKF 초기화)
    need_init = strcmp(est, 'ekf') && (isempty(xk) || ...
        time_diff(ep.week, ep.tow, t_prev(1), t_prev(2)) > cfg.ekf.max_gap);
    if strcmp(est, 'lsq') || need_init
        [x, P, info] = lsq_solve(fun_lsq, x0, cfg.lsq);
        sol.iter(i) = info.iter;
        sol.ns(i) = info.m;
        if ~info.converged
            sol.stat{i} = info.status;
            continue;
        end
        dop = compute_dop(info.model.az, info.model.el);
        stat = 'ok';
        if info.dof > 0 && info.ssr > chi2_inv(1 - cfg.lsq.chi2_alpha, info.dof)
            stat = 'chi2';
        elseif ~(dop(1) > 0 && dop(1) <= cfg.lsq.max_gdop)
            stat = 'gdop';
        end
        if strcmp(stat, 'ok'), x0 = x; end
        if strcmp(est, 'lsq')
            sol = store(sol, i, x(1:3), [], x(4), P(1:3, 1:3), P(4, 4), info.m, dop, stat);
            sol.ssr(i) = info.ssr; sol.dof(i) = info.dof;
            [res, nr] = add_res(res, nr, i, info.model, info.v, info.sig);
            continue;
        end
        % EKF 초기화: 품질 검사를 통과한 LSQ 해만 사용
        if ~strcmp(stat, 'ok')
            sol.stat{i} = ['init_' stat];
            continue;
        end
        if ~isempty(sm.bias), sb2 = sat_bias_var(sb2, cfg.ekf.sat_bias, info.model); end
        [xk, Pk] = ekf_init(x, P, sm, cfg.ekf, sb2);
        t_prev = [ep.week, ep.tow];
        sol.reinit(i) = true;
        sol = store(sol, i, xk(sm.pos), xk(sm.vel), xk(sm.clk), Pk(sm.pos, sm.pos), ...
                    Pk(sm.clk, sm.clk), info.m, dop, 'init');
        [res, nr] = add_res(res, nr, i, info.model, info.v, info.sig);
        continue;
    end

    % ---------------- EKF 예측
    dt = time_diff(ep.week, ep.tow, t_prev(1), t_prev(2));
    [F, Q] = process_model(cfg.ekf, dt, xk, sm, sb2);
    [xk, Pk] = ekf_predict(xk, Pk, F, Q);
    t_prev = [ep.week, ep.tow];
    fun = @(x) model(x, sm, ep, sv, nav, cfg);

    % 시계 점프 검사 (allan 모델만): 사전 잔차의 공통 성분이 임계값을 넘으면 시계 상태 재설정
    if strcmpi(cfg.ekf.clock_model, 'allan')
        v0 = fun(xk);
        if ~isempty(v0) && abs(median(v0)) > cfg.ekf.clock_jump_m
            xk(sm.clk) = xk(sm.clk) + median(v0);
            Pk(sm.clk, :) = 0; Pk(:, sm.clk) = 0;
            Pk(sm.clk, sm.clk) = cfg.ekf.q_clk_white;
            n_clkjump = n_clkjump + 1;
        end
    end

    % ---------------- EKF 갱신
    [xu, Pu, ui] = ekf_update(xk, Pk, fun, cfg.ekf);
    if ui.updated
        xk = xu; Pk = Pu;
        if ~isempty(sm.bias), sb2 = sat_bias_var(sb2, cfg.ekf.sat_bias, ui.model); end
        stat = 'ok';
    else
        stat = 'predict';               % 위성 부족: 예측값 출력
    end
    dop = compute_dop(ui.model.az, ui.model.el);
    sol = store(sol, i, xk(sm.pos), xk(sm.vel), xk(sm.clk), ...
                Pk(sm.pos, sm.pos), Pk(sm.clk, sm.clk), ui.m, dop, stat);
    if ui.gate_fail
        % 사전 상태가 측정과 크게 어긋남(절반 이상이 5σ 밖) → 이 해는 무효, 다음 epoch 에 LSQ 재초기화
        sol.stat{i} = 'gate_fail'; sol.valid(i) = false; sol.q(i) = 0;
        xk = [];
    end
    sol.nis(i) = ui.nis; sol.nis_dof(i) = ui.dof; sol.nrej(i) = numel(ui.rej_sat);
    if ui.updated
        [res, nr] = add_res(res, nr, i, ui.model, ui.v_post, ui.sig);
    end
end
fn = fieldnames(res);
for k = 1:numel(fn)
    res.(fn{k}) = res.(fn{k})(1:nr);
end
aux.obs = obs; aux.nav = nav; aux.cfg = cfg; aux.sm = sm;
aux.n_clkjump = n_clkjump;
end

% ========================================================================
function sol = store(sol, i, pos, vel, clk, Pp, Pc, m, dop, stat)
sol.x(i, :) = pos(:)';
if ~isempty(vel), sol.vel(i, :) = vel(:)'; end
sol.clk(i) = clk;
sol.Pxyz(i, :, :) = Pp;
sol.Pclk(i) = Pc;
sol.ns(i) = m;
sol.dop(i, :) = dop;
sol.stat{i} = stat;
sol.valid(i) = any(strcmp(stat, {'ok', 'init', 'predict'}));
sol.q(i) = 5 * sol.valid(i);
end

function [res, nr] = add_res(res, nr, i, mi, v, sig)
m = numel(v);
k = nr + (1:m);
res.epoch(k) = i; res.sat(k) = mi.sat; res.el(k) = mi.el;
res.az(k) = mi.az; res.v(k) = v; res.sigma(k) = sig;
nr = nr + m;
end

function p = abs_path(root, p)
if isempty(regexp(p, '^([A-Za-z]:[\\/]|[\\/])', 'once'))
    p = fullfile(root, p);
end
end
