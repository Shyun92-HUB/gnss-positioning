function [tl, sk] = draw_skyplot(parent, res, sol, mask_deg)
% DRAW_SKYPLOT  위성 배치도 틀: 방위각(북 = 위, 시계 방향)과 고도각(중심 90°, 바깥 0°).
%
%   [tl, sk] = draw_skyplot(parent, res, sol, mask_deg)
%   res - 잔차 (epoch, sat, az, el [rad], excluded): 측위에 쓴 위성만 들어 있다,  mask_deg - 고도각 마스크 (점선)
%   sk  - 시각을 옮길 때 update_skyplot 에 넘기는 자료:
%         az, r (epoch × 위성, 관측이 없으면 NaN, r = 90° − 고도각), ex (제외 여부), 그림 핸들
% 설계 이유: 하루 자취를 겹쳐 그리면 "그때 어디에 있었는지" 가 보이지 않는다. 자취는 옅게 깔고, 위성의 위치와
%   이름은 고른 시각의 것만 그린다. 핸들을 다시 쓰고 좌표만 바꾸므로 재생이 끊기지 않는다.
S = viz_style();
tl = tiledlayout(parent, 1, 1, 'Padding', 'compact');
ax = polaraxes(tl);
hold(ax, 'on');
ne = numel(sol.tow);
ok = isfinite(res.az) & isfinite(res.el);
[u, ~, iu] = unique(res.sat(ok));
nu = numel(u);
ii = sub2ind([ne nu], res.epoch(ok), iu);
sk.az = nan(ne, nu); sk.r = nan(ne, nu); sk.ex = false(ne, nu);
sk.az(ii) = res.az(ok); sk.r(ii) = 90 - res.el(ok) * 180 / pi; sk.ex(ii) = res.excluded(ok);
sk.sat = u; sk.week = sol.week; sk.tow = sol.tow; sk.ns = sol.ns; sk.pdop = sol.dop(:, 2); sk.valid = sol.valid; sk.S = S;
[sc, nm, col] = sys_style(u, S);
sk.trail = gobjects(nu, 1); sk.txt = gobjects(nu, 1); sk.dot = gobjects(1, 5);
sk.g = zeros(nu, 1);
for k = 1:nu
    sk.g(k) = find('GEJCR' == sc(k));
    c = 0.4 * col(sk.g(k), :) + 0.6;                          % 옅은 자취
    sk.trail(k) = polarplot(ax, sk.az(:, k), sk.r(:, k), '-', 'Color', c, 'LineWidth', S.line_w);
end
if mask_deg > 0
    polarplot(ax, linspace(0, 2 * pi, 181), (90 - mask_deg) * ones(1, 181), '--', 'Color', S.ink2, 'LineWidth', 0.8);
end
for g = unique(sk.g)'
    sk.dot(g) = polarplot(ax, NaN, NaN, 'o', 'MarkerSize', 9, 'MarkerFaceColor', col(g, :), 'MarkerEdgeColor', 'w');
end
sk.cross = polarplot(ax, NaN, NaN, 'x', 'MarkerSize', 10, 'LineWidth', 1.5, 'Color', S.ink);
for k = 1:nu
    sk.txt(k) = text(ax, 0, 0, ['  ' char(sat_str(u(k)))], 'FontSize', 9, 'FontName', S.font, 'Color', S.ink, 'Visible', 'off');
end
set(ax, 'ThetaZeroLocation', 'top', 'ThetaDir', 'clockwise', 'RLim', [0 90], 'RTick', [0 30 60 90], ...
    'RTickLabel', {'90°', '60°', '30°', '0°'}, 'ThetaTick', 0:30:330, 'FontName', S.font, 'FontSize', S.font_size, ...
    'GridColor', S.grid, 'GridAlpha', 1, 'RColor', S.ink2, 'ThetaColor', S.ink2);
ax.ThetaTickLabel([1 4 7 10]) = {'N', 'E', 'S', 'W'};
g = find(isgraphics(sk.dot));
h = sk.dot(g); n = nm(g);
if any(sk.ex(:)), h(end + 1) = sk.cross; n{end + 1} = '제외한 위성'; end
if numel(h) > 1
    lg = legend(ax, h, n, 'Location', 'eastoutside', 'Box', 'off');
    if isa(parent, 'matlab.graphics.layout.TiledChartLayout'), set(lg, 'Location', 'southoutside', 'Orientation', 'horizontal'); end      % 두 결과를 나란히
    lg.TextColor = S.ink; lg.FontName = S.font;
end
sk.sub = subtitle(tl, ' ', 'FontName', S.font, 'FontSize', 10, 'Color', S.ink2);
end
