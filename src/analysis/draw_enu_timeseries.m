function tl = draw_enu_timeseries(parent, sets, ref, info)
% DRAW_ENU_TIMESERIES  ENU 오차, 사용 위성 수(N_sat), DOP 시계열을 parent (figure, uipanel 등) 안에 그린다.
%
%   tl = draw_enu_timeseries(parent, sets, ref, info)
%   sets - 구조체 배열: name, sol, color,  ref - 기준 ECEF 1×3
%   info - w0, tow0 (시간축 원점), xlabel,  (선택) tlim - 시간축 범위 [h], 기본 [0 24],  (선택) opt - plot_opts
%   출력: tl - tiledlayout (제목 추가, exportgraphics 용)
% 파일로 저장하는 plot_enu_timeseries 와 GUI 화면이 같은 그림을 쓰도록 그리는 부분만 떼어 냈다.

S = viz_style();
if isfield(info, 'opt'), opt = info.opt; else, opt = plot_opts(); end
S.line_w = S.line_w * opt.line_width;
tl = tiledlayout(parent, 5, 1, 'TileSpacing', 'compact', 'Padding', 'compact');
lab = {'E [m]', 'N [m]', 'U [m]', 'N_{sat}', 'DOP'};
ax = gobjects(5, 1);
for c = 1:5
    ax(c) = nexttile(tl);
    hold(ax(c), 'on');
end
h = gobjects(numel(sets), 1); hr = [];
for s = 1:numel(sets)
    sol = sets(s).sol;
    t = ((sol.week - info.w0) * 604800 + sol.tow - info.tow0) / 3600;
    enu = enu_errors(sol, ref);
    for c = 1:3
        h(s) = plot(ax(c), t, enu(:, c), '-', 'Color', sets(s).color, 'LineWidth', S.line_w);
        [fx, rtk] = fix_split(sol);
        if rtk && isscalar(sets)                           % RTK: 전체는 옅게, 고정해는 그 위에 진하게
            h(s).Color = pale_color(sets(s).color); y = enu(:, c); y(~fx) = NaN;
            hr = [plot(ax(c), t, y, '.-', 'Color', sets(s).color, 'LineWidth', S.line_w, 'MarkerSize', 4), h(s)];
        end
    end
    if s == 1        % 위성 수와 DOP 는 같은 관측·마스크라 방식 간 같음 → 첫 방식만 (방식 색과 겹치지 않는 색)
        ns = double(sol.ns); ns(~sol.valid) = NaN;
        stairs(ax(4), t, ns, 'Color', S.ink2, 'LineWidth', S.line_w);
        dop = sol.dop; dop(~sol.valid, :) = NaN;          % 열: GDOP, PDOP, HDOP, VDOP
        id = find(ismember('GPHV', opt.dop_lines));
        dcol = S.series([8 5 6 7], :);
        hd = gobjects(numel(id), 1);
        for c = 1:numel(id)
            hd(c) = plot(ax(5), t, dop(:, id(c)), '-', 'Color', dcol(id(c), :), 'LineWidth', S.line_w);
        end
    end
end
for c = 1:5
    style_axes(ax(c), S);
    if isfield(info, 'tlim')
        xlim(ax(c), info.tlim);
    else
        xlim(ax(c), [0 24]);
        xticks(ax(c), 0:3:24);
    end
    ylabel(ax(c), lab{c});
    if c < 4, yline(ax(c), 0, 'Color', S.axis, 'LineWidth', 0.8); end
    if c < 5, xticklabels(ax(c), {}); end
end
linkaxes(ax, 'x');
xlabel(ax(5), info.xlabel);
dmax = max(sets(1).sol.dop(sets(1).sol.valid, id), [], 'all');
if ~isempty(dmax) && isfinite(dmax), ylim(ax(5), [0, 1.45 * dmax]); end      % 위쪽에 범례 자리를 남긴다
if ~isempty(id)
    nm = {'GDOP', 'PDOP', 'HDOP', 'VDOP'};
    lg = legend(ax(5), hd, nm(id), 'Orientation', 'horizontal', 'Location', 'northeast', 'Box', 'off');
    lg.TextColor = S.ink; lg.FontName = S.font;
end
key = {'e', 'n', 'u', 'nsat', 'dop'};
ppp = isscalar(sets) && isfield(sol, 'zwd'); if ppp, late = after_1h(sol); end      % PPP: 수렴 전의 큰 오차가 아니라 수렴 뒤에 맞춘 범위
for c = 1:5
    if c < 4 && ~isempty(hr) && isempty(opt.(key{c})), robust_range(ax(c), enu(:, c)); end
    if c < 4 && ppp && isempty(opt.(key{c})), robust_range(ax(c), enu(:, c), enu(late, c)); end
    set_axis_range(ax(c), 'y', opt.(key{c}));
end
if ~isempty(hr)
    lg = legend(ax(1), hr, {'고정해', '실수해'}, 'Orientation', 'horizontal', 'Location', 'northoutside', 'Box', 'off');
    lg.TextColor = S.ink; lg.FontName = S.font;
end
set_axis_range(ax(1), 'x', opt.time);                      % x 축은 묶여 있어 하나만 바꾸면 된다
if numel(sets) > 1          % 방식이 하나면 제목으로 충분하다
    lg = legend(ax(1), h, {sets.name}, 'Orientation', 'horizontal', 'Location', 'northoutside', 'Box', 'off');
    lg.TextColor = S.ink; lg.FontName = S.font;
end
end
