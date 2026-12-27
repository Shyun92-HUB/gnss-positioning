function plot_rtklib_diff(cmp, sets, info, file)
% PLOT_RTKLIB_DIFF  (내 해 − RTKLIB 해) ENU 차이 시계열 (공통 epoch 만).
%
%   plot_rtklib_diff(cmp, sets, info, file)
%   cmp(s) - compare_rtklib 결과 (sets(s) 와 RTKLIB),  sets - 내 해 목록 (색·이름)
% 같은 모델·같은 가중이면 LSQ − RTKLIB 은 cm 이하여야 한다. 차이가 크면 항목별 모델
% (위성시계, TGD, Sagnac, 대류권 매핑, 가중치)을 하나씩 끄고 켜서 원인을 찾는다.
% 패널 제목에 공통·누락 epoch 수를 적는다 (RTKLIB 이 뺀 epoch 를 숨기지 않기 위해).

S = viz_style();
f = figure('Visible', 'off', 'Color', 'w', 'Position', [0 0 1200 760]);
tl = tiledlayout(f, 3, 1, 'TileSpacing', 'compact', 'Padding', 'compact');
lab = {'ΔE [mm]', 'ΔN [mm]', 'ΔU [mm]'};          % 같은 모델이면 mm 이하 → mm 단위로 표시
h = gobjects(numel(sets), 1);
names = cell(numel(sets), 1);
for c = 1:3
    ax = nexttile(tl); hold(ax, 'on'); axs(c) = ax; %#ok<AGROW>
    for s = 1:numel(sets)
        sol = sets(s).sol;
        t = ((sol.week(cmp(s).i_mine) - info.w0) * 604800 + sol.tow(cmp(s).i_mine) - info.tow0) / 3600;
        h(s) = plot(ax, t, 1000 * cmp(s).d_enu(:, c), '-', 'Color', sets(s).color, 'LineWidth', S.line_w);
        names{s} = sprintf('%s − RTKLIB (공통 %d, RTKLIB 누락 %d, 내 누락 %d)', sets(s).name, ...
            cmp(s).n_common, cmp(s).n_rtk_missing, cmp(s).n_mine_missing);
    end
    yline(ax, 0, 'Color', S.axis);
    style_axes(ax, S); ylabel(ax, lab{c}); xlim(ax, [0 24]); xticks(ax, 0:3:24);
    if c < 3, xticklabels(ax, {}); else, xlabel(ax, info.xlabel); end
    if c == 1
        lg = legend(ax, h, names, 'Location', 'northoutside', 'Box', 'off'); lg.TextColor = S.ink;
    end
end
if isfield(info, 'tlim'), set(axs, 'XLim', info.tlim); end
time_axis(axs, info);
title(tl, {info.title, '내 해 − RTKLIB 2.4.3 해 (같은 관측·항법 파일·모델·가중, 공통 epoch)', ...
    'RTKLIB .pos 는 0.1 mm 단위로 반올림되어 ±0.05 mm 계단이 생긴다'}, 'FontName', S.font, ...
    'FontSize', 12, 'Color', S.ink);
exportgraphics(f, file, 'Resolution', S.dpi);
close(f);
end
