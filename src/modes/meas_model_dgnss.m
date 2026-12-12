function [v, H, R, info] = meas_model_dgnss(x, sm, ep, sv, nav, cfg)
% MEAS_MODEL_DGNSS  코드 기반 차분 측위(DGNSS) 측정 모델: 기준국-이동국 의사거리 단일차분.
%
%   [v, H, R, info] = meas_model_dgnss(x, sm, ep, sv, nav, cfg)
%   입력: x   - 상태 (sm.pos: 이동국 위치, sm.clk: 수신기 간 상대 시계 c·(dtr_r − dtr_b))
%         sm  - state_map (SPP 와 같은 배치를 그대로 사용)
%         ep  - 이동국 한 epoch: week, tow, sat, P, L(L1 위상, require_phase 일 때)
%               ep.base: 같은 시각의 기준국 관측 — sat, P, L, xyz(1×3 기준국 좌표), sv(기준국 sat_posclk)
%         sv  - 이동국 sat_posclk 결과,  nav - 항법 (Klobuchar 계수),  cfg - 설정 (cfg.dgnss)
%   출력: v, H, R - 단일차분 잔차·자코비안·공분산 (사용 위성만, R 대각)
%         info    - idx (ep 안의 행), sat, az, el (이동국), el_base, var, rho
%
% 측정 방정식 (s: 위성, r: 이동국, b: 기준국):
%   P_r^s = ρ_r^s + c·dtr_r − c·dts^s + I_r^s + T_r^s + O^s + ε_r^s     (O: 궤도·위성시계 오차)
%   P_b^s = ρ_b^s + c·dtr_b − c·dts^s + I_b^s + T_b^s + O^s + ε_b^s
%   SD^s = P_r^s − P_b^s
%        = (ρ_r − ρ_b) + c·(dtr_r − dtr_b) + (I_r − I_b) + (T_r − T_b) + (ε_r − ε_b)
%   → 위성 시계·궤도 오차(공통)와 TGD·코드 편향(위성 쪽)은 소거,
%     전리층·대류권은 기선이 짧을수록 소거 (공간 상관). 기준국 좌표를 알므로 ρ_b 는 계산 가능.
%   v = SD − [(ρ_r − c·dts_r + I_r + T_r) − (ρ_b − c·dts_b + I_b + T_b)] − c·Δdtr
%   H 한 행 = [ −e_rᵀ (이동국 위치), 1 (상대 시계) ]
%
% 분산 (RTKLIB rtkpos varerr, 코드):  σ²_SD = 2·(f² a² + f² b²/sin²el_r + c²),  f = eratio·efact
%   2 = 두 수신기의 잡음이 독립이라 더해짐,  c = err_bl·(기선길이/10 km)
%
% RTKLIB 이중차분(DD)과의 관계:
%   RTKLIB 은 기준 위성(이동국 고도각 최대)과의 차로 상대 시계를 소거하고 DD 공분산 D·R·Dᵀ 를 쓴다.
%   단일차분 + 상대 시계 상태 + 대각 R 의 최소제곱해는 DD 최소제곱해와 수학적으로 같다
%   (시계를 추정해 없애는 것 = 차분으로 없애는 것, 가중이 일관되면 같은 해).
%   단일차분을 택한 이유: SPP 의 [위치, 시계] 상태 배치·LSQ·EKF 를 그대로 재사용할 수 있다.
%
% 보정 (cfg.dgnss):
%   iono 'auto'      : 기선장 ≥ iono_auto_km (기본 20 km, 중기선 이상) 이면 Klobuchar 를 양쪽에 적용,
%                      미만이면 차분으로 소거된다고 보고 적용 안 함 (기본값)
%        'none'      : 적용 안 함 (RTKLIB DGPS 와 같음 → RTKLIB 비교용),  'klobuchar': 항상 적용
%   trop 'nmf_hydro' : 천정 건조 지연(Saastamoinen, 습도 0) × NMF 건조 매핑을 양쪽에 적용
%   require_phase    : 사용 주파수의 위상이 모두 양쪽에 있는 위성만 사용 (RTKLIB validobs 규칙;
%                      IF 조합은 RTKLIB 도 IF 위상, 즉 두 주파수 위상이 다 있어야 씀)
% 고도각 마스크는 이동국·기준국 양쪽에 적용. 위치 미정(첫 반복, r≈0)이면 이동국 고도각=90°.
%
% 주파수 (ep.sp = signal_plan, cfg.freq_mode):
%   single: 선택한 코드(L1/L2/L5) 하나. 전리층 보정 시 Klobuchar(L1) × (f_L1/f)².
%   dual  : 무전리층 조합 P_IF = Σ coef_k P_k 를 양쪽에서 만들어 차분 (전리층 1차 항 소거 → dgnss.iono 무시).
%     SD_IF = Σ coef_k (P_r,k − P_b,k): 위성 쪽 주파수별 편향(TGD 등)은 차분으로 소거,
%     수신기 쪽 편향은 모든 위성에 공통(주파수마다 같은 코드 고정)이라 상대 시계에 흡수된다.
%     분산 = if_var_factor(기본 3, RTKLIB 과 같음) × 단일 주파수 분산.

x = x(:);
rr = x(sm.pos)';
cdt = x(sm.clk);
b = ep.base;
rb = b.xyz(:)';
dc = cfg.dgnss;
mask = cfg.elev_mask_deg * pi / 180;
% 신호 (run_positioning 이 넣은 주파수별 관측 ep.Pf/Lf 와 signal_plan). 없으면 L1 단일 (이전 호출 호환)
if isfield(ep, 'sp')
    sp = ep.sp; Pr = ep.Pf; Lr = ep.Lf; Pb = b.Pf; Lb = b.Lf;
else
    sp = struct('nf', 1, 'coef', 1, 'iono_scale', 1, 'mode', 'single');
    Pr = ep.P; Lr = ep.L; Pb = b.P; Lb = b.L;
end

[~, ir, ib] = intersect(ep.sat(:), b.sat(:), 'stable');
svb = b.sv;
% 선택한 모든 주파수의 의사거리(와 위상)가 양쪽에 있어야 사용 (하나라도 없으면 그 위성 제외)
ok = sv.ok(ir) & svb.ok(ib) & present(Pr(ir, :)) & present(Pb(ib, :));
if dc.require_phase
    ok = ok & present(Lr(ir, :)) & present(Lb(ib, :));
end
ir = ir(ok); ib = ib(ok);

% 관측 조합: 단일 = 선택 코드 그대로, 이중 = 무전리층 P_IF = Σ coef_k P_k (signal_plan)
Pr_c = Pr(ir, :) * sp.coef(:);
Pb_c = Pb(ib, :) * sp.coef(:);

known = norm(rr) > 1;
bl = norm(rr - rb) * known;                  % 기선장 [m] (현재 추정 위치 기준, 참값 미사용)
use_iono = sp.iono_scale > 0 && dgnss_use_iono(dc, bl, known);   % IF 조합은 전리층 1차 항이 이미 소거됨
[cr, er, az, el] = side(sv, ir, rr, known, ep, nav, cfg, dc, use_iono, sp.iono_scale);
[cb, ~, ~, elb] = side(svb, ib, rb, true, ep, nav, cfg, dc, use_iono, sp.iono_scale);
use = elb >= mask;
if known, use = use & el >= mask; end

v = (Pr_c - Pb_c) - (cr - cb) - cdt;
v = v(use);
m = numel(v);
H = zeros(m, sm.n);
H(:, sm.pos) = -er(use, :);
H(:, sm.clk) = 1;
w = cfg.weight;
f = w.eratio * w.efact_gps;
var = 2 * (f^2 * w.a^2 + f^2 * w.b^2 ./ sin(el(use)).^2 + (dc.err_bl * bl / 1e4)^2);
if sp.nf == 2
    % IF 조합 분산: RTKLIB varerr 와 같이 분산에 if_var_factor(기본 3) 를 곱한다.
    % 이론값은 주파수별 잡음이 같고 독립일 때 Σcoef² (L1/L2 8.9, L1/L5 6.7) — NIS·χ² 로 적합성 확인
    var = dc.if_var_factor * var;
end
R = diag(var);

info.idx = ir(use);
info.sat = ep.sat(ir(use));
info.az = az(use);
info.el = el(use);
info.el_base = elb(use);
info.var = var;
info.rho = cr(use);
info.epoch = struct('baseline_m', bl, 'iono_used', use_iono);   % epoch 단위 값 (위성별 필드와 구분)
end

% ------------------------------------------------------------------------
function tf = dgnss_use_iono(dc, bl, known)
% 전리층 보정 적용 여부
%   'none' → 안 함,  'klobuchar' → 항상,  'auto' → 기선장 ≥ dc.iono_auto_km 일 때만
% 'auto' 의 근거: 차분 후 남는 전리층 ΔI ≈ M_I·∇VTEC·b + VTEC·M_I'(el)·Δel, Δel ≈ b/R
%   → 두 항 모두 기선장 b 에 비례. 단기선에서는 코드 잡음보다 훨씬 작아 보정 이득이 없고,
%     기선이 길어지면 특히 기하 항(기선 방향 축척 오차)이 커져 Klobuchar 로 상당 부분 제거된다.
%   첫 반복(위치 미정)에서는 기선장을 모르므로 적용하지 않는다 (이 반복은 대기 보정 자체를 하지 않음).
switch lower(dc.iono)
    case 'klobuchar'
        tf = true;
    case 'auto'
        tf = known && bl >= dc.iono_auto_km * 1e3;
    otherwise
        tf = false;
end
end

function tf = present(A)
% 행마다 모든 열 값이 유한하고 0 이 아님 (RINEX 에서 빈칸·0 = 관측 없음)
tf = all(isfinite(A) & A ~= 0, 2);
end

function [c, e, az, el] = side(sv, k, r, known, ep, nav, cfg, dc, use_iono, iono_scale)
% 한 수신기 쪽의 모델값 c = ρ − c·dts + I + T 와 시선벡터 e, 방위각·고도각
%   I = Klobuchar(L1) × iono_scale  (선택 주파수 f 에서 (f_L1/f)², 전리층 지연 ∝ 1/f²)
C = gnss_const();
rs = sv.rs(k, :);
n = numel(k);
if ~known
    % 위치 미정 (LSQ 첫 반복, r = 0): 기하거리 |rs|, 대기 0, 고도각 90° 로 두고 다음 반복에서 갱신
    rho = sqrt(sum(rs.^2, 2));
    c = rho - C.c * sv.dts(k);
    e = rs ./ rho;                      % 수신기(원점) → 위성 단위벡터
    az = zeros(n, 1); el = pi / 2 * ones(n, 1);
    return;
end
if cfg.sagnac
    [rho, e] = geodist(rs, r);
else
    d = rs - r; rho = sqrt(sum(d.^2, 2)); e = d ./ rho;
end
[az, el] = sat_azel(rs, r);
llh = ecef2llh(r);
switch lower(dc.trop)
    case 'nmf_hydro'
        zhd = trop_saastamoinen(llh, pi / 2, 0);
        T = zhd * trop_nmf(ep.week, ep.tow, llh, el);
    case 'saastamoinen'
        T = trop_saastamoinen(llh, el, cfg.trop_humidity);
    otherwise
        T = zeros(n, 1);
end
if use_iono
    I = iono_scale * iono_klobuchar(ep.tow, llh, az, el, nav.ion_alpha, nav.ion_beta);
else
    I = zeros(n, 1);
end
c = rho - C.c * sv.dts(k) + T + I;
end
