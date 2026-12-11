function x = chi2_inv(p, k)
% CHI2_INV  카이제곱 분포의 분위수 (Statistics Toolbox 의 chi2inv 대체).
%
%   x = chi2_inv(p, k)    % P(X ≤ x) = p,  X ~ χ²(k)
%
% 수식: χ²(k) 는 Gamma(k/2, 2) 분포이므로  x = 2 · gammaincinv(p, k/2)
%   (gammaincinv 는 정규화된 하부 불완전 감마함수의 역함수, MATLAB 기본 함수.
%    Python: scipy.special.gammaincinv 또는 scipy.stats.chi2.ppf)
% 용도: LSQ 잔차 검정(RTKLIB valsol, 유의수준 0.001), NIS/NEES 신뢰구간.

x = 2 * gammaincinv(p, k / 2);
end
