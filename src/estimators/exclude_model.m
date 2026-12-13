function [v, H, R, mi] = exclude_model(fun, x, excl)
% EXCLUDE_MODEL  측정 모델에서 지정한 위성의 측정 행을 뺀다 (위성 단위 이상치 제거용 래퍼).
%
%   [v, H, R, mi] = exclude_model(fun, x, excl)
%   입력: fun  - 측정 모델 핸들 [v, H, R, mi] = fun(x)
%         x    - 상태
%         excl - 제외할 위성 번호 (sat, 빈 배열이면 그대로)
%   사용: fun_ex = @(x) exclude_model(fun, x, excl);
%
% 설계 이유: 측정 모델(SPP, DGNSS, 단일·이중 주파수, 이후 RTK·PPP)을 고치지 않고 추정기 쪽에서
%   측정 행만 빼므로 모든 측위 방식에 같은 FDE 를 쓸 수 있다. R 은 대각이 아닐 수도 있으므로
%   행과 열을 함께 고른다.

[v, H, R, mi] = fun(x);
if isempty(excl) || isempty(v), return; end
k = ~ismember(mi.sat(:), excl(:));
v = v(k); H = H(k, :); R = R(k, k);
mi = model_rows(mi, k);
end
