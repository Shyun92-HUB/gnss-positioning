function set_axis_range(ax, xy, r)
% SET_AXIS_RANGE  축 범위 지정. xy = 'x' | 'y',  r = [최소 최대] ([] = 지금 범위 유지, NaN = 그쪽만 유지)
if isempty(r), return; end
f = [upper(xy) 'Lim'];
c = ax.(f);
k = isnan(r);
span = diff(c);
r(k) = c(k);
if r(1) >= r(2)            % 한쪽만 정했는데 자동 범위 밖인 경우: 자동 쪽을 밀어 폭을 지킨다
    if k(1), r(1) = r(2) - span; else, r(2) = r(1) + span; end
end
ax.(f) = r;
end
