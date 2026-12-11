function xy = error_ellipse(P2, p, n)
% ERROR_ELLIPSE  2차원 공분산 P2 의 확률 p 오차타원 위의 점들 (원점 중심).
%
%   xy = error_ellipse(P2, p, n)      % P2: 2×2, p: 확률(예 0.95), n: 점 개수 → n×2
%
% 수식: 2차원 가우시안 오차 e 에 대해 eᵀ P⁻¹ e ~ χ²(2) 이므로 확률 p 영역은
%   eᵀ P⁻¹ e ≤ k²,   k² = χ²(p, 2) = -2 ln(1-p)     (p=0.95 → k = 2.4477)
%   P = V Λ Vᵀ (고유분해) 로 두면 경계는  e(θ) = k · V Λ^{1/2} [cos θ; sin θ]
%   → 장·단반경 = k√λ, 방향 = 고유벡터.
% 주의: 1차원 95% (1.96σ) 를 두 축에 따로 쓰면 2차원 확률은 약 90% 밖에 안 된다.

if nargin < 3, n = 100; end
k = sqrt(chi2_inv(p, 2));
[V, D] = eig((P2 + P2') / 2);
th = linspace(0, 2 * pi, n);
xy = (k * V * sqrt(max(D, 0)) * [cos(th); sin(th)])';
end
