function [sol, res, aux] = run_ppp(cfg, obs, nav, sp, prog)
% RUN_PPP  PPP 측위 엔진 (EKF, 비차분 IF 위상·코드, 정밀궤도·시계, float 모호).
%
%   [sol, res, aux] = run_ppp(cfg, obs, nav, sp)
%   [sol, res, aux] = run_ppp(cfg, obs, nav, sp, prog)
%   입력: cfg (mode 'ppp', cfg.ppp, cfg.ekf, cfg.weight, cfg.data.sp3/clk/bia/antex), obs (주파수별 [P, SNR, L] 열),
%         nav (메타 정보용; PPP 계산에는 방송궤도를 쓰지 않음), sp (signal_plan, dual = IF)
%         prog - (선택) 진행 상황을 받는 함수 prog(단계 이름, i, n). 계산에는 관여하지 않는다 (run_positioning 과 같음)
%   출력: sol - run_rtk 와 같은 기본 필드 + clk, ztd (천정 총지연 [m]), zwd, n_amb, n_init (모호 초기화 수)
%               stat: 'ppp' (q = 6) | 'init' | 'init_fail' | 'lack' | 'nis' | 'gate_fail'
%         res - 사후 잔차 (행 = IF 위상 또는 코드): epoch, sat, el, az, v, sigma, w, excluded, type (1 위상 2 코드), freq
%         aux - pp (제품), sm, x, P, nslip, avail
%
% 상태 (state_map 'ppp'): [r (3), c·dtr (기준 시스템), ZWD, ISB (시스템 수 − 1), B (사용 시스템 위성, IF 모호 [m])]
% 다중 GNSS (cfg.systems, 예 ["G", "E"]): 위성마다 자기 시스템의 신호·IF 계수·파장 (signal_rows),
%   ISB 는 랜덤워크 prn_isb² dt (초기 σ = std_isb0, 초기값은 초기화 LSQ 에서). 위성이 없는 시스템의 ISB 는 예측만.
% 처리 흐름 (epoch 마다):
%   1) 위성: sat_posclk_prec (질량중심, 정밀시계 + 상대론), 태양 방향 → 공칭 자세 → 위성 PCO (IF 조합) 오프셋
%   2) 관측소: 고체조석 변위 (ppp.tide), wind-up (ppp.windup; 위성별 누적, max_out_s 넘게 안 보이면 다시 시작)
%   3) 사이클 슬립: detect_slip (LLI + GF + MW, 설정은 RTK 와 공유: rtk.slip_*) → 그 위성 모호 재시작
%   4) 초기화 (첫 epoch, 공백 > ppp.max_gap, 발산 판단 뒤): IF 코드 LSQ (Gauss–Newton) 로 위치·시계
%      그 외: 시간 갱신
%        위치: static → q_pos_static·dt (기본 0),  kinematic → 매 epoch σ = std_pos_kin 로 다시 풀어 줌 (백색)
%        시계: 매 epoch σ = std_clk 로 다시 풀고 코드 잔차 중앙값으로 값을 맞춤 (수신기 시계는 매 epoch 새 미지수)
%        ZWD: 랜덤워크 prn_trop² dt,   모호: prn_amb² dt (기본 0, 슬립 없으면 상수)
%   5) 새 위성·슬립 위성 모호 초기화: B₀ = Φ_IF − P_IF − λ_IF φ_w,  σ = std_amb0
%   6) EKF 갱신 (ekf_update: 게이팅, w-검정, NIS, Joseph). 거부된 위상 행의 위성은 모호 재시작 (ppp.reset_on_reject)
% 설계 이유 (RTKLIB ppp.c 와 같은 구조): 수신기 시계를 매 epoch 새로 풀면 시계 모델(Allan) 이 필요 없고,
%   시계 점프에도 강하다. 위치·ZWD·모호만 시간 상관을 갖는다.

if nargin < 5 || isempty(prog), prog = @(varargin) []; end
pc = cfg.ppp;
C = gnss_const();
nf = sp.nf;
if nf < 2, error('run_ppp:freq', 'PPP 는 이중 주파수 IF 조합만 지원합니다 (freq_mode = "dual").'); end
prog('정밀궤도·시계 읽기', 0, NaN);
pp = ppp_products(cfg, obs.header, sp, [obs.ep_week([1 end]), obs.ep_tow([1 end])]);
sm = state_map('ppp', [], [], sp.sys);
MS = C.max_sat;
nsys = numel(sp.sys);
ecfg = cfg.ekf; ecfg.min_sats = 1;            % 위성 수 검사는 아래에서 (행 수가 아니라 위성 수)

ne = numel(obs.ep_tow);
sol.week = obs.ep_week; sol.tow = obs.ep_tow;
sol.x = nan(ne, 3); sol.vel = nan(ne, 3); sol.clk = nan(ne, 1);
sol.Pxyz = nan(ne, 3, 3); sol.Pclk = nan(ne, 1);
sol.ns = zeros(ne, 1); sol.valid = false(ne, 1); sol.stat = repmat({''}, ne, 1);
sol.dop = nan(ne, 4); sol.q = zeros(ne, 1);
sol.ssr = nan(ne, 1); sol.dof = nan(ne, 1); sol.iter = zeros(ne, 1);
sol.nis = nan(ne, 1); sol.nis_dof = nan(ne, 1); sol.nrej = zeros(ne, 1);
sol.reinit = false(ne, 1); sol.n_excl = zeros(ne, 1); sol.excl = cell(ne, 1);
sol.ztd = nan(ne, 1); sol.zwd = nan(ne, 1); sol.n_amb = zeros(ne, 1); sol.n_init = zeros(ne, 1);
sol.isb = nan(ne, nsys - 1);                 % 시스템 간 Bias [m] (sp.sys(2:end) 순서, 기준은 sp.sys(1))
sol.isb_sys = sp.sys(2:end);
sol.ns_sys = zeros(ne, nsys);                % 시스템별 사용 위성 수 (코드 행)
cap = numel(obs.sat) * 2;
res = struct('epoch', zeros(cap, 1), 'sat', zeros(cap, 1), 'el', nan(cap, 1), 'az', nan(cap, 1), ...
    'v', nan(cap, 1), 'sigma', nan(cap, 1), 'w', nan(cap, 1), 'excluded', false(cap, 1), ...
    'type', zeros(cap, 1), 'freq', zeros(cap, 1));
nr = 0;
snr = cell(ne, 1);

first = find([true; diff(obs.epoch_idx) ~= 0]);
last = [first(2:end) - 1; numel(obs.epoch_idx)];
ep_of = obs.epoch_idx(first);
cP = 3 * (1:nf) - 2; cL = 3 * (1:nf);
xk = []; Pk = []; act = false(MS, 1); t_prev = NaN; t_upd = NaN;
phw = nan(MS, 1); t_seen = -inf(MS, 1);
st = []; n_nisfail = 0;
nslip = zeros(1, 5);
r_apx = obs.header.approx_xyz(:)';
for j = 1:numel(first)
    prog('측위', j - 1, numel(first));
    i = ep_of(j);
    r = first(j):last(j);
    t = (obs.ep_week(i) - obs.ep_week(1)) * 604800 + obs.ep_tow(i);
    ep = struct('week', obs.ep_week(i), 'tow', obs.ep_tow(i), 'sat', obs.sat(r), 'Pf', obs.val(r, cP), ...
        'Lf', obs.val(r, cL), 'sp', sp, 'antc', pp.antc);
    lli = obs.lli(r, cL);
    n = numel(r);
    sat = ep.sat;
    [fq, co] = signal_rows(sp, sat);                   % 위성별 주파수·IF 계수 (n×nf)
    lam = C.c ./ fq; lam_if = sum(lam .* co, 2);
    % 1) 위성 위치·시계·PCO
    ep.sv = sat_posclk_prec(ep.week, ep.tow, sat, ep.Pf(:, 1), pp.peph);
    rsun = sun_pos_ecef(ep.week, ep.tow);
    [d, ex, ey, ep.ez] = sat_ant_off(ep.sv.rs, rsun, pp.pco(sat, :, :));
    ep.dsat = zeros(n, 3);
    for k = 1:nf, ep.dsat = ep.dsat + co(:, k) .* d(:, :, k); end
    ep.spcv = pp.spcv(sat);
    b = osb_at(pp, ep.week, ep.tow); ep.osb = b(sat, :);
    ep.amb_act = act;
    % 2) 관측소 쪽 보정 (현재 위치 추정값 또는 근사 좌표 기준)
    if isempty(xk), rr = r_apx; else, rr = xk(sm.pos)'; end
    if pc.tide && norm(rr) > 6e6
        ep.dtide = tide_solid(rr, rsun, moon_pos_ecef(ep.week, ep.tow), gmst_gpst(ep.week, ep.tow));
    else
        ep.dtide = zeros(1, 3);
    end
    ep.phw = zeros(n, 1);
    if pc.windup && norm(rr) > 6e6
        g = ep.sv.ok;
        p0 = phw(sat); p0(t - t_seen(sat) > cfg.rtk.max_out_s) = NaN;
        if any(g)
            ep.phw(g) = phase_windup(ep.sv.rs(g, :), rr, ex(g, :), ey(g, :), p0(g));
            phw(sat(g)) = ep.phw(g); t_seen(sat(g)) = t;
        end
    end
    % 3) 사이클 슬립 (RTK 와 같은 설정 rtk.slip_*)
    [sl, st, si] = detect_slip(st, t, sat, ep.Lf, ep.Pf, lli, lam, cfg.rtk);
    nslip = nslip + [sum(si.src == 1), sum(si.src == 2), sum(si.src == 3), sum(si.src == 4), sum(si.src > 0)];
    slip = any(sl, 2);
    snr{j} = obs_rows(i, sat, obs.val(r, cP + 1), obs.val(r, cL), sl, si.src, ep.sv, rr, cfg.elev_mask_deg * pi / 180, 1);
    ep = snr_drop(ep, obs, r);                         % SNR 마스크 (슬립 검출 뒤: 검출 이력은 끊기지 않음)

    % 4) 초기화 또는 시간 갱신
    if ~isempty(xk) && t - t_upd > pc.max_gap, xk = []; end
    if isempty(xk)
        [xk, Pk, okinit] = ppp_init(r_apx, sm, ep, cfg, pc);
        if ~okinit
            sol.stat{i} = 'init_fail'; xk = []; continue;
        end
        act(:) = false; ep.amb_act = act;
        sol.reinit(i) = true; n_nisfail = 0; dt = 0;
    else
        dt = t - t_prev;
        if strcmpi(pc.dynamics, 'kinematic')
            Pk(sm.pos, :) = 0; Pk(:, sm.pos) = 0; Pk(sm.pos, sm.pos) = pc.std_pos_kin^2 * eye(3);
        else
            Pk(sm.pos, sm.pos) = Pk(sm.pos, sm.pos) + pc.q_pos_static * dt * eye(3);
        end
        Pk(sm.trp, sm.trp) = Pk(sm.trp, sm.trp) + pc.prn_trop^2 * dt;
        Pk(sm.isb, sm.isb) = Pk(sm.isb, sm.isb) + pc.prn_isb^2 * dt * eye(nsys - 1);
        ja = sm.amb(act);
        Pk(sub2ind(size(Pk), ja, ja)) = Pk(sub2ind(size(Pk), ja, ja)) + pc.prn_amb^2 * dt;
    end
    t_prev = t;
    % 시계: 매 epoch 새 미지수 (코드 잔차 중앙값으로 값을 맞춘 뒤 σ = std_clk)
    vc = meas_model_ppp(xk, sm, ep, cfg, true);
    if isempty(vc), sol.stat{i} = 'lack'; continue; end
    xk(sm.clk) = xk(sm.clk) + median(vc);
    Pk(sm.clk, :) = 0; Pk(:, sm.clk) = 0; Pk(sm.clk, sm.clk) = pc.std_clk^2;

    % 5) 모호 초기화 (새 위성, 슬립, 비활성)
    okL = ep.sv.ok & all(isfinite(ep.Lf) & ep.Lf ~= 0, 2) & all(isfinite(ep.Pf) & ep.Pf ~= 0, 2) & all(isfinite(ep.osb), 2);
    need = okL & (~act(sat) | slip);
    sol.n_init(i) = sum(need);
    for q = find(need)'
        s = sat(q); jj = sm.amb(s);
        B0 = (ep.Lf(q, :) .* lam(q, :)) * co(q, :)' - (ep.Pf(q, :) - ep.osb(q, :)) * co(q, :)' - lam_if(q) * ep.phw(q);
        xk(jj) = B0; Pk(jj, :) = 0; Pk(:, jj) = 0; Pk(jj, jj) = pc.std_amb0^2;
        act(s) = true;
    end
    act(sat(~okL)) = act(sat(~okL)) & ~slip(~okL);
    ep.amb_act = act;

    % 6) 갱신
    fun = @(xx) meas_model_ppp(xx, sm, ep, cfg, false);
    [~, ~, ~, m0] = fun(xk);
    if m0.epoch.ns < pc.min_sats
        sol = store(sol, i, xk, Pk, sm, m0.epoch, 'lack'); continue;
    end
    [xu, Pu, ui] = ekf_update(xk, Pk, fun, ecfg, cfg.fde);
    sol.n_excl(i) = numel(ui.excl); sol.excl{i} = ui.excl;
    if ui.updated
        xk = xu; Pk = Pu; t_upd = t; stat = 'ppp'; n_nisfail = 0;
    elseif ui.nis_fail
        stat = 'nis'; n_nisfail = n_nisfail + 1;
    else
        stat = 'lack';
    end
    sol = store(sol, i, xk, Pk, sm, m0.epoch, stat);
    llh = ecef2llh(xk(sm.pos)');
    sol.zwd(i) = xk(sm.trp); sol.ztd(i) = trop_saastamoinen(llh, pi / 2, 0) + xk(sm.trp);
    sol.nis(i) = ui.nis; sol.nis_dof(i) = ui.dof; sol.nrej(i) = numel(ui.rej_sat); sol.n_amb(i) = sum(act);
    sol.isb(i, :) = xk(sm.isb)';
    ssu = sat_sys(m0.epoch.sats);
    for q = 1:nsys, sol.ns_sys(i, q) = sum(ssu == sp.sys(q)); end
    if pc.reset_on_reject
        bad = [ui.rej_sat(:); ui.excl(:)];
        bad = bad(bad < 1000);                               % 위상 행 (id = sat)
        for q = 1:numel(bad)
            jj = sm.amb(bad(q));
            xk(jj) = 0; Pk(jj, :) = 0; Pk(:, jj) = 0; act(bad(q)) = false;
        end
    end
    if ui.gate_fail || n_nisfail >= cfg.ekf.nis_max_fail
        sol.valid(i) = false; sol.q(i) = 0;
        if ui.gate_fail, sol.stat{i} = 'gate_fail'; else, sol.stat{i} = 'nis'; end
        xk = []; n_nisfail = 0;
    end
    if ui.updated
        [res, nr] = add_res(res, nr, i, ui.model, ui.v_post, ui.sig, ui.w, false);
        [res, nr] = add_res(res, nr, i, ui.excl_model, ui.excl_v, ui.excl_sig, ui.excl_w(:), true);
    end
end
fn = fieldnames(res);
for k = 1:numel(fn), res.(fn{k}) = res.(fn{k})(1:nr); end
res.obs_tab = obs_pack(snr);              % 이동국의 SNR 과 슬립 (obs_rows)
aux.pp = pp; aux.sm = sm; aux.x = xk; aux.P = Pk; aux.nslip = nslip; aux.sp = sp;
aux.cfg = cfg; aux.obs = obs; aux.nav = nav;
end

% ========================================================================
function [x, P, ok] = ppp_init(r0, sm, ep, cfg, pc)
% IF 코드 LSQ (Gauss–Newton): 미지수 [위치, 시계, (위성이 있는 시스템의) ISB]. ZWD 는 0 (사전값), 모호 없음.
%   이 epoch 에 위성이 없는 시스템의 ISB 는 0 ± std_isb0 로 두고 그 시스템 위성이 나오면 필터가 맞춘다.
x = zeros(sm.n, 1); P = zeros(sm.n); ok = false;
[~, co, ~, ~, known] = signal_rows(ep.sp, ep.sat);
if norm(r0) < 6e6
    k = known & ep.sv.ok & all(isfinite(ep.Pf), 2) & all(isfinite(ep.osb), 2);
    C = gnss_const();
    [xb, bi] = bancroft(ep.sv.rs(k, :), sum((ep.Pf(k, :) - ep.osb(k, :)) .* co(k, :), 2) + C.c * ep.sv.dts(k));
    if ~bi.ok, return; end
    r0 = xb(1:3)';
end
x(sm.pos) = r0;
iu = [sm.pos, sm.clk];
for it = 1:pc.init_iter
    [v, H, R, info] = meas_model_ppp(x, sm, ep, cfg, true);
    if it == 1                                         % 위성이 있는 시스템의 ISB 만 미지수로
        ss = sat_sys(info.sat);
        iu = [sm.pos, sm.clk];
        for q = 2:numel(sm.sys)
            if any(ss == sm.sys(q)), iu = [iu, sm.isb(q - 1)]; end %#ok<AGROW>
        end
    end
    if numel(v) < numel(iu) + 1, return; end
    J = H(:, iu); W = diag(1 ./ diag(R));
    N = J' * W * J;
    dx = N \ (J' * W * v);
    x(iu) = x(iu) + dx;
    if norm(dx) < 1e-3, ok = true; break; end
end
if ~ok, return; end
Q = inv(N);
P(iu, iu) = Q;
P(sm.trp, sm.trp) = pc.std_trop^2;
for j = sm.isb(~ismember(sm.isb, iu)), P(j, j) = pc.std_isb0^2; end
end

function sol = store(sol, i, x, P, sm, ee, stat)
sol.x(i, :) = x(sm.pos)';
sol.clk(i) = x(sm.clk);
sol.Pxyz(i, :, :) = P(sm.pos, sm.pos);
sol.Pclk(i) = P(sm.clk, sm.clk);
sol.ns(i) = ee.ns;
if ee.ns >= 1, sol.dop(i, :) = compute_dop(ee.az, ee.el); end
sol.stat{i} = stat;
sol.valid(i) = strcmp(stat, 'ppp');
sol.q(i) = 6 * sol.valid(i);                 % RTKLIB 품질: 6 = PPP
end

function [res, nr] = add_res(res, nr, i, mi, v, sig, w, excluded)
m = numel(v);
if m == 0, return; end
k = nr + (1:m);
res.epoch(k) = i; res.sat(k) = mi.sat; res.el(k) = mi.el; res.az(k) = mi.az;
res.v(k) = v; res.sigma(k) = sig;
if numel(w) ~= m, res.w(k) = NaN; else, res.w(k) = w; end
res.excluded(k) = excluded; res.type(k) = mi.type; res.freq(k) = mi.freq;
nr = nr + m;
end
