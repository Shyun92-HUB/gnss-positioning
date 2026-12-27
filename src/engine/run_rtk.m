function [sol, res, aux] = run_rtk(cfg, obs, bo, nav, sp, prog)
% RUN_RTK  RTK 측위 엔진 (EKF, 이중차분 위상·코드, LAMBDA 모호정수 고정).
%
%   [sol, res, aux] = run_rtk(cfg, obs, bo, nav, sp)
%   [sol, res, aux] = run_rtk(cfg, obs, bo, nav, sp, prog)
%   입력: cfg - 설정 (mode 'rtk', cfg.rtk, cfg.ekf, cfg.weight, cfg.data.base_xyz)
%         obs, bo - 이동국·기준국 관측 (read_rinex_obs 형식, 주파수마다 [P, SNR, L] 열)
%         nav - 항법,  sp - signal_plan (nf, freq; RTK 는 주파수별 관측을 조합하지 않고 그대로 씀)
%         prog - (선택) 진행 상황을 받는 함수 prog(단계 이름, i, n). 계산에는 관여하지 않는다 (run_positioning 과 같음)
%   출력: sol - run_positioning 과 같은 필드 + ratio (5단계), ref (기준 위성), n_amb (활성 모호정수 수),
%               n_init, n_reset (이번 epoch 초기화·재시작한 모호정수 수)
%               nb, n_fixrej, hold, fix (고정 정보)
%               stat: 'fix' (q = 1) | 'float' (q = 2) | 'no_base' | 'init_*' | 'lack' | 'nis' | 'gate_fail'
%         res - 사후 잔차 (행 = 이중차분 한 개): epoch, sat, el, az, v, sigma, w, excluded, type (1 위상 2 코드), freq
%         aux - sm, as (모호정수 관리 상태), x/P (마지막 상태), base, sp, slip 통계
%
% 처리 흐름 (epoch 마다):
%   1) 기준국 epoch 대응 (|Δt| ≤ rtk.max_age_s)
%   2) 사이클 슬립 검출: 이동국·기준국 각각 detect_slip (LLI, GF, MW) → 위성·주파수별 합
%   3) 필터 초기화 (첫 epoch, 공백 > rtk.max_gap, 발산 판단 뒤):
%        코드 DGNSS LSQ (L1, meas_model_dgnss) 로 위치·공분산, 속도 0 ± ekf.init_sigma_vel, 모호정수 전부 비활성
%      그 외: 예측 (process_model: static = 위치 랜덤워크 q_pos_static, kinematic = WNA q_acc_h/v)
%   4) 모호정수 관리 (rtk_amb): 과정잡음, 슬립·단절 재시작, 새 위성 초기화
%      전리층 상태 관리 (rtk_ion, rtk.iono = 'est' | 'auto'): 단일차분 경사 전리층, 분산 ∝ 기선 길이
%        'auto' (기본): 이중 주파수 + 기선 ≥ rtk.iono_auto_km (20 km, DGNSS 와 같은 중기선 기준) 일 때만
%      대류권 상태 관리 (rtk_trop, rtk.trop_est = 'est' | 'auto'): 이동국·기준국 천정 습윤지연,
%        'auto': 기선 ≥ rtk.trop_auto_km (20 km) 일 때만.  기본은 'none' (rtk_trop.m 주석: 켜면 오고정 증가)
%      수신기 안테나 보정 (rtk_ant_setup → meas_model_rtk, rtk.ant_corr = 'pco' | 'pco_pcv', 기본 'none')
%      BeiDou GEO·IGSO (rtk.bds_geo_igso_ar, 기본 'float'): 전리층 상태 추정 epoch 에는 고정·기준 위성에서 뺌 (4d)
%   5) 기준 위성 결정 (이동국 고도각 최대) 후 EKF 갱신 (ekf_update: 게이팅, w-검정, NIS, Joseph)
%      게이팅·w-검정으로 빠진 위상 행의 위성은 모호정수를 재시작한다 (놓친 슬립일 가능성, rtk.reset_on_reject)
%   6) 해 저장 (float, q = 2)
%   7) 모호정수 고정 (rtk_fix: LAMBDA + ratio ≥ ar_ratio) → 고정해 잔차 검사(fix_res_thres σ) 통과 시 fix (q = 1)
%      ar_mode 'continuous'  : 필터는 float 그대로, 매 epoch 독립적으로 고정해를 계산해 출력만 바꾼다
%              'fix_and_hold': 연속 고정 ≥ hold_min_fix 이면 고정 정수를 가상 측정으로 필터에 넣는다
%              'off'         : float 만
%
% 설계 이유: SPP·DGNSS 루프(run_positioning)는 LSQ/EKF 선택, 시계 상태, 위성 편향 등 RTK 에 없는 분기가 많다.
%   RTK 는 EKF 만 쓰고 모호정수 관리·슬립 검출·(5단계) 고정이 들어가므로 루프를 따로 두되,
%   측정 모델·EKF 갱신·과정 모델 함수는 공유한다.

if nargin < 6 || isempty(prog), prog = @(varargin) []; end
rc = cfg.rtk;
C = gnss_const();
nf = sp.nf;
NS = C.max_sat;                            % 위성별 표의 행 수 (내부 위성번호 1..max_sat)
% 다중 GNSS (sp.sys = 'GE' 등): 모호정수 상태는 설정한 시스템의 위성만 (state_map),
%   이중차분은 시스템별 기준 위성으로 (meas_model_rtk) → 시스템 간 편향이 소거되어 시계·ISB 상태가 없다.
sm = state_map('rtk', rc, nf, sp.sys);
% 초기화용 코드 DGNSS LSQ 는 시스템마다 상대 시계 하나 (run_positioning 과 같은 규칙)
lsys = sp.sys; lshare = '';
if isfield(cfg, 'qzss_isb') && ~cfg.qzss_isb && any(lsys == 'J'), lsys(lsys == 'J') = []; lshare = 'J'; end
sm_lsq = state_map('lsq', [], [], lsys); sm_lsq.share = lshare;
ecfg = cfg.ekf;
if strcmpi(rc.dynamics, 'kinematic'), ecfg.dynamics = 'pv'; else, ecfg.dynamics = 'static'; end
% 정지 모드 위치 과정잡음: RTK 전용 rtk.q_pos_static (기본 0, RTKLIB static 과 같음).
%   ekf.q_pos_static (1e-8 m²/s, SPP 정지 실험용) 을 쓰면 하루 σ ≈ 3 cm 의 랜덤워크가 허용되어
%   정지 RTK 해가 3 시간 구간마다 수 cm 씩 떠돌았다 (SEJN→CNJU, RTKLIB 은 0.35 cm RMS).
ecfg.q_pos_static = rc.q_pos_static;
ecfg.min_sats = 1;                         % 위성 수 검사는 아래에서 (행 수가 아니라 위성 수)
% 시간 상관 오차 보정 (rtk.err_corr_s = τ_c [s], 0 이면 끔):
%   다중경로 등 측정 오차는 수 초~수십 초 상관이 있는데 필터는 매 epoch 측정을 독립으로 본다.
%   간격 Δt 가 τ_c 보다 짧으면 τ_c 동안의 n = τ_c/Δt 개 측정이 사실상 한 개 분량의 정보이므로
%   표준편차를 √(τ_c/Δt) 배 (분산 τ_c/Δt 배) 키워 정보량을 맞춘다:  k = √max(1, τ_c/Δt)
%   Δt ≥ τ_c (예: 30 s 자료, τ_c ≤ 30) 이면 k = 1 → 30 s 결과는 그대로.
%   1 s 진단 (2026-12-01 00~03 h): k = 1 이면 같은 자료를 30 s 로 솎았을 때보다 고정률이 크게 낮았고
%   (RTKLIB 도 같은 현상), k = √5 에서 SUWN→ANSG 정지 43.7 → 78.4 %, 오고정 0.
%   'auto' (기본): 정지 err_corr_static_s (30 s), 이동 err_corr_kin_s (0 = 끔).
%     이동국이 움직이면 반사 기하가 빨리 바뀌어 상관 시간이 τ ≈ d_c/|v| 로 짧아지고,
%     분산을 키우면 측정에 늦게 반응(가속·정지 때 지연)하므로 이동 모드는 기본으로 끈다.
%     속도 적응형 τ = min(τ_c, d_c/|v|) 는 실제 차량 자료로 검증한 뒤 도입할 예정.
tau = 0;
if isfield(rc, 'err_corr_s')
    if ischar(rc.err_corr_s) || isstring(rc.err_corr_s)          % 'auto'
        if strcmpi(rc.dynamics, 'static'), tau = rc.err_corr_static_s; else, tau = rc.err_corr_kin_s; end
    else
        tau = rc.err_corr_s;
    end
end
dt_obs = median(diff((obs.ep_week - obs.ep_week(1)) * 604800 + obs.ep_tow));
err_k = 1;
if tau > 0 && isfinite(dt_obs) && dt_obs > 0
    err_k = sqrt(max(1, tau / dt_obs));
end
cfg.weight.a = cfg.weight.a * err_k;
cfg.weight.b = cfg.weight.b * err_k;
% 수신기 안테나 보정 (rtk.ant_corr = 'pco' | 'pco_pcv', data.antex; 'none' 이면 [])
if ~strcmpi(rc.ant_corr, 'none'), prog('안테나 모델 읽기', 0, NaN); end
antc = rtk_ant_setup(cfg, obs.header, bo.header, sp, cfg.root);
% 초기화용 첫 주파수 코드 DGNSS 신호 계획 (시스템마다 첫 코드: L1, E1, B1I)
cfg1 = cfg; cfg1.freq_mode = 'single';
for s = sp.sys, cfg1.signals.(s) = sp.by.(s).codes(1); end
sp1 = signal_plan(cfg1);
if isfield(sp, 'glo_frq'), sp1.glo_frq = sp.glo_frq; end

% 기준국 epoch 표
bf = find([true; diff(bo.epoch_idx) ~= 0]);
base.obs = bo; base.first = bf;
base.last = [bf(2:end) - 1; numel(bo.epoch_idx)];
base.ep = bo.epoch_idx(bf);
base.t = (bo.ep_week(base.ep) - obs.ep_week(1)) * 604800 + bo.ep_tow(base.ep);
base.xyz = cfg.data.base_xyz(:)';

ne = numel(obs.ep_tow);
sol.week = obs.ep_week; sol.tow = obs.ep_tow;
sol.x = nan(ne, 3); sol.vel = nan(ne, 3); sol.clk = nan(ne, 1);
sol.Pxyz = nan(ne, 3, 3); sol.Pclk = nan(ne, 1);
sol.ns = zeros(ne, 1); sol.valid = false(ne, 1); sol.stat = repmat({''}, ne, 1);
sol.dop = nan(ne, 4); sol.q = zeros(ne, 1);
sol.ssr = nan(ne, 1); sol.dof = nan(ne, 1); sol.iter = zeros(ne, 1);
sol.nis = nan(ne, 1); sol.nis_dof = nan(ne, 1); sol.nrej = zeros(ne, 1);
sol.reinit = false(ne, 1); sol.n_excl = zeros(ne, 1); sol.excl = cell(ne, 1);
sol.ratio = nan(ne, 1); sol.ref = nan(ne, 1); sol.n_amb = zeros(ne, 1);
sol.n_init = zeros(ne, 1); sol.n_reset = zeros(ne, 1);
sol.nb = zeros(ne, 1);                       % 고정 대상 DD 모호정수 수
sol.n_fixrej = zeros(ne, 1);                 % ratio 는 통과했지만 고정해 잔차 검사에서 거부
sol.hold = false(ne, 1);                     % fix-and-hold 가상 측정을 넣은 epoch
sol.fix = cell(ne, 1);                       % 고정 결과: sat, freq, ref (대상 DD), T (고정 조합), N (= T·DD 정수), partial
sol.ratio_full = nan(ne, 1);                 % 전체 고정 시도의 ratio (sol.ratio 는 고정에 쓴 것: 부분 고정이면 부분의 ratio)
sol.par = false(ne, 1);                      % 부분 모호정수 결정으로 ratio 를 통과한 epoch (rtk.ar_subset)
sol.nfix = zeros(ne, 1);                     % 고정한 정수 조합 수 (전체 고정이면 nb)
sol.ps = nan(ne, 1);                         % 고정한 부분의 bootstrapping 성공률
sol.rej = cell(ne, 1);                       % 게이팅으로 뺀 행 id (sat + 100 f + 1000 코드)
sol.fix_wmax = nan(ne, 1);                   % ratio 통과 시 고정해 잔차의 max |v|/σ (fix_res_thres 와 비교)
sol.fix_wid = nan(ne, 1);                    % 그 최댓값의 행 id
sol.ion_on = false(ne, 1);                   % 전리층 상태를 추정한 epoch (rtk.iono 'est' | 'auto')
sol.trop_on = false(ne, 1);                  % 대류권 습윤지연 상태를 추정한 epoch (rtk.trop_est)
sol.ztd = nan(ne, 2);                        % 추정한 천정 습윤지연 [Z_rover, Z_base] [m]

cap = numel(obs.sat) * 2 * nf;
res = struct('epoch', zeros(cap, 1), 'sat', zeros(cap, 1), 'el', nan(cap, 1), 'az', nan(cap, 1), ...
    'v', nan(cap, 1), 'sigma', nan(cap, 1), 'w', nan(cap, 1), 'excluded', false(cap, 1), ...
    'type', zeros(cap, 1), 'freq', zeros(cap, 1), 'ref', zeros(cap, 1), 'v_fix', nan(cap, 1));      % ref: 이중차분의 기준 위성,  v_fix: 고정해의 잔차
nr = 0;

first = find([true; diff(obs.epoch_idx) ~= 0]);
last = [first(2:end) - 1; numel(obs.epoch_idx)];
ep_of = obs.epoch_idx(first);
snr = cell(numel(first), 2);                 % 관측 상태 (SNR, 슬립). 열: 이동국, 기준국
r_now = obs.header.approx_xyz(:)';           % 고도각용 이동국 위치: 근사 좌표, 해가 나오면 직전 해
xk = []; Pk = []; as = []; is = []; ts = []; t_prev = NaN; t_upd = NaN;
st_r = []; st_b = []; kb_prev = 0; slip_b = false(NS, nf); hold_b = [];
n_nisfail = 0; n_fix = 0;
nslip =struct('rover', zeros(1, 5), 'base', zeros(1, 5));      % 원인별 (1 LLI 2 GF 3 공백 4 MW, 5 합)
for j = 1:numel(first)
    prog('측위', j - 1, numel(first));
    i = ep_of(j);
    r = first(j):last(j);
    cP = 3 * (1:nf) - 2; cL = 3 * (1:nf);         % 주파수별 [P, SNR, L] 열 중 사용 주파수만
    ep = struct('week', obs.ep_week(i), 'tow', obs.ep_tow(i), 'sat', obs.sat(r), 'P', obs.val(r, 1), ...
        'Pf', obs.val(r, cP), 'Lf', obs.val(r, cL), 'lli', obs.lli(r, cL), 'sp', sp);
    ep.antc = antc;
    t = (ep.week - obs.ep_week(1)) * 604800 + ep.tow;

    % 2) 이동국 슬립 (기준국 유무와 무관하게 매 epoch 이력을 이어 간다). 파장은 위성별 (시스템마다 다름)
    [sr, st_r, si] = detect_slip(st_r, t, ep.sat, ep.Lf, ep.Pf, ep.lli, C.c ./ signal_rows(sp, ep.sat), rc);
    nslip.rover = nslip.rover + src_count(si.src);
    ep.Lf(si.hold) = NaN;                     % 'verify': 확인을 미룬 위상은 이번 측정에서 뺀다
    slip = false(NS, nf);
    slip = mark(slip, ep.sat, sr);
    sv = sat_posclk(ep.week, ep.tow, ep.sat, ep.P, nav);
    if j > 1 && all(isfinite(sol.x(ep_of(j - 1), :))), r_now = sol.x(ep_of(j - 1), :); end
    snr{j, 1} = obs_rows(i, ep.sat, obs.val(r, cP + 1), obs.val(r, cL), sr, si.src, sv, r_now, cfg.elev_mask_deg * pi / 180, 1);
    ep = snr_drop(ep, obs, r);                % SNR 마스크 (슬립 검출 뒤: 검출 이력은 끊기지 않음)

    % 1) 기준국
    [age, kb] = min(abs(base.t - t));
    if isempty(age) || age > rc.max_age_s
        sol.stat{i} = 'no_base';
        continue;
    end
    rb = base.first(kb):base.last(kb); ib = base.ep(kb);
    ep.base = struct('sat', bo.sat(rb), 'P', bo.val(rb, 1), 'L', bo.val(rb, 3), 'xyz', base.xyz, ...
        'Pf', bo.val(rb, cP), 'Lf', bo.val(rb, cL), 'lli', bo.lli(rb, cL));
    ep.base.sv = sat_posclk(bo.ep_week(ib), bo.ep_tow(ib), ep.base.sat, ep.base.P, nav);
    if kb ~= kb_prev                         % 같은 기준국 epoch 를 두 번 검사하지 않음
        [sb, st_b, sib] = detect_slip(st_b, base.t(kb), ep.base.sat, ep.base.Lf, ep.base.Pf, ep.base.lli, ...
            C.c ./ signal_rows(sp, ep.base.sat), rc);
        nslip.base = nslip.base + src_count(sib.src);
        snr{j, 2} = obs_rows(i, ep.base.sat, bo.val(rb, cP + 1), bo.val(rb, cL), sb, sib.src, ep.base.sv, base.xyz, cfg.elev_mask_deg * pi / 180, 2);
        slip_b = mark(false(NS, nf), ep.base.sat, sb);
        hold_b = sib.hold;
        kb_prev = kb;
    else
        slip_b(:) = false;
    end
    ep.base.Lf(hold_b) = NaN;                 % 같은 기준국 epoch 를 다시 쓸 때도 같은 위상을 뺀다
    ep.base.L = ep.base.Lf(:, 1);
    ep.base = snr_drop(ep.base, bo, rb);
    slip = slip | slip_b;

    % 3) 초기화 또는 예측
    if ~isempty(xk) && t - t_upd > rc.max_gap
        xk = [];
    end
    if isempty(xk)
        ep1 = ep; ep1.sp = sp1; ep1.Pf = ep.Pf(:, 1); ep1.Lf = ep.Lf(:, 1);
        ep1.base.Pf = ep.base.Pf(:, 1); ep1.base.Lf = ep.base.Lf(:, 1);
        fun_lsq = @(x) meas_model_dgnss(x, sm_lsq, ep1, sv, nav, cfg);
        [xl, Pl, li] = fde_lsq(fun_lsq, [base.xyz, zeros(1, sm_lsq.n - 3)]', cfg.lsq, cfg.fde);
        if ~li.converged || ~strcmp(li.stat, 'ok')
            sol.stat{i} = ['init_' li.stat];
            continue;
        end
        xk = zeros(sm.n, 1); Pk = zeros(sm.n);
        xk(sm.pos) = xl(1:3);
        Pk(sm.pos, sm.pos) = Pl(1:3, 1:3);
        if ~isempty(sm.vel), Pk(sm.vel, sm.vel) = cfg.ekf.init_sigma_vel^2 * eye(3); end
        as = []; is = []; ts = [];
        dt = 0;
        sol.reinit(i) = true;
        n_nisfail = 0;
    else
        dt = t - t_prev;
        [F, Q] = process_model(ecfg, dt, xk, sm);
        [xk, Pk] = ekf_predict(xk, Pk, F, Q);
    end
    t_prev = t;

    % 4) 모호정수 관리
    [xk, Pk, as, ai] = rtk_amb(xk, Pk, sm, ep, slip, t, dt, rc, as);
    sol.n_init(i) = ai.n_init; sol.n_reset(i) = ai.n_reset;
    ep.amb_act = as.act;
    % 4b) 전리층 상태 관리 (rtk.iono = 'est'; 사전 분산·과정잡음 ∝ 기선 길이)
    if ~isempty(sm.ion)
        [xk, Pk, is] = rtk_ion(xk, Pk, sm, ep, t, dt, norm(xk(sm.pos)' - base.xyz), rc, is);
        ep.ion_act = is.act; ep.ion_on = is.on; sol.ion_on(i) = is.on;
    end
    % 4c) 대류권 습윤지연 상태 관리 (rtk.trop_est = 'est' | 'auto')
    if ~isempty(sm.trp)
        [xk, Pk, ts] = rtk_trop(xk, Pk, sm, dt, norm(xk(sm.pos)' - base.xyz), rc, ts);
        ep.trop_on = ts.on; sol.trop_on(i) = ts.on;
    end

    % 4d) BeiDou GEO·IGSO 처리 (rtk.bds_geo_igso_ar = 'float' | 'exclude' | 'fix', 전리층 상태 추정 epoch 에만)
    %   진단 (2026-12-20, CHWN→CHNG 38 km·CHWN→PUSN 35 km, B1I+B3I, 정지):
    %   - 전리층 상태를 추정하면 BDS 고정이 거의 안 됨 (fix 4, 6). 전리층을 끄면 GEO 포함해도 고정됨 (PUSN 1047).
    %   - iono 끔 고정 정수를 참값으로 보면 float 모호정수 오차 b 는 위성마다 (λ₂b₂)/(λ₁b₁) ≈ γ = 1.51, 상관 1.00:
    %     전리층 상태 오차 e 가 모호정수로 샌 것 (위상 L_f = ρ − γ_f I + λ_f N_f → λ₁b₁ = e, λ₂b₂ = γe).
    %     전리층과 (모호정수의 같은 방향 변화)를 가르는 정보는 사실상 코드뿐이다.
    %   - 필터 σ ≈ 0.1 cycle 인데 실제 오차 RMS 는 GEO 1.3–1.7 cycle (z RMS ≈ 15), IGSO·MEO 0.5–1 (z 4–8):
    %     코드 다중경로의 크기는 모델(eratio)보다 작지만 상관 시간이 길다 (MP 조합: GEO 17 분~수 시간,
    %     BDS-2 IGSO 9 분, BDS-3 MEO 6 분, 30 s 자료). 필터는 매 epoch 코드를 독립으로 보아 √(τ/Δt) 배 과신하고,
    %     GEO 는 기하가 변하지 않아 하루 내내 같은 다중경로·전리층 오차가 모호정수에 남는다.
    %   - 대책 비교 (fix / 오고정, CHNG·PUSN): 전체 4/0·6/0, GEO 제외 877/0·482/0,
    %     GEO 코드 분산 ×100 201/0·16/0 (×10⁴ 도 같음), success_rate 9·28 (PUSN 오고정 4), ar_max_std 효과 없음
    %     (σ 를 과신하므로 분산 기준으로 걸러지지 않음), GEO+IGSO 를 고정에서만 빼고 float 유지 1384/0·1841/0.
    %   → 'float' (기본): GEO·IGSO 를 측정에는 쓰고 (float 해의 기하·수렴에 기여) 모호정수는 고정하지 않으며,
    %     기준 위성으로도 고르지 않는다 (기준 위성 오차는 그 시스템의 모든 DD 에 공통으로 들어감).
    %     고정해 위치는 MEO 의 고정 모호정수가 정한다. GEO 의 전리층·다중경로 편향은 float 모호정수가 흡수한다.
    %     'exclude': 측정에서도 뺀다.  'fix': 다른 위성과 같이 고정 (비교용).
    %   전리층을 추정하지 않는 epoch (단기선, 단일 주파수) 에서는 GEO·IGSO 도 정상 고정되므로 적용하지 않는다.
    rcf = rc; rcf.ar_excl_sats = [];
    ep.ref_avoid = []; ep.sat_excl = [];
    if any(sp.sys == 'C') && ~strcmpi(rc.bds_geo_igso_ar, 'fix') && ~isempty(sm.ion) && is.on
        gi = bds_geo_igso();
        if strcmpi(rc.bds_geo_igso_ar, 'float')
            rcf.ar_excl_sats = gi; ep.ref_avoid = gi;
        else
            ep.sat_excl = gi;
        end
    end

    % 5) 기준 위성 고정 후 갱신
    [~, ~, ~, m0] = meas_model_rtk(xk, sm, ep, sv, nav, cfg);
    ep.ref = m0.epoch.ref;
    if m0.epoch.ns < rc.min_sats
        sol = store(sol, i, xk, Pk, sm, m0.epoch, 'lack');
        continue;
    end
    fun = @(x) meas_model_rtk(x, sm, ep, sv, nav, cfg);
    [xu, Pu, ui] = ekf_update(xk, Pk, fun, ecfg, cfg.fde);
    sol.n_excl(i) = numel(ui.excl); sol.excl{i} = ui.excl;
    if ui.updated
        xk = xu; Pk = Pu; t_upd = t; stat = 'float'; n_nisfail = 0;
    elseif ui.nis_fail
        stat = 'nis'; n_nisfail = n_nisfail + 1;
    else
        stat = 'lack';
    end
    sol = store(sol, i, xk, Pk, sm, m0.epoch, stat);
    sol.nis(i) = ui.nis; sol.nis_dof(i) = ui.dof; sol.nrej(i) = numel(ui.rej_sat); sol.rej{i} = ui.rej_sat;
    sol.ref(i) = ep.ref(1); sol.n_amb(i) = sum(as.act(:));    % 첫 시스템의 기준 위성 (전체는 sol.fix{i}.ref)
    if ~isempty(sm.trp) && ts.on, sol.ztd(i, :) = xk(sm.trp)'; end

    % 6) 모호정수 고정 (rc.ar_enable, rc.ar_mode: 'continuous' | 'fix_and_hold', rc.ar_subset)
    fixed = false;
    if ui.updated && rc.ar_enable
        [xf, Pf, fi] = rtk_fix(xk, Pk, sm, as, ui.model, ep.ref, rcf);
        sol.ratio(i) = fi.ratio; sol.nb(i) = fi.nb; sol.ratio_full(i) = fi.ratio_full; sol.ps(i) = fi.ps;
        if fi.ok
            % 고정해 검증 (RTKLIB relpos valpos 와 같음): 고정 상태로 다시 계산한 잔차가 모두
            %   |v_i| ≤ fix_res_thres · σ_i 이어야 한다. 잘못된 정수는 위상 잔차를 수 cm 이상 키운다.
            [vf, ~, Rf, mf] = fun(xf);
            wf = abs(vf) ./ sqrt(diag(Rf));
            [sol.fix_wmax(i), kw] = max(wf); sol.fix_wid(i) = mf.id(kw);
            if all(wf <= rc.fix_res_thres)
                fixed = true;
                sol = store(sol, i, xf, Pf, sm, m0.epoch, 'fix');
                sol.fix{i} = struct('sat', fi.sat, 'freq', fi.freq, 'ref', fi.ref, 'T', fi.T, 'N', fi.N, 'partial', fi.partial);
                sol.par(i) = fi.partial; sol.nfix(i) = fi.nfix;
            else
                sol.n_fixrej(i) = 1;
            end
        end
    end
    if fixed
        n_fix = n_fix + 1;
        % fix-and-hold: 연속 고정이 hold_min_fix 이상이면 고정 정수를 가상 측정으로 float 필터에 넣는다
        %   z = ǎ,  H = D,  R = hold_var · I   (RTKLIB holdamb, VAR_HOLDAMB = 0.001 cycle²)
        %   → 이후 float 모호정수가 정수 근처에 묶여 다음 epoch 의 고정이 쉬워진다 (잘못 고정하면 오래 남는 위험)
        if strcmpi(rc.ar_mode, 'fix_and_hold') && n_fix >= rc.hold_min_fix
            Dh = fi.D;
            vh = fi.N - Dh * xk;
            S = Dh * Pk * Dh' + rc.hold_var * eye(numel(vh));
            K = (Pk * Dh') / S;
            xk = xk + K * vh;
            IKH = eye(sm.n) - K * Dh;
            Pk = IKH * Pk * IKH' + rc.hold_var * (K * K');
            Pk = (Pk + Pk') / 2;
            sol.hold(i) = true;
        end
    else
        n_fix = 0;
    end
    % 게이팅·w-검정으로 빠진 위상 행 → 그 위성 모호정수 재시작 (놓친 슬립 가능성)
    if rc.reset_on_reject
        bad = [ui.rej_sat(:); ui.excl(:)];
        bad = bad(bad < 10000);                      % 위상 행 (id = sat + 1000 f, meas_model_rtk)
        for q = 1:numel(bad)
            s = mod(bad(q), 1000); f = floor(bad(q) / 1000);
            jj = sm.amb(s, f);
            xk(jj) = 0; Pk(jj, :) = 0; Pk(:, jj) = 0; as.act(s, f) = false;
        end
    end
    if ui.gate_fail || n_nisfail >= cfg.ekf.nis_max_fail
        sol.valid(i) = false; sol.q(i) = 0; sol.stat{i} = ternary(ui.gate_fail, 'gate_fail', 'nis');
        xk = []; n_nisfail = 0;
    end
    if ui.updated
        n0 = nr;
        [res, nr] = add_res(res, nr, i, ui.model, ui.v_post, ui.sig, ui.w, false);
        % 고정해의 잔차 (위의 고정해 검증에서 계산한 vf). 실수 모호정수는 위상 오차 일부를 흡수하므로 float 잔차는 작아 보인다:
        %   2026-12-01 하루, L2 위상 RMS 가 18 km (SEJN→CNJU) 7.6 → 9.9 mm, 86.5 km (SEJN→SUWN, 전리층 추정) 3.5 → 3.6 mm
        res.v_fix(n0 + 1:nr) = NaN;
        if fixed
            [in, jj] = ismember(ui.model.id, mf.id); kk = n0 + (1:nr - n0)';
            res.v_fix(kk(in)) = vf(jj(in));
        end
        [res, nr] = add_res(res, nr, i, ui.excl_model, ui.excl_v, ui.excl_sig, ui.excl_w(:), true);
    end
end
fn = fieldnames(res);
for k = 1:numel(fn), res.(fn{k}) = res.(fn{k})(1:nr); end
res.obs_tab = obs_pack(snr);              % 이동국·기준국의 SNR 과 슬립 (obs_rows)
aux.sm = sm; aux.as = as; aux.is = is; aux.ts = ts; aux.antc = antc; aux.x = xk; aux.P = Pk; aux.base = base; aux.sp = sp;
aux.nslip = nslip; aux.err_scale = err_k; aux.cfg = cfg; aux.obs = obs; aux.nav = nav;
end

% ========================================================================
function sol = store(sol, i, x, P, sm, ee, stat)
sol.x(i, :) = x(sm.pos)';
if ~isempty(sm.vel), sol.vel(i, :) = x(sm.vel)'; end
sol.Pxyz(i, :, :) = P(sm.pos, sm.pos);
sol.ns(i) = ee.ns;
if ee.ns >= 1, sol.dop(i, :) = compute_dop(ee.az, ee.el); end
sol.stat{i} = stat;
sol.valid(i) = any(strcmp(stat, {'float', 'fix'}));
sol.q(i) = 2 * strcmp(stat, 'float') + strcmp(stat, 'fix');    % RTKLIB 품질: 1 fix, 2 float
end

function m = mark(m, sat, s)
for k = 1:numel(sat)
    if sat(k) >= 1 && sat(k) <= size(m, 1), m(sat(k), :) = m(sat(k), :) | s(k, :); end
end
end

function c = src_count(src)
c = [sum(src == 1), sum(src == 2), sum(src == 3), sum(src == 4), sum(src > 0)];
end

function y = ternary(c, a, b)
if c, y = a; else, y = b; end
end

function [res, nr] = add_res(res, nr, i, mi, v, sig, w, excluded)
m = numel(v);
if m == 0, return; end
k = nr + (1:m);
res.epoch(k) = i; res.sat(k) = mi.sat; res.el(k) = mi.el; res.az(k) = mi.az;
res.v(k) = v; res.sigma(k) = sig;
if numel(w) ~= m, res.w(k) = NaN; else, res.w(k) = w; end
res.excluded(k) = excluded; res.type(k) = mi.type; res.freq(k) = mi.freq; res.ref(k) = mi.ref;
nr = nr + m;
end
