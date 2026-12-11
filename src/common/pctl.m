function p = pctl(x, pct)
% PCTL  백분위수 (Statistics Toolbox 의 prctile 대체, 선형보간, NaN 제외).
%
%   p = pctl(x, pct)     % 예) pctl(abs(err), 95) = 95% 오차
% 정의: 정렬한 값 x(1..n) 에서 위치 1 + (n-1)·pct/100 를 선형보간
%   (numpy.percentile 기본값 'linear' 와 같은 정의)

x = sort(x(~isnan(x(:))));
n = numel(x);
if n == 0, p = NaN; return; end
pos = 1 + (n - 1) * pct / 100;
lo = floor(pos); hi = ceil(pos);
p = x(lo) + (x(hi) - x(lo)) * (pos - lo);
end
