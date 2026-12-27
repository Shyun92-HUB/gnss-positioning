function robust_range(ax, v, w)
% ROBUST_RANGE  값의 99.5 % 가 들어가는 0 대칭 세로축 범위를 정하고, 벗어난 개수를 적는다 (note_outside).
%   robust_range(ax, v, w)   % w - 범위를 정할 값 (기본 v). PPP 는 처음 1 시간을 뺀 값을 준다 (수렴 뒤의 mm~cm 변화가 보이게)
% RTK 는 처음 몇 epoch 의 실수해가 수십 cm~m 벗어나, 자동 범위로는 cm 크기의 고정해가 한 줄로 보인다.
if nargin < 3, w = v; end
v = v(isfinite(v)); w = w(isfinite(w));
if isempty(w), return; end
m = max(1.3 * pctl(abs(w), 99.5), 1e-3);
ylim(ax, [-m m]); ax.YAxis.Exponent = 0;                % mm 크기여도 축 위에 ×10^-3 을 쓰지 않는다
note_outside(ax, v, 'right');
end
