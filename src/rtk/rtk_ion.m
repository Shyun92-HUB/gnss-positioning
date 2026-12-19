function [x, P, is, info] = rtk_ion(x, P, sm, ep, t, dt, bl_m, rc, is)
% RTK_ION  단일차분 전리층 상태 관리 (rtk.iono = 'est'): 과정잡음, 장기 단절 시 재시작, 새 위성 초기화.
%
%   [x, P, is, info] = rtk_ion(x, P, sm, ep, t, dt, bl_m, rc, is)
%   입력: x, P - EKF 상태·공분산 (예측 후, 측정 갱신 전),  sm - state_map('rtk') (sm.ion 비어 있으면 그대로 반환)
%         ep   - 이동국 epoch (sat, Lf, base.sat, base.Lf),  t - 시각 [s],  dt - 직전 갱신 이후 [s]
%         bl_m - 기선 길이 [m] (예측 위치 − 기준국),  rc - cfg.rtk (std_iono, prn_iono, max_out_s)
%         is   - 관리 상태 ([] 이면 초기화): act (max_sat×1), t (마지막 관측 시각), on (이번 epoch 추정 여부)
%   출력: x, P, is,  info.n_init (이번에 초기화한 위성 수)
%
% 모델 (RTKLIB rtkpos udion, ionoopt = est-stec 과 같은 구조):
%   상태 I^s = I_r^s − I_b^s : 단일차분 경사 전리층 지연 [m], 그 위성 시스템의 첫 주파수 기준
%     (GPS L1, Galileo E1, BeiDou B1I). 주파수 f 에서는 γ_f I^s, γ_f = (f₁/f_f)² (위성별 주파수, signal_rows).
%   이중차분에서 −γ_f (I^s − I^q) (위상), +γ_f (I^s − I^q) (코드)  → meas_model_rtk.
%   이중 주파수: 위상 L1·L2 의 차가 전리층을, 같은 주파수의 코드−위상 차가 모호정수를 분리한다.
%   단일 주파수: 코드(+I)와 위상(−I)의 부호 차로만 보이므로 약하게 관측되고 사전 분산이 주로 묶는다.
%
%   사전 분산·과정잡음을 기선 길이에 비례시킨다 (전리층 공간 기울기 ~ 수 mm/km):
%     초기화:  x = 0,  σ₀ = std_iono · bl / 10 km            (기본 0.01 m / 10 km)
%     예측:    P_ii += (prn_iono · bl / 10 km)² · dt           (랜덤워크, 기본 1e-4 m/√s / 10 km)
%   기본값 근거 (2026-12-01, 기선 18/35 km × 정지·이동, (std, prn) = (0.03,1e-3)…(0.01,1e-4) 비교):
%     (0.01, 1e-4) 가 fix 수 최대, 잘못된 고정 0. RTKLIB 기본값 (0.03, 1e-3) 은 전리층이 너무 자유로워
%     모호정수 분리가 느리다 (RTKLIB est-stec 도 fix 수가 off 보다 줄었음).
%   → 단기선에서는 0 에 강하게 묶여 '전리층 무시'와 같아지고, 기선이 길수록 자유도가 커진다.
%   RTKLIB 은 천정 상태 + 매핑함수, 과정잡음에 cos(el) 를 곱한다. 이 프로그램은 경사 지연을 직접 상태로 두어
%   매핑함수 오차가 없고, 위성이 움직이며 생기는 경사 지연 변화는 랜덤워크가 흡수한다.
%   사이클 슬립에서는 재시작하지 않는다 (전리층은 연속이고, 슬립은 모호정수에만 영향).

info = struct('n_init', 0);
if isempty(sm.ion), return; end
ns = numel(sm.ion);                            % max_sat (sm.ion(sat) = 0 이면 설정에 없는 시스템)
if isempty(is), is = struct('act', false(ns, 1), 't', nan(ns, 1), 'on', false); end
% 0) 'auto': 기선 ≥ iono_auto_km (기본 20 km, dgnss.iono_auto_km 과 같은 중기선 기준) 인 epoch 에만 추정.
%    근거: DD 전리층 잔차 ≈ ∇I · b 는 기선에 비례. 단기선에서는 위상 잡음보다 작아 상태를 늘리면
%    (전리층–모호정수–위치 상관) 고정만 느려진다. 기준 아래로 내려가면 상태를 모두 끈다 (x = P = 0).
is.on = strcmpi(rc.iono, 'est') || bl_m >= rc.iono_auto_km * 1e3;
if ~is.on
    j = sm.ion(is.act);
    x(j) = 0; P(j, :) = 0; P(:, j) = 0;
    is.act(:) = false;
    return;
end
s10 = max(bl_m, 1) / 1e4;                      % 기선 / 10 km (영기선에서 0 분산 방지로 최소 1 m)

% 1) 과정잡음
if dt > 0
    j = sm.ion(is.act);
    P(sub2ind(size(P), j, j)) = P(sub2ind(size(P), j, j)) + (rc.prn_iono * s10)^2 * dt;
end
% 2) 장기 단절 재시작
lost = is.act & ~(t - is.t <= rc.max_out_s);
for s = find(lost)'
    j = sm.ion(s); x(j) = 0; P(j, :) = 0; P(:, j) = 0;
end
is.act(lost) = false;
% 3) 양쪽에서 L1 위상이 보이는 위성: 관측 시각 기록, 비활성이면 초기화
[~, ir, ib] = intersect(ep.sat(:), ep.base.sat(:), 'stable');
for k = 1:numel(ir)
    s = ep.sat(ir(k));
    if s < 1 || s > ns || sm.ion(s) == 0, continue; end
    a = [ep.Lf(ir(k), 1), ep.base.Lf(ib(k), 1)];
    if ~all(isfinite(a) & a ~= 0), continue; end
    is.t(s) = t;
    if is.act(s), continue; end
    j = sm.ion(s);
    x(j) = 0; P(j, :) = 0; P(:, j) = 0;
    P(j, j) = (rc.std_iono * s10)^2;
    is.act(s) = true;
    info.n_init = info.n_init + 1;
end
end
