function tl = draw_ambiguity(parent, sets, opt)
% DRAW_AMBIGUITY  RTK 의 미지정수 결정 과정: ratio, 고정 대상과 고정한 개수, 재시작한 개수의 누적 시계열.
%
%   tl = draw_ambiguity(parent, sets, opt)
%   sets - 구조체 배열(1개 또는 2개): name, sol (run_rtk 의 해), color, info (w0, tow0, xlabel, tlim), thres (rtk.ar_ratio)
%   opt  - plot_opts
% ratio = 둘째 후보의 잔차 제곱합 / 첫째 후보의 잔차 제곱합. 임계값 이상이고 고정해 잔차 검사도 통과해야 고정해가 된다.
%   그래서 임계값 위에도 실수해(옅은 점)가 있을 수 있다. 값의 폭이 넓어 로그 축으로 그린다.
% 재시작 (누적이라 두 결과를 겹쳐도 가려지지 않고, 기울기가 급한 때가 자주 재시작한 때다): 사이클 슬립, 신호 끊김, 이상 위성 제거 때문에 다시 추정하기 시작한 미지정수.
S = viz_style();
tl = tiledlayout(parent, 3, 1, 'TileSpacing', 'compact', 'Padding', 'compact');
ax = gobjects(3, 1); for c = 1:3, ax(c) = nexttile(tl); hold(ax(c), 'on'); end
n = numel(sets); hf = gobjects(1, n); rmax = 10; tr = [Inf -Inf]; sub = cell(1, n);
lw = S.line_w * opt.line_width;
for k = 1:n
    s = sets(k).sol; q = sets(k).info; col = sets(k).color; pl = pale_color(col);
    t = ((s.week - q.w0) * 604800 + s.tow - q.tow0) / 3600; tr = [min(tr(1), t(1)), max(tr(2), t(end))];
    fx = fix_split(s); r = s.ratio;
    plot(ax(1), t(~fx), r(~fx), '.', 'Color', pl, 'MarkerSize', 5);
    plot(ax(1), t(fx), r(fx), '.', 'Color', col, 'MarkerSize', 5);
    hf(k) = plot(ax(1), NaN, NaN, '.', 'Color', col, 'MarkerSize', 14);        % 범례용 큰 점
    if any(isfinite(r)), rmax = max(rmax, 1.5 * pctl(r(isfinite(r)), 99.5)); end
    nf = double(s.nfix); nf(~fx) = NaN;
    if n == 1, hb = stairs(ax(2), t, double(s.nb), 'Color', pl, 'LineWidth', lw); end
    plot(ax(2), t, nf, '.', 'Color', col, 'MarkerSize', 5);
    stairs(ax(3), t, cumsum(double(s.n_reset)), 'Color', col, 'LineWidth', 1.5 * lw);
    sub{k} = sprintf('재시작 합계 %d개 (%d epoch)', sum(s.n_reset), sum(s.n_reset > 0));
    if n > 1, sub{k} = [sets(k).name '  ' sub{k}]; end
end
th = unique([sets.thres]); ht = gobjects(1, 0); nt = {};
for c = 1:numel(th)
    q = S.ink2; if ~isscalar(th), q = sets(find([sets.thres] == th(c), 1)).color; end
    yline(ax(1), th(c), '--', 'Color', q, 'LineWidth', 1.2);
    ht(c) = plot(ax(1), NaN, NaN, '--', 'Color', q, 'LineWidth', 1.2); nt{c} = sprintf('임계값 %g', th(c)); %#ok<AGROW>
end
lab = {'ratio', '미지정수 [개]', '누적 재시작 [개]'};
for c = 1:3, style_axes(ax(c), S); ylabel(ax(c), lab{c}); end
set(ax(1), 'YScale', 'log'); ylim(ax(1), [1 rmax]); note_outside(ax(1), cell2mat(arrayfun(@(q) q.sol.ratio(:), sets(:), 'UniformOutput', false)));
if ~any(isfinite(cell2mat(arrayfun(@(q) q.sol.ratio(:), sets(:), 'UniformOutput', false))))
    text(ax(1), 0.5, 0.5, '미지정수 고정을 시도한 epoch 이 없음', 'Units', 'normalized', 'HorizontalAlignment', 'center', 'FontName', S.font, 'Color', S.ink2);
end
q = ylim(ax(2)); ylim(ax(2), [0, max(1, 1.25 * q(2))]);
linkaxes(ax, 'x');
if isfield(sets(1).info, 'tlim'), xlim(ax(3), sets(1).info.tlim); elseif tr(2) > tr(1), xlim(ax(3), tr); end
set_axis_range(ax(3), 'x', opt.time);
for c = 1:2, xticks(ax(c), xticks(ax(3))); xticklabels(ax(c), {}); end
xlabel(ax(3), sets(1).info.xlabel);
subtitle(ax(3), strjoin(sub, ',   '), 'FontName', S.font, 'FontSize', 9, 'Color', S.ink2, 'Interpreter', 'none');
if n == 1
    hp = plot(ax(1), NaN, NaN, '.', 'Color', pl, 'MarkerSize', 14); hn = plot(ax(2), NaN, NaN, '.', 'Color', col, 'MarkerSize', 14);
    lg = legend(ax(1), [hf hp ht], [{'고정해', '실수해'}, nt], 'Orientation', 'horizontal', 'Location', 'northoutside', 'Box', 'off');
    l2 = legend(ax(2), [hn hb], {'고정한 수', '고정 대상'}, 'Orientation', 'horizontal', 'Location', 'northeast', 'Box', 'off'); l2.TextColor = S.ink; l2.FontName = S.font;
else
    hg = plot(ax(1), NaN, NaN, '.', 'Color', pale_color(S.ink2), 'MarkerSize', 14);
    lg = legend(ax(1), [hf hg ht], [{sets.name}, {'옅은 색: 실수해'}, nt], 'Orientation', 'horizontal', 'Location', 'northoutside', 'Box', 'off', 'Interpreter', 'none');
    subtitle(ax(2), '고정한 미지정수의 수', 'FontName', S.font, 'FontSize', 9, 'Color', S.ink2);
end
lg.TextColor = S.ink; lg.FontName = S.font;
end
