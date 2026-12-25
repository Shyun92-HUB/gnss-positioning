function tl = draw_track(parent, C, col, opt)
% DRAW_TRACK  이동 측위의 수평 궤적 (E-N 평면). 원점은 첫 위치이고, 정확도는 나타내지 않는다.
%
%   tl = draw_track(parent, C, col, opt)     % C: compare_results 의 출력 (결과 1개 또는 2개),  col: 결과마다의 색,  opt: plot_opts
S = viz_style();
tl = tiledlayout(parent, 1, 1, 'TileSpacing', 'compact', 'Padding', 'compact');
ax = nexttile(tl); hold(ax, 'on');
n = numel(C.R); h = gobjects(1, n + 2);
for k = 1:n
    e = C.R(k).enu(:, 1:2);                         % 해가 없는 epoch(NaN)에서 선이 끊긴다
    plot(ax, e(:, 1), e(:, 2), '-', 'Color', [col(k, :) 0.35], 'LineWidth', S.line_w * opt.line_width);
    u = C.R(k).fix;                                 % RTK: 고정해는 진하게, 실수해는 옅게
    if C.R(k).rtk, scatter(ax, e(~u, 1), e(~u, 2), 6, pale_color(col(k, :)), 'filled'); end
    h(k) = scatter(ax, e(u, 1), e(u, 2), 6, col(k, :), 'filled', 'MarkerFaceAlpha', 0.5);
    if ~any(u), h(k) = plot(ax, NaN, NaN, '.', 'Color', col(k, :), 'MarkerSize', 12); end
    v = find(all(isfinite(e), 2));
    if isempty(v), continue; end
    plot(ax, e(v(1), 1), e(v(1), 2), 'o', 'Color', col(k, :), 'MarkerFaceColor', 'w', 'MarkerSize', 9, 'LineWidth', 1.6);
    plot(ax, e(v(end), 1), e(v(end), 2), 's', 'Color', col(k, :), 'MarkerFaceColor', col(k, :), 'MarkerSize', 9);
end
h(n + 1) = plot(ax, NaN, NaN, 'o', 'Color', S.ink, 'MarkerFaceColor', 'w', 'MarkerSize', 8, 'LineWidth', 1.4);
h(n + 2) = plot(ax, NaN, NaN, 's', 'Color', S.ink, 'MarkerFaceColor', S.ink, 'MarkerSize', 8);
style_axes(ax, S);
axis(ax, 'equal');
xlabel(ax, 'E [m]'); ylabel(ax, 'N [m]');
nm = [{C.R.name}, {'시작', '끝'}];
if any([C.R.rtk]), h(end + 1) = plot(ax, NaN, NaN, '.', 'Color', pale_color(S.ink2), 'MarkerSize', 12); nm{end + 1} = '옅은 색: 실수해'; end
lg = legend(ax, h, nm, 'Location', 'northoutside', 'Orientation', 'horizontal', 'Box', 'off', 'Interpreter', 'none');
lg.TextColor = S.ink; lg.FontName = S.font;
end
