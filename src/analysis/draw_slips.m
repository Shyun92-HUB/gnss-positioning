function tl = draw_slips(parent, q, sol, info, who)
% DRAW_SLIPS  사이클 슬립의 위치: 가로 시간, 세로 위성. 옅은 선 = 관측한 구간, 점 = 슬립 (색 = 처음 걸린 검사).
%
%   tl = draw_slips(parent, q, sol, info, who)
%   q - res.obs_tab (obs_rows),  sol - 해 (epoch 시각),  info - draw_enu_timeseries 와 같음,  who - 'all' | 'rover' | 'base'
% 'all' 이면 위성마다 두 줄: 위 = 이동국, 아래 = 기준국. 이중차분은 어느 쪽에서 나도 미지정수를 다시 추정해야 하므로 함께 본다.
% 개수는 위성·epoch 단위다 (두 주파수가 함께 걸려도 하나). 첫 epoch 는 모든 위성이 '새로 보임' 이라 끊김에서 뺀다.
S = viz_style();
t = ((sol.week - info.w0) * 604800 + sol.tow - info.tow0) / 3600;
rc = [1 2]; if strcmp(who, 'rover'), rc = 1; elseif strcmp(who, 'base'), rc = 2; end
rc = rc(ismember(rc, unique(q.rcv)));
if isempty(rc), tl = draw_message(parent, {'그릴 관측이 없습니다.'}); return; end
in = ismember(q.rcv, rc);
u = sat_order(q.sat(in)); nu = numel(u);
off = 0; if numel(rc) == 2, off = [-0.2 0.2]; end
code = [1 2 4 3]; nm = {'LLI', 'GF', 'MW', '신호 끊김'}; col = [S.series([1 2 7], :); S.ink2];
tl = tiledlayout(parent, 1, 1, 'Padding', 'compact');
ax = nexttile(tl); hold(ax, 'on');
n = zeros(4, 2); st = ~isfield(sol, 'cut') || sol.cut.first;      % 구간을 골라 중간부터 보면 첫 epoch 의 끊김도 진짜다
for m = 1:numel(rc)
    k = q.rcv == rc(m);
    P = unique([q.sat(k), q.epoch(k)], 'rows');                    % 관측한 구간: 끊긴 곳에서 선을 자른다
    x = t(P(:, 2)); [~, y] = ismember(P(:, 1), u);
    d = diff(x); same = diff(y) == 0; dt = median(d(same));
    cut = [~(same & d <= 1.5 * dt); false]; j = (1:numel(x))' + [0; cumsum(cut(1:end - 1))];
    X = nan(max(j), 1); Y = X; X(j) = x; Y(j) = y + off(m);
    plot(ax, X, Y, '-', 'Color', S.axis, 'LineWidth', 1.5);
end
for c = [4 1 2 3]                                                  % 끊김을 먼저 그려 슬립이 위에 오게
    for m = 1:numel(rc)
        k = q.rcv == rc(m) & q.slip == code(c) & ~(code(c) == 3 & st & q.epoch == min(q.epoch));
        P = unique([q.sat(k), q.epoch(k)], 'rows'); n(c, m) = size(P, 1);
        [~, y] = ismember(P(:, 1), u);
        plot(ax, t(P(:, 2)), y + off(m), '.', 'Color', col(c, :), 'MarkerSize', 9);
    end
end
style_axes(ax, S); ax.YGrid = 'off';
set(ax, 'YDir', 'reverse', 'YLim', [0.4, nu + 0.6], 'YTick', 1:nu);
lb = cellstr(sat_str(u)); lb = lb(:); fs = min(9, 280 / nu);
if nu > 35, lb(2:2:end) = strcat(lb(2:2:end), {repmat(' ', 1, 9)}); fs = max(6, min(9, 500 / nu)); end      % 위성이 많으면 이름을 두 줄로 엇갈려, 글자를 줄이지 않아도 겹치지 않게
ax.YTickLabel = lb;
ax.YAxis.FontSize = fs;
time_axis(ax, info, info.opt.time);
h = gobjects(1, 4); ln = cell(1, 4);
for c = 1:4
    h(c) = plot(ax, NaN, NaN, '.', 'Color', col(c, :), 'MarkerSize', 16);
    ln{c} = sprintf('%s %s', nm{c}, strjoin(compose('%d', n(c, 1:numel(rc))), ' / '));
end
lg = legend(ax, h, ln, 'Orientation', 'horizontal', 'Location', 'northoutside', 'Box', 'off');
if isa(parent, 'matlab.graphics.layout.TiledChartLayout'), lg.NumColumns = 2; end      % 두 결과를 나란히: 폭이 좁다
lg.TextColor = S.ink; lg.FontName = S.font;
w = {'이동국', '기준국'};
if numel(rc) == 2, s = '위성마다 위 줄 = 이동국, 아래 줄 = 기준국.  개수 = 이동국 / 기준국'; else, s = [w{rc} '의 슬립']; end
subtitle(tl, s, 'FontName', S.font, 'FontSize', 9, 'Color', S.ink2);
end
