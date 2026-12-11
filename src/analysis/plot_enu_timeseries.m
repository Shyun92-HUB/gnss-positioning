function plot_enu_timeseries(sets, ref, info, file)
% PLOT_ENU_TIMESERIES  ENU 오차 시계열(방식별 겹침) + 사용 위성 수.
%
%   plot_enu_timeseries(sets, ref, info, file)
%   sets - 구조체 배열: name, sol, color   (sol 은 run_positioning / read_sol_csv / read_rtklib_pos)
%   ref  - 기준 ECEF 1×3,  info - title, ref_note, w0, tow0 (시간축 원점),  file - 저장 PNG
% 오차 = 추정 위치 − 기준 좌표 를 기준점 국지 ENU 로 회전 (enu_errors).
% 축 범위는 세 성분이 같은 단위로 비교되도록 성분별로 따로 두되 0 선을 표시한다.

S = viz_style();
f = figure('Visible', 'off', 'Color', 'w', 'Position', [0 0 1200 900]);
tl = tiledlayout(f, 4, 1, 'TileSpacing', 'compact', 'Padding', 'compact');
lab = {'East 오차 [m]', 'North 오차 [m]', 'Up 오차 [m]'};
ax = gobjects(4, 1);
for c = 1:3
    ax(c) = nexttile(tl);
    hold(ax(c), 'on');
end
ax(4) = nexttile(tl);
hold(ax(4), 'on');
h = gobjects(numel(sets), 1);
for s = 1:numel(sets)
    sol = sets(s).sol;
    t = hours_of(sol, info);
    enu = enu_errors(sol, ref);
    for c = 1:3
        h(s) = plot(ax(c), t, enu(:, c), '-', 'Color', sets(s).color, 'LineWidth', S.line_w);
    end
    if s == 1        % 위성 수는 같은 관측·마스크라 방식 간 같음 → 첫 방식만 (중성색)
        ns = double(sol.ns); ns(~sol.valid) = NaN;
        stairs(ax(4), t, ns, 'Color', S.ink2, 'LineWidth', S.line_w);
    end
end
for c = 1:4
    style_axes(ax(c), S);
    xlim(ax(c), [0 24]);
    xticks(ax(c), 0:3:24);
    if c < 4
        ylabel(ax(c), lab{c});
        yline(ax(c), 0, 'Color', S.axis, 'LineWidth', 0.8);
        xticklabels(ax(c), {});
    end
end
ylabel(ax(4), sprintf('사용 위성 수 (%s)', sets(1).name));
xlabel(ax(4), info.xlabel);
lg = legend(ax(1), h, {sets.name}, 'Orientation', 'horizontal', 'Location', 'northoutside', 'Box', 'off');
lg.TextColor = S.ink; lg.FontName = S.font;
title(tl, {info.title, ['ENU 오차 시계열 — 기준: ' info.ref_note], ...
    '선이 보이지 않는 방식은 뒤에 그린 선과 해가 거의 같아 가려진 것 (차이는 통계표·RTKLIB 차이 그림 참조)'}, ...
    'FontName', S.font, 'FontSize', 12, 'Color', S.ink);
exportgraphics(f, file, 'Resolution', S.dpi);
close(f);
end

function t = hours_of(sol, info)
t = ((sol.week - info.w0) * 604800 + sol.tow - info.tow0) / 3600;
end
