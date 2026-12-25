function tl = draw_residuals(parent, res, opt, by, sol, info)
% DRAW_RESIDUALS  위성별 사후 잔차: (위) 고도각 또는 시간에 따른 잔차, (아래) 위성별 RMS.
%
%   tl = draw_residuals(parent, res, opt)                      % 가로축 고도각
%   tl = draw_residuals(parent, res, opt, 'time', sol, info)   % 가로축 시간 (sol: epoch 시각, info: draw_enu_timeseries 와 같음)
%   res - run_positioning 의 잔차 (el [rad], v [m], sat, excluded, RTK·PPP 는 type: 1 위상, 2 코드),  opt - plot_opts
% 코드(m)와 위상(mm)은 크기가 100배쯤 달라 열을 나눠 그린다. RTK 의 잔차는 이중차분이라 기준 위성이 아닌 쪽 위성에 적는다.
% FDE 로 제외한 위성은 해에 쓰지 않았으므로 그리지 않고 개수만 적는다.
S = viz_style();
bt = nargin > 3 && strcmp(by, 'time');
if bt
    t = ((sol.week - info.w0) * 604800 + sol.tow - info.tow0) / 3600;
    x = t(res.epoch);
else
    x = res.el * 180 / pi;
end
[s, nm, col] = sys_style(res.sat, S);
use = ~res.excluded & isfinite(res.v);
if isfield(res, 'type'), typ = res.type; else, typ = 2 * ones(size(res.v)); end
kinds = intersect([2 1], unique(typ(use)), 'stable');
lab = {'위상', '코드'}; unit = {'mm', 'm'}; scale = [1e3 1]; key = {'res_phase', 'res_code'};
rr = {[], opt.rms_code};
nk = max(1, numel(kinds));
tl = tiledlayout(parent, 2, nk, 'TileSpacing', 'compact', 'Padding', 'compact');
SYS = 'GEJCR';
for j = 1:numel(kinds)
    q = kinds(j);
    ax = nexttile(tl, j); hold(ax, 'on');
    h = gobjects(0); ln = {};
    for g = 1:5
        k = use & typ == q & s == SYS(g);
        if ~any(k), continue; end
        h(end + 1) = scatter(ax, x(k), res.v(k) * scale(q), 5, col(g, :), 'filled', 'MarkerFaceAlpha', 0.25); %#ok<AGROW>
        ln{end + 1} = nm{g}; %#ok<AGROW>
    end
    style_axes(ax, S);
    yline(ax, 0, 'Color', S.axis, 'LineWidth', 0.8);
    if bt
        if isfield(info, 'tlim'), xlim(ax, info.tlim); end
        set_axis_range(ax, 'x', opt.time); xlabel(ax, info.xlabel);
    else
        xlim(ax, [0 90]); xticks(ax, 0:15:90); xlabel(ax, '고도각 [°]');
    end
    ylabel(ax, sprintf('%s 잔차 [%s]', lab{q}, unit{q}));
    set_axis_range(ax, 'y', opt.(key{q}));
    note_outside(ax, res.v(use & typ == q) * scale(q));
    if numel(h) > 1
        lg = legend(ax, h, ln, 'Orientation', 'horizontal', 'Location', 'northeast', 'Box', 'off');
        if isa(parent, 'matlab.graphics.layout.TiledChartLayout'), lg.Orientation = 'vertical'; end      % 두 결과를 나란히: 폭이 좁다
        lg.TextColor = S.ink; lg.FontName = S.font;
    end

    ax = nexttile(tl, nk + j); hold(ax, 'on');
    k = use & typ == q;
    [u, ~, iu] = unique(res.sat(k));                          % 번호 순 = G, R, E, C, J 순
    rms = sqrt(accumarray(iu, res.v(k) .^ 2) ./ accumarray(iu, 1)) * scale(q);
    su = sys_style(u, S);
    for g = 1:5
        m = find(su == SYS(g));
        if ~isempty(m), bar(ax, m, rms(m), 0.7, 'FaceColor', col(g, :), 'EdgeColor', 'none'); end
    end
    style_axes(ax, S);
    ax.XGrid = 'off';
    sat_ticks(ax, u);
    ylabel(ax, sprintf('%s RMS [%s]', lab{q}, unit{q}));
    set_axis_range(ax, 'y', rr{q}); note_outside(ax, rms);
end
if any(res.excluded)
    xlabel(tl, sprintf('이상 위성으로 제외한 잔차 %d개는 그리지 않음', sum(res.excluded)), 'FontName', S.font, 'FontSize', 9, 'Color', S.ink2);
end
end
