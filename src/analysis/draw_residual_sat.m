function tl = draw_residual_sat(parent, res, sat, by, sol, info)
% DRAW_RESIDUAL_SAT  위성 하나의 사후 잔차: 고도각에 따라 (draw_sat_elev), 또는 시간에 따라 (아래에 고도각 시계열).
%
%   tl = draw_residual_sat(parent, res, sat, by, sol, info)      % by: 'el' | 'time'
%   res - 잔차 (draw_residuals 참고),  sat - 위성 번호,  sol - 해 (epoch 시각),  info - draw_enu_timeseries 와 같음
% 관측이 끊긴 구간을 선으로 잇지 않도록 점으로 그린다. 이상 위성으로 제외한 epoch 는 평균·RMS 에서 빼고,
%   시간 그림에서는 × 로 표시한다.
S = viz_style();
[s, nm, col] = sys_style(sat, S);
g = find('GEJCR' == s); c = col(g, :);
k = res.sat == sat & isfinite(res.v);
if isfield(res, 'type'), typ = res.type; else, typ = 2 * ones(size(res.v)); end
kinds = intersect([2 1], unique(typ(k)), 'stable');
nk = max(1, numel(kinds));
lab = {'위상', '코드'}; unit = {'mm', 'm'}; scale = [1e3 1]; key = {'res_phase', 'res_code'}; rr = {[], info.opt.rms_code};
bt = strcmp(by, 'time');
el = res.el * 180 / pi;
if bt
    t = ((sol.week - info.w0) * 604800 + sol.tow - info.tow0) / 3600;
    n = numel(kinds) + 1;
    tl = tiledlayout(parent, n, 1, 'TileSpacing', 'compact', 'Padding', 'compact');
    ax = gobjects(n, 1);
else
    tl = tiledlayout(parent, 2, nk, 'TileSpacing', 'compact', 'Padding', 'compact');
end
same = sys_style(res.sat, S) == s;
for j = 1:numel(kinds)
    q = kinds(j);
    m = k & typ == q & ~res.excluded; ex = k & typ == q & res.excluded;
    v = res.v * scale(q);
    yl = sprintf('%s 잔차 [%s]', lab{q}, unit{q});
    if bt
        a = nexttile(tl); hold(a, 'on'); ax(j) = a;
        plot(a, t(res.epoch(m)), v(m), '.', 'Color', c, 'MarkerSize', 6);
        if any(ex)
            hx = plot(a, t(res.epoch(ex)), v(ex), 'x', 'Color', S.ink, 'MarkerSize', 6);
            lg = legend(a, hx, sprintf('제외 %d개', sum(ex)), 'Location', 'northeast', 'Box', 'off');
            lg.TextColor = S.ink; lg.FontName = S.font;
        end
        style_axes(a, S);
        yline(a, 0, 'Color', S.axis, 'LineWidth', 0.8, 'HandleVisibility', 'off');
        ylabel(a, yl);
        set_axis_range(a, 'y', info.opt.(key{q}));
        note_outside(a, v(m | ex));
    else
        a = nexttile(tl, j);
        f = typ == q & ~res.excluded & isfinite(res.v) & same;
        D = struct('el', el(m), 'v', v(m), 'up', elev_trend(res.epoch(m), el(m)), 'color', c, 'name', char(sat_str(sat)), ...
            'el_all', el(f), 'v_all', v(f), 'name_all', [nm{g} ' 전체'], 'stat', 'rms', 'ylabel', yl, ...
            'ylabel2', sprintf('%s RMS [%s]', lab{q}, unit{q}), 'opt', info.opt.(key{q}), 'opt2', rr{q});
        draw_sat_elev(a, nexttile(tl, nk + j), D, S);
    end
    if any(m)
        a.Subtitle.String = sprintf('%d epoch, 평균 %.*f %s, RMS %.*f %s', numel(unique(res.epoch(m))), ...
            q, mean(v(m)), unit{q}, q, sqrt(mean(v(m) .^ 2)), unit{q});
        a.Subtitle.Color = S.ink2; a.Subtitle.FontSize = 9;
        if ~bt && nk > 1 && isa(parent, 'matlab.graphics.layout.TiledChartLayout')          % 두 결과를 나란히: 네 칸이라 두 줄로
            a.Subtitle.String = {sprintf('%d epoch', numel(unique(res.epoch(m)))), sprintf('평균 %.*f, RMS %.*f %s', q, mean(v(m)), q, sqrt(mean(v(m) .^ 2)), unit{q})}; a.Subtitle.FontSize = 8;
        end
    end
end
if bt
    ax(n) = nexttile(tl);
    draw_elev_time(ax(1:n), t(res.epoch(k)), el(k), info, S);
    subtitle(ax(n), mark_slips(ax, res, sat, sol, info, S), 'FontName', S.font, 'FontSize', 9, 'Color', S.ink2);
elseif any(k & res.excluded)
    xlabel(tl, sprintf('이상 위성으로 제외한 잔차 %d개는 그리지 않음', sum(k & res.excluded)), 'FontName', S.font, 'FontSize', 9, 'Color', S.ink2);
end
end
