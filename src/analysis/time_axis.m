function time_axis(ax, info, r)
% TIME_AXIS  시계열 그림의 가로축: 범위, 눈금, 이름. 여러 날이면 눈금은 그날의 시각(0~24)으로 적고, 자정에는 세로선을 긋고 눈금에 0 대신 날짜를 적는다.
%
%   time_axis(ax, info, r)
%   입력: ax   - 시간축을 함께 쓰는 칸들 (위에서 아래로). 눈금과 이름은 맨 아래 칸에 적는다
%         info - xlabel, (선택) tlim [h], (선택) days: 원점의 날부터 하루씩의 이름 ('12-01')
%         r    - (선택) 가로축 범위 [최소 최대] (plot.time)
% 원점부터 이어서 센 시각(25, 26, ...)은 어느 날 몇 시인지 알기 어려워서 이렇게 적는다. 자료의 좌표는 그대로 원점부터의 시간이다.
a = ax(end);
if isfield(info, 'tlim'), xlim(a, info.tlim); end
if nargin > 2, set_axis_range(a, 'x', r); end
xlabel(a, info.xlabel);
if ~isfield(info, 'days'), return; end
L = xlim(a); if floor(L(1) / 24) >= ceil(L(2) / 24) - 1, return; end
st = [1 2 3 4 6 12]; k = find(diff(L) ./ st <= 8, 1);
nm = @(d) info.days{min(d + 1, numel(info.days))};
if isempty(k)                                      % 나흘이 넘으면 눈금에 날짜만
    d = 24 * ceil(diff(L) / 24 / 8); x = ceil(L(1) / d) * d:d:L(2); lb = arrayfun(@(q) nm(round(q / 24)), x, 'UniformOutput', false);
else
    x = ceil(L(1) / st(k)) * st(k):st(k):L(2); lb = compose('%d', mod(x, 24));
    for q = find(mod(x, 24) == 0), lb{q} = nm(x(q) / 24); end      % 선 옆에 적으면 자료에 가려져서 눈금에 적는다
end
xticks(a, x); xticklabels(a, lb); xtickangle(a, 0);
for j = 1:numel(ax) - 1, xticks(ax(j), x); xticklabels(ax(j), {}); end      % 위 칸의 세로 격자를 맨 아래 칸의 눈금에 맞춘다
S = viz_style();
for q = 24 * (floor(L(1) / 24) + 1:ceil(L(2) / 24) - 1)
    for j = 1:numel(ax), xline(ax(j), q, '-', 'Color', S.ink2, 'LineWidth', 0.8, 'HandleVisibility', 'off'); end
end
end
