function [k, lambda0] = fde_param(fopt)
% FDE_PARAM  w-검정 임계값과 MDB 비중심도.
%
%   [k, lambda0] = fde_param(fopt)
%   입력: fopt - cfg.fde (alpha: 측정 하나의 양측 유의수준 α₀, power: 검출력 γ)
%   출력: k       = Φ⁻¹(1 − α₀/2)            (α₀ = 0.001 → 3.29)
%         lambda0 = (k + Φ⁻¹(γ))²             (γ = 0.8 → 17.07)
% 해석: 이상치가 없을 때 |w_i| > k 일 확률이 α₀ (측정 하나당 오경보율).
%   편향이 MDB 이면 |w_i| > k 일 확률이 약 γ.

k = norm_inv(1 - fopt.alpha / 2);
lambda0 = (k + norm_inv(fopt.power))^2;
end
