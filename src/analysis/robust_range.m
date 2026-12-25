function robust_range(ax, v)
% ROBUST_RANGE  값의 99.5 % 가 들어가는 0 대칭 세로축 범위를 정하고, 벗어난 개수를 적는다 (note_outside).
% RTK 는 처음 몇 epoch 의 실수해가 수십 cm~m 벗어나, 자동 범위로는 cm 크기의 고정해가 한 줄로 보인다.
v = v(isfinite(v));
if isempty(v), return; end
m = max(1.3 * pctl(abs(v), 99.5), 1e-3);
ylim(ax, [-m m]);
note_outside(ax, v);
end
