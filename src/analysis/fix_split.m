function [fx, rtk] = fix_split(sol)
% FIX_SPLIT  해를 고정해와 그 밖의 해로 나눈다 (그림과 통계에서 둘을 구분할 때).
%
%   [fx, rtk] = fix_split(sol)
%   fx  - N×1, 유효한 고정해 epoch (q = 1).  RTK 가 아니면 유효한 epoch 전부 (구분할 것이 없으므로 모두 진하게 그린다)
%   rtk - 고정해·실수해의 구분이 있는 결과인지 (q 가 1 또는 2 인 epoch 가 있음)
v = logical(sol.valid(:)); fx = v; rtk = false;
if ~isfield(sol, 'q'), return; end                     % 품질 코드가 없는 해: 구분하지 않는다
q = sol.q(:);
rtk = any(v & (q == 1 | q == 2));
if rtk, fx = v & q == 1; end
end
