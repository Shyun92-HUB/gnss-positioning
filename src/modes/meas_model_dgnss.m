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
%   require_phase    : L1 위상이 양쪽에 있는 위성만 사용 (RTKLIB validobs 규칙)
% 고도각 마스크는 이동국·기준국 양쪽에 적용. 위치 미정(첫 반복, r≈0)이면 이동국 고도각=90°.

C = gnss_const();
x = x(:);
rr = x(sm.pos)';
cdt = x(sm.clk);
b = ep.base;
rb = b.xyz(:)';
dc = cfg.dgnss;
mask = cfg.elev_mask_deg * pi / 180;

[~, ir, ib] = intersect(ep.sat(:), b.sat(:), 'stable');
svb = b.sv;
ok = sv.ok(ir) & svb.ok(ib) & isfinite(ep.P(ir)) & isfinite(b.P(ib));
if dc.require_phase
    ok = ok & isfinite(ep.L(ir)) & ep.L(ir) ~= 0 & isfinite(b.L(ib)) & b.L(ib) ~= 0;
end
ir = ir(ok); ib = ib(ok);

known = norm(rr) > 1;
bl = norm(rr - rb) * known;                  % 기선장 [m] (현재 추정 위치 기준, 참값 미사용)
use_iono = dgnss_use_iono(dc, bl, known);
[cr, er, az, el] = side(sv, ir, rr, known, ep, nav, cfg, dc, use_iono);
[cb, ~, ~, elb] = side(svb, ib, rb, true, ep, nav, cfg, dc, use_iono);
use = elb >= mask;
if known, use = use & el >= mask; end

v = (ep.P(ir) - b.P(ib)) - (cr - cb) - cdt;
v = v(use);
m = numel(v);
H = zeros(m, sm.n);
H(:, sm.pos) = -er(use, :);
H(:, sm.clk) = 1;
w = cfg.weight;
f = w.eratio * w.efact_gps;
var = 2 * (f^2 * w.a^2 + f^2 * w.b^2 ./ sin(el(use)).^2 + (dc.err_bl * bl / 1e4)^2);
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

function [c, e, az, el] = side(sv, k, r, known, ep, nav, cfg, dc, use_iono)
% 한 수신기 쪽의 모델값 c = ρ − c·dts + I + T 와 시선벡터 e, 방위각·고도각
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
    I = iono_klobuchar(ep.tow, llh, az, el, nav.ion_alpha, nav.ion_beta);
else
    I = zeros(n, 1);
end
c = rho - C.c * sv.dts(k) + T + I;
end
