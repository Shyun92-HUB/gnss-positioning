function [x, P] = ekf_init(x_lsq, P_lsq, sm, ecfg, sb2)
% EKF_INIT  첫 유효 epoch 의 LSQ 해로 EKF 상태와 공분산을 초기화한다.
%
%   [x, P] = ekf_init(x_lsq, P_lsq, sm, ecfg)
%   입력: x_lsq, P_lsq - LSQ 해 [r; c·dtr] 와 공분산 (4×4)
%   초기값:
%     위치·시계 바이어스 : LSQ 해, 공분산은 LSQ 공분산(상관 포함)을 그대로
%     속도              : 0,  σ = init_sigma_vel   (정지 여부를 모르므로 넉넉히)
%     시계 드리프트      : 0,  σ = init_sigma_drift
% 설계 이유: 초기 공분산이 실제 초기오차를 덮어야 필터가 일관(consistent)하게 시작한다.
%   LSQ 공분산은 같은 측정 모델로 계산된 값이라 위치·시계 초기 불확실성으로 적절하다.

x = zeros(sm.n, 1);
P = zeros(sm.n);
ix = [sm.pos, sm.clk];
x(ix) = x_lsq(:);
P(ix, ix) = P_lsq;
if ~isempty(sm.vel)
    P(sm.vel, sm.vel) = ecfg.init_sigma_vel^2 * eye(3);
end
if ~isempty(sm.drift)
    P(sm.drift, sm.drift) = ecfg.init_sigma_drift^2;
end
% 위성 편향: 0 ± σ_b (정상상태 분산). LSQ 위치 오차에 편향이 이미 섞여 있지만 상관은 무시
%   (LSQ 공분산이 RTKLIB 전체 분산으로 계산되어 위치 불확실성은 충분히 크게 잡혀 있음)
if ~isempty(sm.bias)
    P(sub2ind(size(P), sm.bias, sm.bias)) = sb2(:)';
end
end
