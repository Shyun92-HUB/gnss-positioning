function [v, H, R, info] = meas_model_rtk(x, sm, ep, sv, nav, cfg)
% MEAS_MODEL_RTK  RTK 측정 모델: 반송파 위상·의사거리 이중차분(DD), 단일차분 모호정수 상태.
%
%   [v, H, R, info] = meas_model_rtk(x, sm, ep, sv, nav, cfg)
%   입력: x   - 상태 (sm.pos 이동국 위치, sm.amb(sat, f) 단일차분 모호정수 [cycle])
%         sm  - state_map('rtk', ...)
%         ep  - 이동국 한 epoch: week, tow, sat, Pf, Lf (n×nf), sp (signal_plan)
%               ep.base: 기준국 sat, Pf, Lf, xyz, sv
%               ep.amb_act (32×nf 논리): 모호정수 상태가 활성(초기화됨)인 위성·주파수 (rtk_amb)
%               ep.ref (선택): 기준 위성. 없으면 이동국 고도각이 가장 높은 위성
%         sv  - 이동국 sat_posclk,  nav,  cfg (rtk, weight, elev_mask_deg, sagnac)
%   출력: v, H, R - 이중차분 잔차·자코비안·공분산 (행 순서: 주파수마다 [위상 DD..., 코드 DD...])
%         info - 행별: id (sat + 100·f + 1000·(코드)), sat, ref, freq, type (1 위상, 2 코드), az, el, el_base
%                info.epoch: ref, sats (사용 위성, 기준 포함), az, el (그 위성들), ns, baseline_m
%
% 관측 방정식 (s 위성, r 이동국, b 기준국, f 주파수, Φ = λφ [m]):
%   Φ_r^s = ρ_r^s + c(dtr_r − dts^s) + T_r^s − I_r^s + λ(N_r^s + φ_r,0 − φ_0^s) + ε
%   P_r^s = ρ_r^s + c(dtr_r − dts^s) + T_r^s + I_r^s + ε
%   단일차분 SD^s = (·)_r^s − (·)_b^s : 위성 시계·궤도·위성 위상편향 소거
%   이중차분 DD^{s,q} = SD^s − SD^q (q: 기준 위성) : 수신기 시계·수신기 위상편향 소거
%     DDΦ = DDρ + DDT − DDI + λ (N̄^s − N̄^q),   N̄^s = N_r^s − N_b^s + (수신기 위상편향 차, 모든 s 공통)
%     → 상태는 단일차분 모호정수 N̄^s (RTKLIB 방식). DD 에서는 공통 성분이 빠지므로 N̄^s − N̄^q 만 관측된다.
%       DD 모호정수 N̄^s − N̄^q 는 정수 (공통 편향이 소거됨) → LAMBDA 로 고정 (run_rtk, 5단계).
%   잔차: v = DDΦ_obs − DD(ρ − c·dts + T) − λ(N̄^s − N̄^q)
%   H 한 행: 위치 −(e_r^s − e_r^q)ᵀ,  N̄^s 열 +λ,  N̄^q 열 −λ   (코드 행은 모호정수 열 없음)
%   전리층: rtk.iono = 'none' → 단기선 가정으로 이중차분에서 무시
%           rtk.iono = 'est'  → 단일차분 경사 전리층 상태 I^s [m, L1] (sm.ion, rtk_ion), γ_f = (f₁/f_f)²
%             위상: v += γ_f (I^s − I^q),  H(I^s) = −γ_f, H(I^q) = +γ_f
%             코드: v −= γ_f (I^s − I^q),  H(I^s) = +γ_f, H(I^q) = −γ_f
%   안테나: rtk.ant_corr = 'pco' | 'pco_pcv' → 이동국·기준국 주파수별 d_f = −e·off_f + PCV_f (ant_model)
%           를 위상·코드 모델에 더한다 (위치·기준국 좌표 = 표지 기준, off = PCO + RINEX 안테나 높이)
%   대류권: rtk.trop (사전 모델, 기본 건조 × NMF 건조 매핑)
%           rtk.trop_est = 'est' | 'auto' → 천정 습윤지연 상태 Z_r, Z_b (sm.trp, rtk_trop), m_w = NMF 습윤 매핑
%             v −= (m_w,r^s − m_w,r^q) Z_r − (m_w,b^s − m_w,b^q) Z_b,  H(Z_r) = Δm_w,r,  H(Z_b) = −Δm_w,b
%
% 분산 (RTKLIB rtkpos varerr / ddres 와 같음):
%   단일차분 σ²_SD,s = 2 (a² + b²/sin²el_s)   (위상),  코드는 × eratio²,  el = 이동국 고도각
%   이중차분 공분산: 같은 주파수·관측 종류 묶음에서  R = diag(σ²_SD,s) + σ²_SD,q · 1 1ᵀ  (= D R_SD Dᵀ)
%   기준 위성 잡음이 모든 DD 에 공통으로 들어가 상관이 생긴다. 주파수·위상/코드 사이는 독립.
%
% 위성 선택: 양쪽에 모든 사용 주파수의 코드·위상이 있고, 위성 위치가 있고, 양쪽 고도각 ≥ 마스크,
%   모호정수 상태가 활성인 위성. 위성이 2 개 미만이면 빈 출력.

x = x(:);
rr = x(sm.pos)';
b = ep.base;
rb = b.xyz(:)';
sp = ep.sp;
nf = sp.nf;
C = gnss_const();
lam = C.c ./ sp.freq(:)';
rc = cfg.rtk;
mask = cfg.elev_mask_deg * pi / 180;

[~, ir, ib] = intersect(ep.sat(:), b.sat(:), 'stable');
sat = ep.sat(ir);
ok = sv.ok(ir) & b.sv.ok(ib) & present(ep.Pf(ir, 1:nf)) & present(b.Pf(ib, 1:nf)) & ...
     present(ep.Lf(ir, 1:nf)) & present(b.Lf(ib, 1:nf));
if isfield(ep, 'amb_act')
    ok = ok & all(ep.amb_act(sat, 1:nf), 2);
end
est_ion = isfield(sm, 'ion') && ~isempty(sm.ion) && ~(isfield(ep, 'ion_on') && ~ep.ion_on);
if est_ion && isfield(ep, 'ion_act')
    ok = ok & ep.ion_act(sat);
end
[cr, er, az, el] = rcv_model(sv, ir, rr, true, ep, nav, cfg, rc.trop, false, 0);
[cb, ~, azb, elb] = rcv_model(b.sv, ib, rb, true, ep, nav, cfg, rc.trop, false, 0);
% 수신기 안테나 보정 (rtk.ant_corr, rtk_ant_setup → ep.antc): 주파수별 d = −e·off_f + PCV_f(z) (ant_model)
use_ant = isfield(ep, 'antc') && ~isempty(ep.antc);
if use_ant
    dar = ant_model(ep.antc.r, az, el);                     % n×nf, 이동국
    dab = ant_model(ep.antc.b, azb, elb);                   % n×nf, 기준국
end
use = find(ok & el >= mask & elb >= mask);

info = struct('id', zeros(0, 1), 'sat', zeros(0, 1), 'ref', zeros(0, 1), 'freq', zeros(0, 1), ...
    'type', zeros(0, 1), 'az', zeros(0, 1), 'el', zeros(0, 1), 'el_base', zeros(0, 1));
info.epoch = struct('ref', NaN, 'sats', [], 'az', [], 'el', [], 'ns', numel(use), ...
    'baseline_m', norm(rr - rb));
if numel(use) < 2
    v = zeros(0, 1); H = zeros(0, sm.n); R = zeros(0); return;
end
% 기준 위성: 지정(ep.ref)이 쓸 수 있으면 그대로, 아니면 이동국 고도각 최대
iq = [];
if isfield(ep, 'ref') && ~isempty(ep.ref)
    iq = use(sat(use) == ep.ref);
end
if isempty(iq)
    [~, k] = max(el(use)); iq = use(k);
end
io = use(use ~= iq);
no = numel(io);
w = cfg.weight;
s2 = 2 * w.efact_gps^2 * (w.a^2 + w.b^2 ./ sin(el).^2);      % 위상 단일차분 분산 [m²] (위성별)
dE = -(er(io, :) - er(iq, :));                              % 위치 자코비안 (no×3)
mod_sd = cr - cb;                                          % 단일차분 모델값 ρ − c·dts + T  [m]
dd_mod = mod_sd(io) - mod_sd(iq);
% 천정 습윤지연 잔차 (rtk.trop_est): DDT = (m_w,r^s − m_w,r^q) Z_r − (m_w,b^s − m_w,b^q) Z_b  (위상·코드 공통)
est_trp = isfield(sm, 'trp') && ~isempty(sm.trp) && ~(isfield(ep, 'trop_on') && ~ep.trop_on);
if est_trp
    [~, mwr] = trop_nmf(ep.week, ep.tow, ecef2llh(rr), el);
    [~, mwb] = trop_nmf(ep.week, ep.tow, ecef2llh(rb), elb);
    dmr = mwr(io) - mwr(iq); dmb = mwb(io) - mwb(iq);
    dd_mod = dd_mod + dmr * x(sm.trp(1)) - dmb * x(sm.trp(2));
end

nr = 2 * no * nf;
v = zeros(nr, 1); H = zeros(nr, sm.n); R = zeros(nr);
row = 0;
for f = 1:nf
    sdL = lam(f) * (ep.Lf(ir, f) - b.Lf(ib, f));            % 위상 단일차분 [m]
    sdP = ep.Pf(ir, f) - b.Pf(ib, f);                       % 코드 단일차분 [m]
    ja = sm.amb(sat(io), f); jq = sm.amb(sat(iq), f);
    if use_ant
        sda = dar(:, f) - dab(:, f);                       % 안테나 보정 단일차분 [m]
        dd_ant = sda(io) - sda(iq);
    else
        dd_ant = 0;
    end
    if est_ion
        gam = (sp.freq(1) / sp.freq(f))^2;
        ji = sm.ion(sat(io)); jiq = sm.ion(sat(iq));
        dI = gam * (x(ji) - x(jiq));                       % γ_f · DD 전리층 [m]
    end
    for typ = 1:2
        k = row + (1:no);
        if typ == 1
            v(k) = (sdL(io) - sdL(iq)) - dd_mod - dd_ant - lam(f) * (x(ja) - x(jq));
            H(sub2ind(size(H), k(:), ja(:))) = lam(f);
            H(k, jq) = -lam(f);
            sg = s2;
            sgn = -1;                                      % 위상: 전리층 진행 (−I)
        else
            v(k) = (sdP(io) - sdP(iq)) - dd_mod - dd_ant;
            sg = w.eratio^2 * s2;
            sgn = 1;                                       % 코드: 전리층 지연 (+I)
        end
        if est_ion
            v(k) = v(k) - sgn * dI;
            H(sub2ind(size(H), k(:), ji(:))) = sgn * gam;
            H(k, jiq) = -sgn * gam;
        end
        H(k, sm.pos) = dE;
        if est_trp, H(k, sm.trp) = [dmr, -dmb]; end
        R(k, k) = diag(sg(io)) + sg(iq);
        info.id(k, 1) = sat(io) + 100 * f + 1000 * (typ == 2);
        info.sat(k, 1) = sat(io);
        info.ref(k, 1) = sat(iq);
        info.freq(k, 1) = f;
        info.type(k, 1) = typ;
        info.az(k, 1) = az(io);
        info.el(k, 1) = el(io);
        info.el_base(k, 1) = elb(io);
        row = row + no;
    end
end
info.epoch.ref = sat(iq);
info.epoch.sats = sat([iq; io]);
info.epoch.az = az([iq; io]);
info.epoch.el = el([iq; io]);
end

function tf = present(A)
tf = all(isfinite(A) & A ~= 0, 2);
end
