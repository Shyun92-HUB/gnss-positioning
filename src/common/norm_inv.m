function x = norm_inv(p)
% NORM_INV  표준정규분포의 분위수 (Statistics Toolbox 의 norminv 대체).
%
%   x = norm_inv(p)    % P(Z ≤ x) = p,  Z ~ N(0, 1)
%
% 수식: Φ(x) = ½ erfc(−x/√2)  →  x = −√2 · erfcinv(2p)
%   (erfcinv 는 MATLAB 기본 함수. Python: scipy.special.ndtri 또는 scipy.stats.norm.ppf)
% 용도: Baarda w-검정 임계값 k = Φ⁻¹(1 − α₀/2), 최소 검출 편향(MDB)의 비중심도.

x = -sqrt(2) * erfcinv(2 * p);
end
