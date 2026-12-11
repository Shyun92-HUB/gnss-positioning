function R = plot_horiz_scatter(sets, ref, info, file)
% PLOT_HORIZ_SCATTER  수평 오차 산점도 + 추정 공분산 기반 95% 오차타원 (방식별 작은 그림).
%
%   R = plot_horiz_scatter(sets, ref, info, file)
%   그리는 것 (방식마다 한 패널, 같은 축 범위):
%     점        epoch 별 수평 오차 (E, N)
%     실선 타원 필터가 "말하는" 95% 영역: 평균 수평 공분산 P̄_h 로 그린 원점 중심 타원
%               (eᵀ P̄_h⁻¹ e ≤ χ²(0.95, 2) = 5.99)
%     점선 타원 실제 오차의 95% 영역: 표본 평균·표본 공분산으로 그린 타원 (경험값)
%   출력 R(s).inside = epoch 별 공분산으로 본 "예측 95% 타원 안" 비율
%              (eₖᵀ P_h,k⁻¹ eₖ ≤ 5.99 인 epoch 비율, 모델이 맞으면 ≈ 95%)
% 해석: 실선이 점선보다 훨씬 크면 공분산 과대평가(보수적), 작으면 과소평가(과신).
%   점구름 중심이 원점에서 벗어나 있으면 편향(기준좌표 오차 또는 천천히 변하는 오차).

S = viz_style();
ns = numel(sets);
f = figure('Visible', 'off', 'Color', 'w', 'Position', [0 0 420 * ns 520]);
tl = tiledlayout(f, 1, ns, 'TileSpacing', 'compact', 'Padding', 'compact');
k2 = chi2_inv(0.95, 2);
E = cell(ns, 1); PE = cell(ns, 1);
for s = 1:ns
    [E{s}, PE{s}] = enu_errors(sets(s).sol, ref);
end
R = struct('name', {}, 'inside', {}, 'pred_axes', {}, 'emp_axes', {});
for s = 1:ns
    ax = nexttile(tl);
    hold(ax, 'on');
    e = E{s}(:, 1:2);
    ok = all(isfinite(e), 2) & all(isfinite(reshape(PE{s}(:, 1:2, 1:2), [], 4)), 2);
    e = e(ok, :);
    Ph = PE{s}(ok, 1:2, 1:2);
    scatter(ax, e(:, 1), e(:, 2), 6, sets(s).color, 'filled', 'MarkerFaceAlpha', 0.25, 'MarkerEdgeColor', 'none');
    Pm = squeeze(mean(Ph, 1));
    xy = error_ellipse(Pm, 0.95, 200);
    h1 = plot(ax, xy(:, 1), xy(:, 2), '-', 'Color', S.ink, 'LineWidth', 1.4);
    mu = mean(e, 1);
    xy2 = error_ellipse(cov(e), 0.95, 200) + mu;
    h2 = plot(ax, xy2(:, 1), xy2(:, 2), '--', 'Color', S.ink, 'LineWidth', 1.2);
    plot(ax, 0, 0, '+', 'Color', S.ink, 'MarkerSize', 10, 'LineWidth', 1.2);
    d2 = zeros(size(e, 1), 1);
    for k = 1:size(e, 1)
        d2(k) = e(k, :) / reshape(Ph(k, :, :), 2, 2) * e(k, :)';
    end
    inside = mean(d2 <= k2);
    R(s).name = sets(s).name; R(s).inside = inside;
    R(s).pred_axes = sqrt(k2 * sort(eig(Pm), 'descend'))';
    R(s).emp_axes = sqrt(k2 * sort(eig(cov(e)), 'descend'))';
    % 패널마다 축 범위: 점(99.5%)과 두 타원이 모두 보이도록 (예측 타원이 수 배 클 수 있음)
    lim = max([pctl(max(abs(e), [], 2), 99.5), max(abs(xy(:))), max(abs(xy2(:)))]);
    lim = ceil(lim * 1.1 * 2) / 2;
    style_axes(ax, S);
    axis(ax, 'equal'); xlim(ax, [-lim lim]); ylim(ax, [-lim lim]);
    xlabel(ax, 'East 오차 [m]');
    if s == 1, ylabel(ax, 'North 오차 [m]'); end
    title(ax, sets(s).name, 'Color', sets(s).color);
    subtitle(ax, {sprintf('95%% 타원 장/단반경: 예측 %.2f/%.2f m, 실제 %.2f/%.2f m', R(s).pred_axes, R(s).emp_axes), ...
        sprintf('예측 타원 안 epoch %.1f%% (모델 일치 시 95%%)', 100 * inside)}, ...
        'FontName', S.font, 'FontSize', 8.5, 'Color', S.ink2);
    if s == ns
        lg = legend(ax, [h1 h2], {'추정 공분산 95% 타원(평균 P)', '실제 오차 95% 타원(표본)'}, ...
            'Location', 'southeast', 'Box', 'off', 'FontSize', 8.5);
        lg.TextColor = S.ink;
    end
end
title(tl, {info.title, ['수평 오차와 95% 오차타원 — 기준: ' info.ref_note]}, 'FontName', S.font, 'FontSize', 12, 'Color', S.ink);
exportgraphics(f, file, 'Resolution', S.dpi);
close(f);
end
