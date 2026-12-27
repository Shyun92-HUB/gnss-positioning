function R = plot_consistency(sets, ref, info, file)
% PLOT_CONSISTENCY  필터 일관성: NEES(위)와 정규화 NIS(아래) 시계열 + 카이제곱 95% 경계.
%
%   R = plot_consistency(sets, ref, info, file)     % sets: 내 해만 (NIS 가 있는 것)
%
% NEES (위치, 자유도 3):  ε = eᵀ P⁻¹ e,  e = 추정 − 기준.  95% 경계 [χ²(0.025,3), χ²(0.975,3)] = [0.22, 9.35]
% 정규화 NIS:
%   EKF  νᵀ S⁻¹ ν / m            (ν: 사전 혁신, m: 사용 위성 수)
%   LSQ  vᵀ W v / (m − 4)        (사후 잔차; LSQ 에서 NIS 에 대응하는 양)
%   경계는 epoch 마다 자유도가 달라서, 그 방식의 자유도 중앙값 d 로 [χ²(0.025,d)/d, χ²(0.975,d)/d] 를 그린다.
% 점 = epoch 값, 선 = 1시간 이동평균. y 축은 로그 (값이 수십 배 벌어지므로).
% 해석: 모델(Q, R)이 맞으면 값의 약 95% 가 경계 안, 평균 ≈ 기대값(NEES 3, NIS/m 1).
%   NEES ≫ 3  → 필터가 과신 (P 가 실제 오차보다 작음),  NIS/m ≪ 1 → R(측정 분산)이 과대.
%   실데이터의 SPP 오차는 시간상관 편향이라 경계를 벗어나는 것이 "정상" 관찰이다.

S = viz_style();
ns = numel(sets);
f = figure('Visible', 'off', 'Color', 'w', 'Position', [0 0 420 * ns 720]);
tl = tiledlayout(f, 2, ns, 'TileSpacing', 'compact', 'Padding', 'compact');
lo3 = chi2_inv(0.025, 3); hi3 = chi2_inv(0.975, 3);
R = struct('name', {}, 'nees_mean', {}, 'nees_in', {}, 'nis_mean', {}, 'nis_in', {}, 'nis_label', {});
W = 120;                                            % 1시간 (30 s 간격)
top = gobjects(ns, 1); bot = gobjects(ns, 1);
for s = 1:ns
    sol = sets(s).sol;
    t = ((sol.week - info.w0) * 604800 + sol.tow - info.tow0) / 3600;
    [~, ~, nees] = enu_errors(sol, ref);
    if isfield(sol, 'nis') && any(isfinite(sol.nis))
        q = sol.nis ./ sol.nis_dof; d = sol.nis_dof; lab = 'NIS / m  (EKF 사전 혁신)';
        x = sol.nis;
    else
        q = sol.ssr ./ sol.dof; d = sol.dof; lab = 'vᵀWv / (m−4)  (LSQ 사후 잔차)';
        x = sol.ssr;
    end
    q(~sol.valid | d <= 0) = NaN;
    ok = isfinite(q);
    inq = x(ok) > chi2_inv(0.025, d(ok)) & x(ok) < chi2_inv(0.975, d(ok));
    dm = median(d(ok));

    top(s) = nexttile(tl, s); ax = top(s); hold(ax, 'on');
    scatter(ax, t, nees, 4, sets(s).color, 'filled', 'MarkerFaceAlpha', 0.25, 'MarkerEdgeColor', 'none');
    plot(ax, t, movmean(nees, W, 'omitnan'), '-', 'Color', sets(s).color * 0.7, 'LineWidth', 1.6);
    yline(ax, [lo3 hi3], '--', 'Color', S.bound, 'LineWidth', 0.9);
    yline(ax, 3, ':', 'Color', S.bound, 'LineWidth', 0.9);
    set(ax, 'YScale', 'log');
    style_axes(ax, S);
    title(ax, sets(s).name, 'Color', sets(s).color);
    if s == 1, ylabel(ax, '위치 NEES (자유도 3)'); end
    vin = mean(nees(isfinite(nees)) > lo3 & nees(isfinite(nees)) < hi3);
    text(ax, 0.02, 0.03, sprintf('평균 %.2f (기대 3), 경계 안 %.1f%%', mean(nees, 'omitnan'), 100 * vin), ...
        'Units', 'normalized', 'VerticalAlignment', 'bottom', 'FontName', S.font, 'FontSize', 8.5, ...
        'Color', S.ink, 'BackgroundColor', 'w');
    xlim(ax, [0 24]); xticks(ax, 0:6:24);

    bot(s) = nexttile(tl, ns + s); ax = bot(s); hold(ax, 'on');
    scatter(ax, t, q, 4, sets(s).color, 'filled', 'MarkerFaceAlpha', 0.25, 'MarkerEdgeColor', 'none');
    plot(ax, t, movmean(q, W, 'omitnan'), '-', 'Color', sets(s).color * 0.7, 'LineWidth', 1.6);
    yline(ax, [chi2_inv(0.025, dm) chi2_inv(0.975, dm)] / dm, '--', 'Color', S.bound, 'LineWidth', 0.9);
    yline(ax, 1, ':', 'Color', S.bound, 'LineWidth', 0.9);
    set(ax, 'YScale', 'log');
    style_axes(ax, S);
    ylabel(ax, lab);
    xlabel(ax, info.xlabel);
    text(ax, 0.02, 0.97, sprintf('Σ/Σ자유도 %.3f (기대 1), 경계 안 %.1f%%  [점선: 자유도 %d 기준]', ...
        sum(x(ok)) / sum(d(ok)), 100 * mean(inq), dm), ...
        'Units', 'normalized', 'VerticalAlignment', 'top', 'FontName', S.font, 'FontSize', 8.5, 'Color', S.ink);
    xlim(ax, [0 24]); xticks(ax, 0:6:24);

    time_axis([top(s) bot(s)], info);

    R(s).name = sets(s).name; R(s).nees_mean = mean(nees, 'omitnan'); R(s).nees_in = vin;
    R(s).nis_mean = sum(x(ok)) / sum(d(ok)); R(s).nis_in = mean(inq); R(s).nis_label = lab;
end
linkaxes(top, 'y'); linkaxes(bot, 'y');
yl = [top.YLim]; ylim(top(1), [max(1e-3, min(yl)) max(yl)]);
title(tl, {info.title, '필터 일관성 — NEES·NIS 와 χ² 95% 경계 (점선), 1시간 이동평균 (실선)', ...
    ['NEES 기준: ' info.ref_note]}, 'FontName', S.font, 'FontSize', 12, 'Color', S.ink);
exportgraphics(f, file, 'Resolution', S.dpi);
close(f);
end
