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
%
% 다중 GNSS (sm.sys, 예 'GE', 'GREC'):
%   SD 에서 위성 쪽 항(위성 시계·궤도, TGD·BGD·TGD1)은 시스템과 관계없이 소거된다. 남는 수신기 쪽 항은
%   시스템마다 다를 수 있다: 수신기의 시스템별 코드 편향 차이 (기준국·이동국 수신기가 다르면 소거 안 됨)
%     SD_s = (ρ_r − ρ_b) + c·Δdtr + ΔISB_s + …     (ΔISB_s = ISB_s,r − ISB_s,b, 첫 시스템은 0)
%   → SPP 와 같은 시계 배치(rcv_clock: LSQ 시스템별 상대 시계, EKF 상대 시계 + 상대 ISB)를 쓴다.
%   RTKLIB 은 시스템마다 기준 위성을 따로 잡아 이중차분한다 (rtkpos ddres). 시스템별 상대 시계를 추정하는
%   단일차분과 같은 해다 (위의 "RTKLIB 이중차분과의 관계" 를 시스템마다 적용한 것).
%   주파수·IF 계수·전리층 배율은 위성별 값 (signal_rows: BeiDou B1I, GLONASS FDMA 채널).
%   GLONASS: 수신기 잡음 분산 efact_glo² 배 (RTKLIB EFACT_GLO). 채널마다 다른 수신기 코드 편향(IFB)은 두 수신기가
%     같은 기종이면 거의 소거되지만, 기종이 다르면 남는다 (모델하지 않음, RTKLIB 2.4.3 DGPS 도 같음).

x = x(:);
rr = x(sm.pos)';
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

% 위성별 신호 값 (시스템마다 주파수·IF 계수·전리층 배율이 다름). 이전 호출(sp 에 by 없음)은 첫 시스템 값
if isfield(sp, 'by')
    [~, coef, isc] = signal_rows(sp, ep.sat(ir));
else
    coef = repmat(sp.coef(:)', numel(ir), 1); isc = sp.iono_scale * ones(numel(ir), 1);
end
[cdt, Hclk, sys_ok] = rcv_clock(x, sm, ep.sat(ir));    % 위성별 상대 시계 항 (시스템별)
keep = sys_ok & all(isfinite(coef), 2);              % 상태에 없는 시스템, 채널 모르는 GLONASS 제외
ir = ir(keep); ib = ib(keep); coef = coef(keep, :); isc = isc(keep); cdt = cdt(keep); Hclk = Hclk(keep, :);

% 관측 조합: 단일 = 선택 코드 그대로, 이중 = 무전리층 P_IF = Σ coef_k P_k (signal_plan, 위성별 계수)
Pr_c = sum(Pr(ir, :) .* coef, 2);
Pb_c = sum(Pb(ib, :) .* coef, 2);

known = norm(rr) > 1;
bl = norm(rr - rb) * known;                  % 기선장 [m] (현재 추정 위치 기준, 참값 미사용)
use_iono = sp.nf == 1 && dgnss_use_iono(dc, bl, known);   % IF 조합은 전리층 1차 항이 이미 소거됨
[cr, er, az, el] = rcv_model(sv, ir, rr, known, ep, nav, cfg, dc.trop, use_iono, isc);
[cb, ~, ~, elb] = rcv_model(svb, ib, rb, true, ep, nav, cfg, dc.trop, use_iono, isc);
use = elb >= mask;
if known, use = use & el >= mask; end

v = (Pr_c - Pb_c) - (cr - cb) - cdt;
v = v(use);
m = numel(v);
H = zeros(m, sm.n);
H(:, sm.pos) = -er(use, :);
H = H + Hclk(use, :);
w = cfg.weight;
efact = w.efact_gps * ones(m, 1);           % 시스템 오차 배율: GLONASS 만 efact_glo (RTKLIB varerr)
if isfield(w, 'efact_glo'), efact(sat_sys(ep.sat(ir(use))) == 'R') = w.efact_glo; end
f = w.eratio * efact;
var = 2 * (f.^2 * w.a^2 + f.^2 * w.b^2 ./ sin(el(use)).^2 + (dc.err_bl * bl / 1e4)^2);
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
