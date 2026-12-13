function [stat, dop, chi2_ok] = lsq_quality(info, lopt, force)
% LSQ_QUALITY  LSQ 해의 품질 검사 (RTKLIB pntpos valsol 과 같은 식).
%
%   [stat, dop, chi2_ok] = lsq_quality(info, lopt, force)
%   입력: info  - lsq_solve 출력 (ssr, dof, model.az, model.el)
%         lopt  - cfg.lsq (validate, chi2_alpha, max_gdop)
%         force - true 이면 lopt.validate 와 상관없이 검사 (RAIM 후보 판정용, 생략 시 false)
%   출력: stat    - 'ok' | 'chi2' | 'gdop'
%         dop     - [GDOP PDOP HDOP VDOP]
%         chi2_ok - χ² 검사 통과 여부 (validate 와 상관없이 계산, FDE trigger = global 용)
%
% 검사: vᵀWv > χ²(1 − α, m − n) → 'chi2',   GDOP > max_gdop (또는 계산 불가) → 'gdop'

if nargin < 3, force = false; end
dop = compute_dop(info.model.az, info.model.el);
chi2_ok = ~(info.dof > 0 && info.ssr > chi2_inv(1 - lopt.chi2_alpha, info.dof));
stat = 'ok';
if ~(lopt.validate || force)
    return;                         % 검사 생략 (RTKLIB DGPS 는 상대측위 해에 valsol 검사를 하지 않음)
elseif ~chi2_ok
    stat = 'chi2';
elseif ~(dop(1) > 0 && dop(1) <= lopt.max_gdop)
    stat = 'gdop';
end
end
