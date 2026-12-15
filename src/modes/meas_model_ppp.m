function [v, H, R, info] = meas_model_ppp(x, sm, ep, cfg, code_only)
% MEAS_MODEL_PPP  PPP 측정 모델: 비차분(undifferenced) 무전리층(IF) 위상·코드, 정밀궤도·시계.
%
%   [v, H, R, info] = meas_model_ppp(x, sm, ep, cfg, code_only)
%   입력: x  - 상태 (sm.pos 표지 위치, sm.clk c·dtr [m], sm.trp 천정 습윤지연 ZWD [m], sm.amb(sat) IF 모호 [m])
%         sm - state_map('ppp')
%         ep - 한 epoch (run_ppp 가 만듦):
%              week, tow, sat (n×1), Pf, Lf (n×nf, [m], [cycle]), sp (signal_plan),
%              sv (sat_posclk_prec: 질량중심 rs, dts = 정밀시계 + 상대론),
%              dsat (n×3 위성 PCO 의 IF 조합 ECEF 오프셋), ez (n×3 위성 e_z 축), spcv (n×1 셀, 위성 PCV),
%              osb (n×nf 코드 편향 [m]), phw (n×1 wind-up [cycle]), dtide (1×3 고체조석 변위),
%              antc (수신기 안테나, ant_model), amb_act (32×1 논리, 모호 상태 활성)
%         cfg - weight (a, b, eratio, efact_gps), elev_mask_deg
%         code_only - true 이면 코드 행만 (초기화 LSQ 용, 모호 불필요)
%   출력: v, H, R - 잔차, 자코비안, 대각 공분산 (행: 위상 n 개, 코드 n 개)
%         info - id (sat + 1000·코드), sat, type (1 위상, 2 코드), freq (0 = IF), az, el;  epoch: ns, az, el
%
% 관측 방정식 (IF 조합, coef = sp.coef: P_IF = Σ coef_k P_k, 1차 전리층 소거):
%   P_IF = ρ + c·dtr − c·dts + T + d_r + d_s + ε_P                       (OSB 보정 후, P_k ← P_k − OSB_k)
%   Φ_IF = ρ + c·dtr − c·dts + T + d_r + d_s + λ_IF·φ_w + B + ε_Φ         (Φ_k = λ_k L_k [m])
%     ρ     = |r_s + Δr_s,PCO − (r + Δr_tide)| + Sagnac        (위성 질량중심 → 위상중심, 관측소 조석 변위)
%     T     = ZHD · m_h(el) + ZWD · m_w(el)                    (Saastamoinen 건조 천정, NMF 매핑; ZWD 는 상태)
%     d_r   = Σ coef_k (−e·off_k + PCV_k(z))                   (수신기 PCO·안테나 높이·PCV, ant_model)
%     d_s   = Σ coef_k PCV_s,k(천저각)                          (위성 PCV; 위성 PCO 는 Δr_s,PCO 로 위치에 넣음)
%     λ_IF  = Σ coef_k λ_k = c/(f1 + f2) ≈ 10.7 cm             (wind-up φ_w [cycle])
%     B     = IF 모호 [m] = Σ coef_k λ_k (N_k + 위상 편향)       (정수가 아니므로 float 로 추정)
%   자코비안: 위치 −e,  시계 1,  ZWD m_w,  모호 1 (위상 행만)
% 분산 (RTKLIB ppp varerr 와 같은 형태):
%   σ²_Φ = amp² · efact² · (a² + b²/sin²el),   σ²_P = eratio² · σ²_Φ,   amp = √Σcoef_k² (IF 잡음 증폭, L1/L2 2.98)
%   정밀 궤도·시계 오차(2~3 cm)는 위성·시간 상관이라 백색 잡음으로 더하지 않는다 (RTKLIB 과 같음).
% 위성 선택: 위성 위치·시계가 있고 (sv.ok), 모든 주파수 코드(·위상)와 OSB 가 있고, 고도각 ≥ 마스크,
%   위상 행은 모호 상태가 활성인 위성만.

if nargin < 5, code_only = false; end
x = x(:);
C = gnss_const();
sp = ep.sp; nf = sp.nf; co = sp.coef(:)';
lam = C.c ./ sp.freq(:)';
lam_if = lam * co';
rr = x(sm.pos)';
rt = rr + ep.dtide;
n = numel(ep.sat);
ok = ep.sv.ok & all(isfinite(ep.Pf(:, 1:nf)) & ep.Pf(:, 1:nf) ~= 0, 2) & all(isfinite(ep.osb), 2) & all(isfinite(ep.dsat), 2);
okL = ok & all(isfinite(ep.Lf(:, 1:nf)) & ep.Lf(:, 1:nf) ~= 0, 2) & ep.amb_act(ep.sat(:));
rs = ep.sv.rs + ep.dsat;
info = struct('id', zeros(0, 1), 'sat', zeros(0, 1), 'type', zeros(0, 1), 'freq', zeros(0, 1), ...
    'az', zeros(0, 1), 'el', zeros(0, 1));
info.epoch = struct('ns', 0, 'az', [], 'el', [], 'sats', []);
v = zeros(0, 1); H = zeros(0, sm.n); R = zeros(0);
if ~any(ok), return; end
[rho, e] = geodist(rs, rt);
[az, el] = sat_azel(rs, rt);
use = ok & el >= cfg.elev_mask_deg * pi / 180;
if ~any(use), return; end
llh = ecef2llh(rt);
zhd = trop_saastamoinen(llh, pi / 2, 0);
[mh, mw] = trop_nmf(ep.week, ep.tow, llh, el);
T = zhd * mh + mw * x(sm.trp);
% 수신기 안테나
if isempty(ep.antc), dr = zeros(n, 1); else, dr = ant_model(ep.antc, az, el) * co'; end
% 위성 PCV (천저각)
ds = zeros(n, 1);
for i = find(use)'
    q = ep.spcv{i};
    if isempty(q), continue; end
    nad = acosd(max(-1, min(1, -e(i, :) * ep.ez(i, :)')));
    nad = min(max(nad, q.nad(1)), q.nad(end));
    ds(i) = interp1(q.nad(:), q.pcv', nad, 'linear') * co';
end
mdl = rho - C.c * ep.sv.dts + T + dr + ds + x(sm.clk);
Pif = (ep.Pf(:, 1:nf) - ep.osb) * co';
w = cfg.weight;
s2 = sp.amp^2 * w.efact_gps^2 * (w.a^2 + w.b^2 ./ sin(el).^2);
iP = find(use);
if code_only, iL = zeros(0, 1); else, iL = find(use & okL); end
nL = numel(iL); nP = numel(iP);
v = zeros(nL + nP, 1); H = zeros(nL + nP, sm.n); sg = zeros(nL + nP, 1);
if nL > 0
    Lif = (ep.Lf(iL, 1:nf) .* lam) * co';
    ja = sm.amb(ep.sat(iL));
    v(1:nL) = Lif - mdl(iL) - lam_if * ep.phw(iL) - x(ja);
    H(sub2ind(size(H), (1:nL)', ja(:))) = 1;
    sg(1:nL) = s2(iL);
end
k = nL + (1:nP);
v(k) = Pif(iP) - mdl(iP);
sg(k) = w.eratio^2 * s2(iP);
ii = [iL; iP];
H(:, sm.pos) = -e(ii, :);
H(:, sm.clk) = 1;
H(:, sm.trp) = mw(ii);
R = diag(sg);
typ = [ones(nL, 1); 2 * ones(nP, 1)];
info.id = ep.sat(ii) + 1000 * (typ == 2);
info.sat = ep.sat(ii); info.type = typ; info.freq = zeros(nL + nP, 1);
info.az = az(ii); info.el = el(ii);
info.epoch = struct('ns', nP, 'az', az(iP), 'el', el(iP), 'sats', ep.sat(iP));
end
