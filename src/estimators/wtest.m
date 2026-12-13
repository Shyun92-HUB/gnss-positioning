function [w, mdb, r] = wtest(v, H, R, P, kind, lambda0)
% WTEST  Baarda w-검정 통계량과 최소 검출 편향(MDB): 위성 단위 이상치 식별.
%
%   [w, mdb, r] = wtest(v, H, R, P, kind, lambda0)
%   입력: v, H, R - 측정 잔차(m×1), 자코비안(m×n), 측정 공분산(m×m)
%         P       - kind = 'post'  : LSQ 추정 공분산 (HᵀWH)⁻¹,  v = 사후 잔차 v̂ = z − h(x̂)
%                   kind = 'innov' : EKF 사전 공분산 P⁻,        v = 사전 혁신 ν = z − h(x⁻)
%         lambda0 - 비중심도 λ₀ (fde_param). 생략하면 mdb = []
%   출력: w   - 측정별 w 통계량 (m×1). 이상치가 없으면 w_i ~ N(0, 1)
%         mdb - 측정별 최소 검출 편향 [m] (이 크기 편향은 검출력 γ 로 잡힘). 검사 불가면 Inf
%         r   - 리던던시 수 (0~1). LSQ 에서 Σr_i = m − n. 0 에 가까우면 그 측정은 검사 불가
%
% 이론 (단일 이상치 대립가설: 측정 i 에만 편향 ∇,  z = h(x) + c_i ∇ + ε,  c_i = i 번째 단위벡터):
%   'post' (LSQ):  Q_v = R − H P Hᵀ (사후 잔차 공분산),  W = R⁻¹
%       w_i = (W v̂)_i / √(W Q_v W)_ii          (W 대각이면 = v̂_i / √(Q_v)_ii)
%       r_i = (Q_v W)_ii,   E[w_i] = ∇ √((W Q_v W)_ii) = ∇ √r_i / σ_i
%   'innov' (EKF):  혁신 ν ~ N(0, S),  S = H P⁻ Hᵀ + R  → 위 식에서 W Q_v W 자리에 S⁻¹
%       w_i = (S⁻¹ν)_i / √(S⁻¹)_ii
%     → |ν_i|/√S_ii (기존 게이팅)와 달리 혁신 사이 상관(공통 사전 위치 오차)을 고려한다.
%       사전 정보가 약하면(S 가 큼) 'post' 와 같은 판정이 된다.
%   MDB_i = √(λ₀ / B_ii),  B = W Q_v W 또는 S⁻¹  (W 대각이면 = σ_i √(λ₀ / r_i))
%     λ₀ = (k + Φ⁻¹(γ))²,  k = Φ⁻¹(1 − α₀/2).  α₀ = 0.001, γ = 0.8 → λ₀ = 17.07
%
% 설계 이유:
%   - χ² 검사(vᵀWv)는 epoch 전체가 맞는지만 알려 준다. w_i 는 "어느 측정인가" 를 가장 강력하게
%     (단일 이상치 가정에서 최강력 검정) 판정한다 (Baarda 1968, data snooping).
%   - r_i ≈ 0 인 측정(기하적으로 혼자인 위성)은 오차가 해로 흡수되어 잔차에 남지 않는다.
%     이런 측정은 w 를 0, MDB 를 Inf 로 두어 "검사 불가" 로 표시한다.
%   - R 이 대각이 아니어도(상관 측정) 같은 식으로 동작한다.

m = numel(v);
w = zeros(m, 1); r = zeros(m, 1); mdb = [];
if m == 0, return; end
switch kind
    case 'post'
        W = inv(R);
        Qv = R - H * P * H';
        B = W * Qv * W;
        u = W * v;
    case 'innov'
        S = H * P * H' + R;
        B = inv(S);
        u = B * v;
    otherwise
        error('wtest:kind', 'kind 는 post 또는 innov');
end
B = (B + B') / 2;
b = max(diag(B), 0);
r = b .* diag(R);                          % 대각 W 에서 r_i = (Q_v W)_ii 와 같음
ok = r > 1e-8;                             % 검사 가능한 측정
w(ok) = u(ok) ./ sqrt(b(ok));
if nargin >= 6 && ~isempty(lambda0)
    mdb = inf(m, 1);
    mdb(ok) = sqrt(lambda0 ./ b(ok));
end
end
