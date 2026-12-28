function [sol, res, aux] = run_positioning(cfg, prog)
% RUN_POSITIONING  설정에 따라 관측·항법 파일을 읽고 epoch 마다 위치를 추정한다.
%
%   [sol, res, aux] = run_positioning(cfg)
%   [sol, res, aux] = run_positioning(cfg, prog)
%   입력: cfg  - load_config 결과
%         prog - (선택) 진행 상황을 받는 함수 prog(단계 이름, i, n): 단계의 n 개 가운데 i 개까지 옴. 계산에는 관여하지 않는다.
%                중지: prog 안에서 오류를 내면 그 오류가 그대로 부른 쪽으로 나간다 (해는 돌려주지 않음). 그래서 중지용 상태나
%                검사가 측위 코드에 들어가지 않는다 (Python 이식: 콜백에서 예외). n = NaN: 얼마나 남았는지 모르는 단계
%   출력: sol - epoch 별 해 (N×1 / N×3 / N×3×3 배열)
%               week, tow, x (ECEF), vel (EKF-PV), clk (c·dtr [m]), Pxyz (위치 공분산 ECEF), Pclk,
%               ns (사용 위성 수), valid, stat, dop (N×4), q (RTKLIB 품질: 5=single, 0=없음)
%               LSQ: ssr (vᵀWv), dof (m-4), iter
%               EKF: nis (νᵀS⁻¹ν), nis_dof (m), nrej (게이팅 제외 수), reinit (재초기화 epoch)
%               stat (해가 없거나 무효인 이유): 'ok'·'init' = 유효 해
%                 'lack' 위성 < 4 (선택 주파수 신호가 모자람 포함),  'diverge' LSQ 미수렴,  'no_base' 기준국 없음,
%                 'chi2'·'gdop' LSQ 품질 검사,  'nis' EKF NIS 검사,  'gate_fail' EKF 게이팅,  'init_*' EKF 초기화 실패
%                 '' (빈 값) = 처리되지 않은 epoch
%         res - 사후 잔차 long table: epoch, sat, el, az, v, sigma
%         aux - obs, nav, cfg, sm (분석·테스트용), sp (signal_plan), avail (signal_avail: 신호 충분성)
%
% 신호·주파수 (cfg.signals.G, cfg.freq_mode → signal_plan):
%   주파수마다 [의사거리, SNR, 위상] 을 읽고, 헤더에 코드가 없으면 오류 (check_signal_header),
%   측위 전에 epoch 별 사용 가능 위성 수로 충분성을 판단한다 (signal_avail, cfg.signal_check).
%   해는 위성 ≥ 4 일 때만 낸다: LSQ 는 lsq.min_sats, EKF 는 ekf.min_sats (기본 4) 미만이면 'lack'.
%
% 처리 흐름 (epoch 마다):
%   1) sat_posclk : 송신 시각의 위성 위치·시계 (수신기 위치와 무관 → 한 번만)
%   2) 측정 모델 핸들 fun(x) = meas_model_<mode>(x, sm, ep, sv, nav, cfg)
%   3) 추정기
%      'lsq': fde_lsq(fun, x0) = lsq_solve + 위성 단위 FDE (cfg.fde) + 품질 검사 (RTKLIB valsol)
%             - vᵀWv > χ²(1-α, m-4) → 'chi2',  GDOP > max_gdop → 'gdop'
%             - FDE 로 뺀 위성: sol.excl{i}, sol.n_excl,  res.excluded = true (잔차는 최종 해 기준)
%             RTKLIB 은 이런 epoch 를 출력하지 않는다. 여기서는 valid=false, q=0 으로 표시만 한다.
%      'ekf': (첫 epoch / 공백 > max_gap / 게이팅 실패 시) LSQ 로 초기화
%             그 외: 예측 → (allan 시계) 시계 점프 검사 → 갱신
%   4) 해·잔차 저장
%
% 설계 이유: 측위 방식(mode)은 측정 모델 함수로, 추정기(estimator)는 별도 함수로 분리하고
%   이 파일의 루프만 공통으로 둔다. RTK/PPP 는 mode 분기와 state_map 만 추가하면 된다.
% mode 'dgnss': 기준국 관측(cfg.data.base_obs)을 같이 읽어 epoch 마다 ep.base 로 넘긴다.
%   상태 배치는 SPP 와 같고, 시계 상태가 "수신기 간 상대 시계" 가 된다 (meas_model_dgnss).
%   기준국 epoch 가 cfg.dgnss.max_age_s 안에 없으면 그 epoch 는 'no_base'.

root = cfg.root;
if nargin < 2 || isempty(prog), prog = @(varargin) []; end
% 신호: 주파수 k 마다 [의사거리, SNR, 위상] 3열 → 열 3k−2, 3k−1, 3k (signal_plan, cfg.freq_mode)
sp = signal_plan(cfg);
% 궤도력: 사용하는 시스템만 (GPS 만이면 예전과 같은 표). Galileo 궤도력 종류는 cfg.gal_nav
nav = read_rinex_nav(abs_path(root, cfg.data.nav), struct('systems', sp.sys, 'gal_nav', cfg.gal_nav, ...
    'progress', @(i, n) prog('방송궤도력 읽기', i, n)));
% nav_compat = 'rtklib': RTKLIB 2.4.3 의 궤도력 중복 제거·Galileo BGD 선택을 그대로 흉내 냄 (비교 검증용, nav_rtklib_uniq)
if strcmpi(cfg.nav_compat, 'rtklib'), nav = nav_rtklib_uniq(nav); end
sp.glo_frq = nav.glo_frq;      % GLONASS FDMA 채널 (위성별 주파수, signal_rows)
need_phase = (strcmpi(cfg.mode, 'dgnss') && cfg.dgnss.require_phase) || any(strcmpi(cfg.mode, {'rtk', 'ppp'}));
obs = read_obs_signals(abs_path(root, cfg.data.obs), sp, need_phase, ['이동국 ' file_label(cfg.data.obs)], @(i, n) prog('이동국 관측 파일 읽기', i, n));
chk = @(i, n) prog('신호 확인', i, n);
[obs.snr_bad, sl, sn] = snr_mask(obs, sp, cfg, '이동국');       % 신호가 약한 관측 (snr_drop 으로 뺀다)
if strcmpi(cfg.mode, 'rtk')
    % RTK: 별도 루프 (EKF 전용, 모호정수 관리·슬립 검출). 측정 모델·EKF 함수는 공유
    bo = read_obs_signals(abs_path(root, cfg.data.base_obs), sp, true, ['기준국 ' file_label(cfg.data.base_obs)], @(i, n) prog('기준국 관측 파일 읽기', i, n));
    [bo.snr_bad, sl2, sn2] = snr_mask(bo, sp, cfg, '기준국');
    avail = add_snr(signal_avail(obs, bo, sp, nav, cfg, cfg.data.base_xyz(:)', chk), [sl, sl2], [sn, sn2]);      % 결과 저장(write_outputs)과 요약에 쓴다
    [sol, res, aux] = run_rtk(cfg, obs, bo, nav, sp, prog);
    aux.avail = avail;
    return;
end
if strcmpi(cfg.mode, 'ppp')
    % PPP: 별도 루프 (정밀궤도·시계, 비차분 IF, float 모호). 신호 충분성은 SPP 와 같이 헤더 근사 좌표로 판단
    avail = signal_avail(obs, [], sp, nav, cfg, obs.header.approx_xyz, chk);
    [sol, res, aux] = run_ppp(cfg, obs, nav, sp, prog);
    aux.avail = add_snr(avail, sl, [sn, aux.pp.note]);
    return;
end

base = [];
bo = [];
switch lower(cfg.mode)
    case 'spp'
        model = @meas_model_spp;
    case 'dgnss'
        % 기준국 관측: 이동국과 같은 코드. epoch 를 시각 키(ms)로 찾는다.
        model = @meas_model_dgnss;
        bo = read_obs_signals(abs_path(root, cfg.data.base_obs), sp, need_phase, ['기준국 ' file_label(cfg.data.base_obs)], @(i, n) prog('기준국 관측 파일 읽기', i, n));
        [bo.snr_bad, sl2, sn2] = snr_mask(bo, sp, cfg, '기준국'); sl = [sl, sl2]; sn = [sn, sn2];
        bf = find([true; diff(bo.epoch_idx) ~= 0]);
        base.obs = bo;
        base.first = bf;
        base.last = [bf(2:end) - 1; numel(bo.epoch_idx)];
        base.ep = bo.epoch_idx(bf);
        base.t = (bo.ep_week(base.ep) - obs.ep_week(1)) * 604800 + bo.ep_tow(base.ep);
        base.xyz = cfg.data.base_xyz(:)';
    otherwise
        error('run_positioning:mode', '지원하지 않는 mode: %s', cfg.mode);
end

% 신호 충분성 (측위 전 판단): 고도각은 기준국(DGNSS) 또는 헤더 근사 좌표(SPP)에서 계산
if isempty(base), pos_chk = obs.header.approx_xyz; else, pos_chk = base.xyz; end
avail = add_snr(signal_avail(obs, bo, sp, nav, cfg, pos_chk, chk), sl, sn);
if ~avail.ok
    msg = sprintf('%s\n', avail.lines{:});
    if strcmpi(cfg.signal_check.on_fail, 'error')
        error('run_positioning:signal', '선택한 신호로는 측위에 충분하지 않습니다.\n%s', msg);
    end
    warning('run_positioning:signal', '선택한 신호가 측위에 충분하지 않을 수 있습니다 (해 없음 epoch 가 많아짐).\n%s', msg);
end
est = lower(cfg.estimator);
% 시계 상태를 가진 시스템 (qzss_isb = false: QZSS 는 GPS 시계를 같이 씀, RTKLIB 2.4.3 과 같음)
ssys = sp.sys; share = '';
if ~cfg.qzss_isb && any(ssys == 'J'), ssys(ssys == 'J') = []; share = 'J'; end
sm = state_map(est, cfg.ekf, [], ssys); sm.share = share;
sm_lsq = state_map('lsq', [], [], ssys); sm_lsq.share = share;
nsys = numel(ssys);

ne = numel(obs.ep_tow);
sol.week = obs.ep_week; sol.tow = obs.ep_tow;
sol.x = nan(ne, 3); sol.vel = nan(ne, 3); sol.clk = nan(ne, 1);
sol.Pxyz = nan(ne, 3, 3); sol.Pclk = nan(ne, 1);
sol.ns = zeros(ne, 1); sol.valid = false(ne, 1); sol.stat = repmat({''}, ne, 1);
sol.dop = nan(ne, 4); sol.q = zeros(ne, 1);
sol.ssr = nan(ne, 1); sol.dof = nan(ne, 1); sol.iter = zeros(ne, 1);
sol.nis = nan(ne, 1); sol.nis_dof = nan(ne, 1); sol.nrej = zeros(ne, 1);
sol.reinit = false(ne, 1);
% 시스템 간 Bias ISB_s = c·dtr_s − c·dtr_기준 [m] (systems 의 둘째부터, 위성이 없는 epoch 은 NaN). sol.ns_sys: 시스템별 사용 위성 수
% sol.isb 열 = ssys(2:end) (시계 상태가 있는 시스템), sol.ns_sys 열 = sp.sys (사용 시스템 전부)
sol.isb = nan(ne, nsys - 1); sol.ns_sys = zeros(ne, numel(sp.sys)); sol.systems = sp.sys; sol.isb_sys = ssys(2:end);
n_clkjump = 0;
n_nisfail = 0;                % EKF NIS 검사 연속 실패 횟수

cap = numel(obs.sat);
res.epoch = zeros(cap, 1); res.sat = zeros(cap, 1); res.el = nan(cap, 1);
res.az = nan(cap, 1); res.v = nan(cap, 1); res.sigma = nan(cap, 1);
res.w = nan(cap, 1); res.excluded = false(cap, 1);
nr = 0;
sol.n_excl = zeros(ne, 1); sol.excl = cell(ne, 1);   % FDE 로 제외한 위성 수, 위성 번호

first = find([true; diff(obs.epoch_idx) ~= 0]);
last = [first(2:end) - 1; numel(obs.epoch_idx)];
ep_of = obs.epoch_idx(first);

snr_b = cell(numel(first), 1); kb_snr = 0;      % DGNSS 기준국의 SNR
x0 = zeros(sm_lsq.n, 1);     % LSQ 초기값 (직전 해)
xk = []; Pk = []; t_prev = []; t_upd = [];
sb2 = [];                    % 위성별 Bias 정상상태 분산 (sat_bias 사용 시)
for j = 1:numel(first)
    prog('측위', j - 1, numel(first));
    i = ep_of(j);
    r = first(j):last(j);
    ep.week = obs.ep_week(i); ep.tow = obs.ep_tow(i);
    ep.sat = obs.sat(r); ep.P = obs.val(r, 1); ep.L = obs.val(r, 3);
    ep.Pf = obs.val(r, 1:3:end); ep.Lf = obs.val(r, 3:3:end);   % 주파수별 의사거리·위상 (n×nf)
    ep.lli = obs.lli(r, 3:3:end);                                % 주파수별 위상 LLI (RTK 사이클 슬립)
    ep.sp = sp;
    sv = sat_posclk(ep.week, ep.tow, ep.sat, ep.P, nav);
    ep = snr_drop(ep, obs, r);
    if ~isempty(base)
        % 같은 시각(또는 max_age_s 이내 가장 가까운)의 기준국 epoch
        t = (ep.week - obs.ep_week(1)) * 604800 + ep.tow;
        [age, kb] = min(abs(base.t - t));
        if isempty(age) || age > cfg.dgnss.max_age_s
            sol.stat{i} = 'no_base';
            continue;
        end
        rb = base.first(kb):base.last(kb);
        bo = base.obs; ib = base.ep(kb);
        ep.base = struct('sat', bo.sat(rb), 'P', bo.val(rb, 1), 'L', bo.val(rb, 3), 'xyz', base.xyz, ...
            'Pf', bo.val(rb, 1:3:end), 'Lf', bo.val(rb, 3:3:end), 'lli', bo.lli(rb, 3:3:end));
        % 기준국 위성 위치는 기준국 자신의 수신 시각·의사거리로 (RTKLIB satposs 와 같음)
        ep.base.sv = sat_posclk(bo.ep_week(ib), bo.ep_tow(ib), ep.base.sat, ep.base.P, nav);
        ep.base = snr_drop(ep.base, bo, rb);
        if kb ~= kb_snr                      % 기준국 간격이 더 길면 한 번만 적는다
            snr_b{j} = obs_rows(i, ep.base.sat, bo.val(rb, 2), bo.val(rb, 3), [], [], ep.base.sv, base.xyz, cfg.elev_mask_deg * pi / 180, 2); kb_snr = kb;
        end
    end
    fun_lsq = @(x) model(x, sm_lsq, ep, sv, nav, cfg);

    % ---------------- LSQ (LSQ 모드, 또는 EKF 초기화)
    % 공백 판단은 "마지막 측정 갱신 이후 경과 시간" (t_upd): 위성 부족으로 예측만 이어진 구간도 공백으로 본다
    need_init = strcmp(est, 'ekf') && (isempty(xk) || ...
        time_diff(ep.week, ep.tow, t_upd(1), t_upd(2)) > cfg.ekf.max_gap);
    if strcmp(est, 'lsq') || need_init
        % 초기값: 직전 해(warm start, RTKLIB pntpos 와 같음). 직전 해가 없으면(첫 epoch) 지구 중심 대신
        % Bancroft 닫힌 해를 쓴다 (cfg.lsq.init = 'bancroft'). 'zero' 이면 지구 중심 (RTKLIB 과 동일).
        xi = x0;
        if ~any(x0) && strcmpi(cfg.lsq.init, 'bancroft')
            C = gnss_const();
            k = sv.ok & isfinite(ep.P);
            [xb, bi] = bancroft(sv.rs(k, :), ep.P(k) + C.c * sv.dts(k));
            if bi.ok
                xi(1:3) = xb(1:3);
                % SPP: 시계 = 수신기 시계. DGNSS: 시계 상태가 수신기 간 상대 시계라 0 으로 둔다
                % (측정식이 시계에 대해 선형이므로 첫 반복에서 바로 결정된다)
                if strcmpi(cfg.mode, 'spp'), xi(sm_lsq.sysclk) = xb(4); end   % 시스템별 시계 모두 같은 값에서 시작
            end
        end
        % LSQ + 위성 단위 FDE(cfg.fde) + 품질 검사(χ², GDOP)
        [x, P, info] = fde_lsq(fun_lsq, xi, cfg.lsq, cfg.fde);
        sol.iter(i) = info.iter;
        sol.ns(i) = info.m;
        sol.n_excl(i) = numel(info.excl);
        sol.excl{i} = info.excl;
        if ~info.converged
            sol.stat{i} = info.stat;
            continue;
        end
        dop = info.dop;
        stat = info.stat;
        if strcmp(stat, 'ok'), x0 = x; end
        if strcmp(est, 'lsq')
            sol = store(sol, i, x(1:3), [], x(4), P(1:3, 1:3), P(4, 4), info.m, dop, stat);
            sol.ssr(i) = info.ssr; sol.dof(i) = info.dof;
            sol.ns_sys(i, :) = count_sys(info.model.sat, sp.sys);
            if nsys > 1
                isb = x(sm_lsq.sysclk(2:end)) - x(4);
                isb(ismember(sm_lsq.sysclk(2:end), info.unobs)) = NaN;
                sol.isb(i, :) = isb';
            end
            [res, nr] = add_res(res, nr, i, info.model, info.v, info.sig, info.w, false);
            [res, nr] = add_res(res, nr, i, info.excl_model, info.excl_v, info.excl_sig, info.excl_w(:), true);
            continue;
        end
        % EKF 초기화: 품질 검사를 통과한 LSQ 해만 사용
        if ~strcmp(stat, 'ok')
            sol.stat{i} = ['init_' stat];
            continue;
        end
        if ~isempty(sm.bias), sb2 = sat_bias_var(sb2, cfg.ekf.sat_bias, info.model); end
        [xk, Pk] = ekf_init(x, P, sm, cfg.ekf, sb2);
        t_prev = [ep.week, ep.tow]; t_upd = t_prev;
        sol.reinit(i) = true;
        sol = store(sol, i, xk(sm.pos), xk(sm.vel), xk(sm.clk), Pk(sm.pos, sm.pos), ...
                    Pk(sm.clk, sm.clk), info.m, dop, 'init');
        sol.ns_sys(i, :) = count_sys(info.model.sat, sp.sys);
        if nsys > 1, sol.isb(i, :) = xk(sm.isb)'; end
        [res, nr] = add_res(res, nr, i, info.model, info.v, info.sig, info.w, false);
        [res, nr] = add_res(res, nr, i, info.excl_model, info.excl_v, info.excl_sig, info.excl_w(:), true);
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
    [xu, Pu, ui] = ekf_update(xk, Pk, fun, cfg.ekf, cfg.fde);
    sol.n_excl(i) = numel(ui.excl);
    sol.excl{i} = ui.excl;
    if ui.updated
        xk = xu; Pk = Pu;
        if ~isempty(sm.bias), sb2 = sat_bias_var(sb2, cfg.ekf.sat_bias, ui.model); end
        stat = 'ok';
        n_nisfail = 0;
        t_upd = [ep.week, ep.tow];
    elseif ui.nis_fail
        stat = 'nis';                   % NIS 검사 실패: 갱신 안 함, 예측값을 무효 해로 기록
        n_nisfail = n_nisfail + 1;
    else
        % 위성 부족 (< ekf.min_sats, 기본 4 = 미지수 수): 측정 갱신 없이 예측만 → 해로 내지 않는다
        % (RTKLIB relpos 도 위성 < 4 이면 SOLQ_NONE). 필터는 예측 상태를 이어 가고, 공백이
        % max_gap 을 넘으면 LSQ 로 재초기화된다.
        stat = 'lack';
    end
    dop = compute_dop(ui.model.az, ui.model.el);
    sol = store(sol, i, xk(sm.pos), xk(sm.vel), xk(sm.clk), ...
                Pk(sm.pos, sm.pos), Pk(sm.clk, sm.clk), ui.m, dop, stat);
    if ui.gate_fail
        % 사전 상태가 측정과 크게 어긋남(절반 이상이 5σ 밖) → 이 해는 무효, 다음 epoch 에 LSQ 재초기화
        sol.stat{i} = 'gate_fail'; sol.valid(i) = false; sol.q(i) = 0;
        xk = [];
    end
    if ui.nis_fail
        % 이 epoch 의 측정이 예측과 맞지 않음 → 해는 무효. 연속 nis_max_fail 회 실패하면 측정이 아니라
        % 사전 상태(또는 필터 모델)가 틀렸다고 보고 다음 epoch 에 LSQ 로 재초기화한다 (발산 방지).
        sol.valid(i) = false; sol.q(i) = 0;
        if n_nisfail >= cfg.ekf.nis_max_fail
            xk = []; n_nisfail = 0;
        end
    end
    sol.nis(i) = ui.nis; sol.nis_dof(i) = ui.dof; sol.nrej(i) = numel(ui.rej_sat);
    if ~isempty(ui.model), sol.ns_sys(i, :) = count_sys(ui.model.sat, sp.sys); end
    if nsys > 1 && ~isempty(xk), sol.isb(i, :) = xk(sm.isb)'; end      % 검사에 실패해 재초기화를 기다리는 epoch 은 상태가 비어 있다
    if ui.updated
        [res, nr] = add_res(res, nr, i, ui.model, ui.v_post, ui.sig, ui.w, false);
        [res, nr] = add_res(res, nr, i, ui.excl_model, ui.excl_v, ui.excl_sig, ui.excl_w(:), true);
    end
end
fn = fieldnames(res);
for k = 1:numel(fn)
    res.(fn{k}) = res.(fn{k})(1:nr);
end
% 신호 세기 [dBHz] (첫 주파수의 S 코드): 측위에 쓰지 않더라도 다중경로·차폐를 살펴보는 지표로 잔차와 함께 남긴다
[ok, loc] = ismember(res.epoch * 1000 + res.sat, obs.epoch_idx(:) * 1000 + obs.sat(:));
res.snr = nan(nr, 1);
res.snr(ok) = obs.val(loc(ok), 2);
res.snr(res.snr <= 0) = NaN;             % 0 = 기록 없음
if ~isempty(base), res.obs_tab = obs_pack(snr_b); end      % 기준국 SNR 은 잔차 행이 없으므로 따로
if strcmpi(cfg.mode, 'dgnss')
    sol.q(sol.valid) = 4;                % RTKLIB 품질 코드: 4 = DGPS
end
aux.obs = obs; aux.nav = nav; aux.cfg = cfg; aux.sm = sm;
aux.n_clkjump = n_clkjump;
aux.base = base;
aux.sp = sp;
aux.avail = avail;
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
sol.valid(i) = any(strcmp(stat, {'ok', 'init'}));
sol.q(i) = 5 * sol.valid(i);
end

function av = add_snr(av, lines, note)
% 신호 충분성 문구 뒤에 SNR 마스크의 결과와 알림(SNR, PPP 의 없는 파일)을 붙인다 (요약과 GUI 가 함께 쓴다)
av.note = note;
av.lines = [reshape(av.lines, 1, []), lines, strcat({'[알림] '}, note)];
end

function c = count_sys(sat, sys)
% 시스템별 위성 수 (1×numel(sys))
s = sat_sys(sat);
c = arrayfun(@(q) sum(s == q), sys);
end

function [res, nr] = add_res(res, nr, i, mi, v, sig, w, excluded)
% 잔차 행 추가. w: w-검정 통계량 (FDE 를 하지 않았으면 빈 값 → NaN)
% excluded = true: FDE 로 제외한 위성. v 는 최종 해(제외 후)에서 계산한 잔차, w 는 제외할 때의 값
m = numel(v);
if m == 0, return; end
k = nr + (1:m);
res.epoch(k) = i; res.sat(k) = mi.sat; res.el(k) = mi.el;
res.az(k) = mi.az; res.v(k) = v; res.sigma(k) = sig;
if numel(w) ~= m, res.w(k) = NaN; else, res.w(k) = w; end
res.excluded(k) = excluded;
nr = nr + m;
end

function s = file_label(f)
% 안내 문구용 이름: 파일 목록이면 "첫 파일 외 n개"
if iscell(f) && numel(f) > 1
    s = sprintf('%s 외 %d개', f{1}, numel(f) - 1);
else
    s = char(f);
end
end

function obs = read_obs_signals(file, sp, need_phase, label, progress)
% 선택 신호를 [의사거리, SNR, 위상] × 주파수 열로 읽는다. 헤더 확인 후 위상 코드가 대체되면 다시 읽는다.
% 여러 시스템이면 시스템마다 자기 코드를 같은 열 배치로 읽는다 (read_rinex_obs 의 시스템별 코드 struct).
codes = struct(); ph0 = struct();
for s = sp.sys
    p = sp.by.(s);
    codes.(s) = reshape([p.codes; p.snr; p.phase], 1, []);
    ph0.(s) = p.phase;
end
obs = read_rinex_obs(file, struct('systems', sp.sys, 'codes', codes, 'progress', progress));
[~, phase_by] = check_signal_header(obs.header, sp, need_phase, label);
if ~isequal(phase_by, ph0)
    for s = sp.sys
        p = sp.by.(s);
        codes.(s) = reshape([p.codes; p.snr; phase_by.(s)], 1, []);
    end
    obs = read_rinex_obs(file, struct('systems', sp.sys, 'codes', codes, 'progress', progress));
end
end

function p = abs_path(root, p)
% 상대 경로 → root 기준 절대 경로. 셀 배열(시간별 파일 목록)이면 각각 바꾼다
if iscell(p)
    p = cellfun(@(q) abs_path(root, q), p, 'UniformOutput', false);
    return;
end
if isempty(regexp(p, '^([A-Za-z]:[\\/]|[\\/])', 'once'))
    p = fullfile(root, p);
end
end
