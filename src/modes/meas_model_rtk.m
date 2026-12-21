function [v, H, R, info] = meas_model_rtk(x, sm, ep, sv, nav, cfg)
% MEAS_MODEL_RTK  RTK 측정 모델: 반송파 위상·의사거리 이중차분(DD), 단일차분 모호정수 상태.
%
%   [v, H, R, info] = meas_model_rtk(x, sm, ep, sv, nav, cfg)
%   입력: x   - 상태 (sm.pos 이동국 위치, sm.amb(sat, f) 단일차분 모호정수 [cycle])
%         sm  - state_map('rtk', ...)
%         ep  - 이동국 한 epoch: week, tow, sat, Pf, Lf (n×nf), sp (signal_plan)
%               ep.base: 기준국 sat, Pf, Lf, xyz, sv
%               ep.amb_act (max_sat×nf 논리): 모호정수 상태가 활성(초기화됨)인 위성·주파수 (rtk_amb)
%               ep.ref (선택): 시스템별 기준 위성 (벡터). 없거나 못 쓰는 시스템은 이동국 고도각 최대 위성
%               ep.ref_avoid (선택): 기준 위성으로 고르지 않을 위성 (그 시스템에 다른 위성이 없을 때만 허용)
%               ep.sat_excl (선택): 이번 epoch 측정에서 뺄 위성
%               (둘 다 rtk.bds_geo_igso_ar 용, run_rtk 가 전리층 상태 추정 epoch 에만 채운다)
%         sv  - 이동국 sat_posclk,  nav,  cfg (rtk, weight, elev_mask_deg, sagnac)
%   출력: v, H, R - 이중차분 잔차·자코비안·공분산
%                   (행 순서: 주파수마다 [위상 DD (시스템 순)..., 코드 DD (시스템 순)...])
%         info - 행별: id (sat + 1000·f + 10000·(코드)), sat, ref, freq, type (1 위상, 2 코드), az, el, el_base
%                info.epoch: ref (시스템별 기준 위성, sp.sys 순, 2 개 미만 시스템은 뺌),
%                            sats (사용 위성, 기준 포함), az, el (그 위성들), ns, baseline_m
%
% 다중 GNSS (sp.sys = 'GE' 등): 이중차분을 시스템 안에서만 만든다 (시스템마다 기준 위성 q_g).
%   DD^{s,q_g} 에서 수신기 시계는 물론 시스템 간 편향(ISB, 수신기 내부의 시스템별 코드·위상 지연 차)도
%   소거된다 → 시계·ISB 상태가 필요 없다 (RTKLIB rtkpos ddres 와 같음).
%   시스템을 섞은 DD (G–E) 는 Galileo 와 GPS 의 수신기 위상 편향 차가 남아 모호정수가 정수가 아니다.
%   파장·전리층 배율 γ_f 는 위성별 (signal_rows): Galileo E5b λ = 24.8 cm, GPS L2 24.4 cm.
%   위성이 1 개뿐인 시스템은 DD 를 만들 수 없어 그 epoch 에서 쓰지 않는다.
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
%   안테나: rtk.ant_corr = 'pco' | 'pco_pcv' → 이동국·기준국 시스템·주파수별 d_f = −e·off_{s,f} + PCV_{s,f} (ant_model)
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
% 수신기 안테나 보정 (rtk.ant_corr, rtk_ant_setup → ep.antc): 시스템 s·주파수 f 별 d = −e·off_{s,f} + PCV_{s,f}(z)
%   (ant_model). 위성마다 자기 시스템의 ANTEX 항목 (G01, E07, C06 …) 을 쓴다.
use_ant = isfield(ep, 'antc') && ~isempty(ep.antc);
if use_ant
    sys_a = sat_sys(sat);
    dar = ant_model(ep.antc.r, az, el, sys_a);              % n×nf, 이동국
    dab = ant_model(ep.antc.b, azb, elb, sys_a);            % n×nf, 기준국
end
use = find(ok & el >= mask & elb >= mask);
if isfield(ep, 'sat_excl') && ~isempty(ep.sat_excl)
    use = use(~ismember(sat(use), ep.sat_excl));
end
% 시스템별 기준 위성: 지정(ep.ref)이 쓸 수 있으면 그대로, 아니면 그 시스템에서 이동국 고도각 최대.
%   위성이 2 개 미만인 시스템은 DD 가 없으므로 사용 위성에서 뺀다.
ssys = sat_sys(sat);
iq = zeros(0, 1);                 % 시스템별 기준 위성 (ir 기준 행 번호)
io = zeros(0, 1);                 % DD 를 만드는 위성
gq = zeros(0, 1);                 % io 각각의 기준 위성 (ir 기준 행 번호)
for g = sp.sys
    ug = use(ssys(use) == g);
    if numel(ug) < 2, continue; end
    q = [];
    if isfield(ep, 'ref') && ~isempty(ep.ref)
        q = ug(ismember(sat(ug), ep.ref(:)));
    end
    % 기준 위성 회피 (ep.ref_avoid): 기준 위성의 오차는 그 시스템의 모든 DD 에 공통으로 들어가고,
    %   기준 위성 모호정수는 모든 DD 모호정수에 들어가므로 고정에서 뺄 위성이 기준이면 안 된다.
    avoid = false(size(ug));
    if isfield(ep, 'ref_avoid') && ~isempty(ep.ref_avoid)
        avoid = ismember(sat(ug), ep.ref_avoid);
        if all(avoid), avoid(:) = false; end              % 그 시스템에 다른 위성이 없으면 허용
    end
    if ~isempty(q) && any(avoid & ug == q(1)), q = []; end
    if isempty(q)
        elc = el(ug); elc(avoid) = -inf;
        [~, k] = max(elc); q = ug(k);
    end
    q = q(1);
    iq(end + 1, 1) = q; %#ok<AGROW>
    og = ug(ug ~= q);
    io = [io; og]; %#ok<AGROW>
    gq = [gq; repmat(q, numel(og), 1)]; %#ok<AGROW>
end

info = struct('id', zeros(0, 1), 'sat', zeros(0, 1), 'ref', zeros(0, 1), 'freq', zeros(0, 1), ...
    'type', zeros(0, 1), 'az', zeros(0, 1), 'el', zeros(0, 1), 'el_base', zeros(0, 1));
info.epoch = struct('ref', sat(iq), 'sats', [], 'az', [], 'el', [], 'ns', numel(iq) + numel(io), ...
    'baseline_m', norm(rr - rb));
no = numel(io);
if no < 1
    if isempty(iq), info.epoch.ref = NaN; end
    v = zeros(0, 1); H = zeros(0, sm.n); R = zeros(0); return;
end
fq = signal_rows(sp, sat);                                 % 위성별 주파수 [Hz] (n×nf)
lam = C.c ./ fq;                                           % 위성별 파장 [m]
w = cfg.weight;
s2 = 2 * w.efact_gps^2 * (w.a^2 + w.b^2 ./ sin(el).^2);      % 위상 단일차분 분산 [m²] (위성별)
dE = -(er(io, :) - er(gq, :));                              % 위치 자코비안 (no×3)
mod_sd = cr - cb;                                          % 단일차분 모델값 ρ − c·dts + T  [m]
dd_mod = mod_sd(io) - mod_sd(gq);
% 천정 습윤지연 잔차 (rtk.trop_est): DDT = (m_w,r^s − m_w,r^q) Z_r − (m_w,b^s − m_w,b^q) Z_b  (위상·코드 공통)
est_trp = isfield(sm, 'trp') && ~isempty(sm.trp) && ~(isfield(ep, 'trop_on') && ~ep.trop_on);
if est_trp
    [~, mwr] = trop_nmf(ep.week, ep.tow, ecef2llh(rr), el);
    [~, mwb] = trop_nmf(ep.week, ep.tow, ecef2llh(rb), elb);
    dmr = mwr(io) - mwr(gq); dmb = mwb(io) - mwb(gq);
    dd_mod = dd_mod + dmr * x(sm.trp(1)) - dmb * x(sm.trp(2));
end
% 기준 위성 잡음 공통항: 같은 시스템(같은 기준 위성)의 DD 끼리만 상관 (R = diag(σ²_s) + σ²_q 1 1ᵀ, 블록별)
same = gq == gq';

nr = 2 * no * nf;
v = zeros(nr, 1); H = zeros(nr, sm.n); R = zeros(nr);
row = 0;
for f = 1:nf
    sdL = lam(:, f) .* (ep.Lf(ir, f) - b.Lf(ib, f));        % 위상 단일차분 [m] (위성별 파장)
    sdP = ep.Pf(ir, f) - b.Pf(ib, f);                       % 코드 단일차분 [m]
    ja = sm.amb(sat(io), f); jq = sm.amb(sat(gq), f);
    if use_ant
        sda = dar(:, f) - dab(:, f);                       % 안테나 보정 단일차분 [m]
        dd_ant = sda(io) - sda(gq);
    else
        dd_ant = 0;
    end
    if est_ion
        gam = (fq(io, 1) ./ fq(io, f)).^2;                 % 같은 시스템이라 기준 위성도 같은 γ_f
        ji = sm.ion(sat(io)); jiq = sm.ion(sat(gq));
        dI = gam .* (x(ji) - x(jiq));                      % γ_f · DD 전리층 [m]
    end
    for typ = 1:2
        k = row + (1:no);
        if typ == 1
            v(k) = (sdL(io) - sdL(gq)) - dd_mod - dd_ant - lam(io, f) .* (x(ja) - x(jq));
            H(sub2ind(size(H), k(:), ja(:))) = lam(io, f);
            H(sub2ind(size(H), k(:), jq(:))) = -lam(io, f);
            sg = s2;
            sgn = -1;                                      % 위상: 전리층 진행 (−I)
        else
            v(k) = (sdP(io) - sdP(gq)) - dd_mod - dd_ant;
            sg = w.eratio^2 * s2;
            sgn = 1;                                       % 코드: 전리층 지연 (+I)
        end
        if est_ion
            v(k) = v(k) - sgn * dI;
            H(sub2ind(size(H), k(:), ji(:))) = sgn * gam;
            H(sub2ind(size(H), k(:), jiq(:))) = -sgn * gam;
        end
        H(k, sm.pos) = dE;
        if est_trp, H(k, sm.trp) = [dmr, -dmb]; end
        R(k, k) = diag(sg(io)) + same .* sg(gq);
        info.id(k, 1) = sat(io) + 1000 * f + 10000 * (typ == 2);
        info.sat(k, 1) = sat(io);
        info.ref(k, 1) = sat(gq);
        info.freq(k, 1) = f;
        info.type(k, 1) = typ;
        info.az(k, 1) = az(io);
        info.el(k, 1) = el(io);
        info.el_base(k, 1) = elb(io);
        row = row + no;
    end
end
info.epoch.sats = sat([iq; io]);
info.epoch.az = az([iq; io]);
info.epoch.el = el([iq; io]);
end

function tf = present(A)
tf = all(isfinite(A) & A ~= 0, 2);
end
