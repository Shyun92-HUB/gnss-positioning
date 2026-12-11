function T = plot_error_hist(sets, ref, info, file)
% PLOT_ERROR_HIST  E/N/U 오차 히스토그램(방식별 겹침, 계단선)과 통계표.
%
%   T = plot_error_hist(sets, ref, info, file)
%   출력 T: 통계표 행 (set, comp, n, mean, std, rms, p95, max) — cell 배열, 각 행 1개
% 히스토그램은 확률밀도로 정규화(면적 = 1)해서 유효 epoch 수가 다른 방식끼리도 겹쳐 비교한다.
% 계단선(stairs)으로 그려 겹친 분포가 서로를 가리지 않게 한다.
% 각 패널 아래에 그 성분의 RMS / 95% 값을 방식 이름과 함께 텍스트로 적는다(색만으로 구분하지 않음).

S = viz_style();
f = figure('Visible', 'off', 'Color', 'w', 'Position', [0 0 1200 520]);
tl = tiledlayout(f, 1, 3, 'TileSpacing', 'compact', 'Padding', 'compact');
comp = {'E', 'N', 'U'};
T = {};
stats = cell(numel(sets), 1);
enus = cell(numel(sets), 1);
for s = 1:numel(sets)
    enus{s} = enu_errors(sets(s).sol, ref);
    stats{s} = error_stats(enus{s});
    for c = {'E', 'N', 'U', 'H', 'D3'}
        q = stats{s}.(c{1});
        T(end + 1, :) = {sets(s).name, c{1}, stats{s}.n, q.mean, q.std, q.rms, q.p95, q.max}; %#ok<AGROW>
    end
end
for c = 1:3
    ax = nexttile(tl);
    hold(ax, 'on');
    h = gobjects(numel(sets), 1);
    allv = cell2mat(cellfun(@(e) e(:, c), enus, 'UniformOutput', false));
    lim = [floor(pctl(allv(isfinite(allv)), 0.2)), ceil(pctl(allv(isfinite(allv)), 99.8))];
    edges = lim(1):0.2:lim(2);
    txt = {};
    for s = 1:numel(sets)
        e = enus{s}(:, c);
        h(s) = histogram(ax, e(isfinite(e)), edges, 'Normalization', 'pdf', 'DisplayStyle', 'stairs', ...
            'EdgeColor', sets(s).color, 'LineWidth', 1.4);
        q = stats{s}.(comp{c});
        txt{end + 1} = sprintf('%s: 평균 %+.2f, RMS %.2f, 95%% %.2f m', sets(s).name, q.mean, q.rms, q.p95); %#ok<AGROW>
    end
    xline(ax, 0, 'Color', S.axis, 'LineWidth', 0.8);
    style_axes(ax, S);
    xlabel(ax, sprintf('%s 오차 [m]', comp{c}));
    if c == 1, ylabel(ax, '확률밀도 [1/m]'); end
    title(ax, comp{c});
    text(ax, 0.02, -0.2, txt, 'Units', 'normalized', 'VerticalAlignment', 'top', ...
        'FontName', S.font, 'FontSize', 8.5, 'Color', S.ink2, 'Interpreter', 'none');
    if c == 1
        lg = legend(ax, h, {sets.name}, 'Location', 'northwest', 'Box', 'off');
        lg.TextColor = S.ink;
    end
end
title(tl, {info.title, ['ENU 오차 분포 — 기준: ' info.ref_note]}, 'FontName', S.font, 'FontSize', 12, 'Color', S.ink);
f.Position(4) = 600;
exportgraphics(f, file, 'Resolution', S.dpi);
close(f);
end
