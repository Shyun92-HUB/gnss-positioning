function [tl, R] = draw_horiz_scatter(parent, sets, ref, opt)
% DRAW_HORIZ_SCATTER  수평 오차 산점도와 95% 오차타원을 parent (figure, uipanel 등) 안에 그린다.
%
%   [tl, R] = draw_horiz_scatter(parent, sets, ref, opt)
%   opt - plot_opts (생략 시 기본값). 그리는 내용과 R 의 뜻은 plot_horiz_scatter 참고
if nargin < 4, opt = plot_opts(); end
S = viz_style();
ns = numel(sets);
tl = tiledlayout(parent, 1, ns, 'TileSpacing', 'compact', 'Padding', 'compact');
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
    [fx, rtk] = fix_split(sets(s).sol); fx = fx(ok); hr = gobjects(1, 0);
    if rtk && ns == 1                                        % RTK: 실수해를 옅게 먼저, 고정해를 진하게 그 위에
        scatter(ax, e(~fx, 1), e(~fx, 2), 8, pale_color(sets(s).color), 'filled', 'MarkerFaceAlpha', 0.6);
        scatter(ax, e(fx, 1), e(fx, 2), 8, sets(s).color, 'filled', 'MarkerFaceAlpha', 0.5);
        hr = [plot(ax, NaN, NaN, '.', 'Color', sets(s).color, 'MarkerSize', 14), plot(ax, NaN, NaN, '.', 'Color', pale_color(sets(s).color), 'MarkerSize', 14)];
    else
        scatter(ax, e(:, 1), e(:, 2), 6, sets(s).color, 'filled', 'MarkerFaceAlpha', 0.25, 'MarkerEdgeColor', 'none');
    end
    Pm = squeeze(mean(Ph, 1));
    if size(e, 1) < 3, style_axes(ax, S); title(ax, '표본이 3개보다 적어 그리지 않음'); continue; end
    xy = error_ellipse(Pm, 0.95, 200);
    h1 = plot(ax, xy(:, 1), xy(:, 2), '-', 'Color', S.ink, 'LineWidth', 1.4);
    mu = mean(e, 1);
    xy2 = error_ellipse(cov(e), 0.95, 200) + mu;
    h2 = plot(ax, xy2(:, 1), xy2(:, 2), '--', 'Color', S.ink, 'LineWidth', 1.2);
    set([h1 h2], 'Visible', opt.ellipse);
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
    lim = max(pctl(max(abs(e), [], 2), 99.5), 1e-4);
    if opt.ellipse, lim = max([lim, max(abs(xy(:))), max(abs(xy2(:)))]); end
    step = 10 ^ floor(log10(lim)) / 2;                       % SPP(m)부터 RTK(mm)까지 알맞은 단위로 올림
    lim = ceil(lim * 1.1 / step) * step;
    style_axes(ax, S);
    axis(ax, 'equal'); xlim(ax, [-lim lim]); ylim(ax, [-lim lim]);
    set_axis_range(ax, 'x', opt.scatter); set_axis_range(ax, 'y', opt.scatter);
    xlabel(ax, 'E [m]');
    if s == 1, ylabel(ax, 'N [m]'); end
    if ns > 1, title(ax, sets(s).name, 'Color', sets(s).color); end
    nd = 2 + (lim < 1);                                      % 자릿수: 1 m 보다 작으면 mm 까지
    subtitle(ax, {sprintf('95%% 타원 장/단반경: 예측 %.*f/%.*f m, 실제 %.*f/%.*f m', reshape([nd * ones(1, 4); R(s).pred_axes, R(s).emp_axes], 1, [])), ...
        sprintf('예측 타원 안 epoch %.1f%% (모델 일치 시 95%%)', 100 * inside)}, ...
        'FontName', S.font, 'FontSize', 8.5, 'Color', S.ink2);
    if ~isempty(hr) && ~opt.ellipse
        lg = legend(ax, hr, {'고정해', '실수해'}, 'Location', 'southoutside', 'Orientation', 'horizontal', 'Box', 'off'); lg.TextColor = S.ink;
    end
    if s == ns && opt.ellipse
        loc = 'southeast'; if ns == 1, loc = 'southoutside'; end
        nm = {'추정 공분산 95% 타원(평균 P)', '실제 오차 95% 타원(표본)', '고정해', '실수해'};
        lg = legend(ax, [h1 h2 hr], nm(1:2 + numel(hr)), ...
            'Location', loc, 'Box', 'off', 'FontSize', 8.5);
        lg.TextColor = S.ink;
    end
end
end
