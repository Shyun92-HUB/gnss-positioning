function [x, P, ts] = rtk_trop(x, P, sm, dt, bl_m, rc, ts)
% RTK_TROP  천정 습윤지연(ZWD) 잔차 상태 관리 (rtk.trop_est = 'est' | 'auto'): 켜기/끄기, 초기화, 과정잡음.
%
%   [x, P, ts] = rtk_trop(x, P, sm, dt, bl_m, rc, ts)
%   입력: x, P - EKF 상태·공분산 (예측 후, 측정 갱신 전),  sm - state_map('rtk') (sm.trp 비면 그대로 반환)
%         dt   - 직전 갱신 이후 [s],  bl_m - 기선 길이 [m]
%         rc   - cfg.rtk (trop_est, trop_auto_km, std_trop, prn_trop)
%         ts   - 관리 상태 ([] 이면 초기화): act (활성), on (이번 epoch 추정 여부)
%   출력: x, P, ts
%
% 모델 (RTKLIB rtkpos udtrop, tropopt = est-ztd 와 같은 구조):
%   상태 Z_r, Z_b : 이동국·기준국 천정 습윤지연 [m]. 사전 모델(rtk.trop = nmf_hydro)은 건조 성분만 넣으므로
%     습윤 성분 전체(보통 0.05–0.3 m)와 건조 모델 오차가 이 상태로 들어간다.
%   경사 지연 = m_w(el) · Z   (m_w: NMF 습윤 매핑, trop_nmf)
%   이중차분: DDT = (m_w,r^s − m_w,r^q) Z_r − (m_w,b^s − m_w,b^q) Z_b   → meas_model_rtk
%     단기선에서는 두 수신기의 고도각이 거의 같아 Z_r − Z_b 만 약하게 보인다 → 사전 분산이 묶는다.
%     기선이 길수록 고도각 차이와 지역 기상 차이가 커져 관측성과 필요성이 함께 커진다.
%   초기화: x = 0.15 m (RTKLIB INIT_ZWD, 중위도 평균 습윤지연),  σ₀ = std_trop (기본 0.3 m)
%   예측:   랜덤워크 P_ii += prn_trop² · dt   (기본 1e-4 m/√s → 1 시간 6 mm, RTKLIB prntrop 과 같음)
%   'auto': 기선 ≥ trop_auto_km (기본 20 km, 전리층·DGNSS 와 같은 중기선 기준) 인 epoch 에만 추정, 아래면 끔.
%   기본값 'none' 의 근거 (2026-12-01, 기선 18/35 km × 정지·이동, RTKLIB est-ztd 와 같은 경향):
%     - 대류권만 추정: 잘못된 고정 증가 (우리 10–64, RTKLIB 24–108), 높이 표준편차 2–3 배.
%       낮 시간 DD 전리층 잔차(고도각 의존)를 ZWD 상태가 흡수하고, ZWD–높이 상관이 강해 정수 분리가 나빠진다.
%     - 전리층 추정(rtk.iono)과 함께 켜면 같은 안테나 기선(CHWN→PUSN)에서 높이 편향 +1.5 → +0.4 cm 로 개선,
%       안테나가 다른 기선(SUWN→ANSG)은 PCO/PCV 미보정 오차를 ZWD·높이가 흡수해 편향이 +12 cm 로 커짐.
%     → 안테나 보정(ANTEX) 이후 다시 평가. 필요하면 사용자가 'est'/'auto' 로 켠다.

if isempty(sm.trp), return; end
if isempty(ts), ts = struct('act', false, 'on', false); end
ts.on = strcmpi(rc.trop_est, 'est') || bl_m >= rc.trop_auto_km * 1e3;
j = sm.trp;
if ~ts.on
    if ts.act
        x(j) = 0; P(j, :) = 0; P(:, j) = 0; ts.act = false;
    end
    return;
end
if ~ts.act
    x(j) = 0.15; P(j, :) = 0; P(:, j) = 0;
    P(j, j) = rc.std_trop^2 * eye(2);
    ts.act = true;
elseif dt > 0
    P(sub2ind(size(P), j, j)) = P(sub2ind(size(P), j, j)) + rc.prn_trop^2 * dt;
end
end
