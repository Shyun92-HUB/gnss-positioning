function tl = draw_ppp(parent, sets, opt)
% DRAW_PPP  PPP 가 위치와 함께 추정한 값의 시계열: 3D 오차(수렴), 천정 대류권 지연, 수신기 시계, 시스템 간 Bias.
%
%   tl = draw_ppp(parent, sets, opt)
%   sets - 구조체 배열(1개 또는 2개): name, sol (run_ppp 의 해), color, info (w0, tow0, xlabel, tlim),
%          sys0 (시계의 기준 시스템 글자, 시스템 간 Bias 는 이 시스템과의 차), ref (이동국 기준 좌표 1×3, [] = 이동 측위라 오차가 없음 → 필터가 추정한 3D σ), conv (수렴 시간 문구, '' = 없음)
%   opt  - plot_opts
% 3D 오차는 로그 축: 처음의 m 와 수렴한 뒤의 mm 를 한 그림에서 보기 위해서다.
% 시스템 간 Bias는 시스템마다 크기가 달라 평균을 뺀 변화를 그리고, 어느 시스템 사이의 차인지와 평균은 범례에 적는다 (평균은 요약 표와 같은 ppp_est 의 값). 시스템이 하나면 칸을 만들지 않는다.
% 수신기 시계와 Bias의 절대값은 정밀시계 제품의 기준에 따라 달라진다. 제품이 다른 두 결과는 변화만 견준다.
S = viz_style(); C = gnss_const(); n = numel(sets);
isb = false; for k = 1:n, isb = isb || (isfield(sets(k).sol, 'isb') && size(sets(k).sol.isb, 2) > 0); end
nr = 3 + isb;
tl = tiledlayout(parent, nr, 1, 'TileSpacing', 'compact', 'Padding', 'compact');
ax = gobjects(nr, 1); for c = 1:nr, ax(c) = nexttile(tl); hold(ax(c), 'on'); end
lw = S.line_w * opt.line_width; tr = [Inf -Inf]; hn = gobjects(1, n); noz = false(1, n);
cm = 0; for k = 1:n, cm = max([cm; abs(sets(k).sol.clk(sets(k).sol.valid)) / C.c]); end
un = {'ns', 1e9}; if cm > 1e-3, un = {'ms', 1e3}; elseif cm > 1e-6, un = {'µs', 1e6}; end
hi = gobjects(1, 0); ni = {}; iv = []; ls = {'-', '--', ':', '-.'}; sg = {}; ev = []; sk = true;
for k = 1:n
    s = sets(k).sol; q = sets(k).info; col = sets(k).color; bad = ~s.valid(:);
    t = ((s.week - q.w0) * 604800 + s.tow - q.tow0) / 3600; tr = [min(tr(1), t(1)), max(tr(2), t(end))];
    if isempty(sets(k).ref), d = sqrt(s.Pxyz(:, 1, 1) + s.Pxyz(:, 2, 2) + s.Pxyz(:, 3, 3)); else, d = vecnorm(s.x - sets(k).ref, 2, 2); end
    d(bad) = NaN; ev = [ev; d]; %#ok<AGROW>
    hn(k) = plot(ax(1), t, d, 'Color', col, 'LineWidth', 1.3 * lw);
    noz(k) = ~isfield(s, 'ztd');
    if ~noz(k), z = s.ztd; z(bad) = NaN; plot(ax(2), t, z, 'Color', col, 'LineWidth', 1.3 * lw); end
    z = s.clk / C.c * un{2}; z(bad) = NaN; plot(ax(3), t, z, 'Color', col, 'LineWidth', lw);
    if ~isfield(s, 'isb'), continue; end
    e = ppp_est(s); sk = sk && e.skip;
    for j = 1:size(s.isb, 2)
        z = s.isb(:, j); z(bad) = NaN; m = e.isb(j, 1); y = s.isb_sys(j); i = find('GEJCR' == y);
        [~, nm, sc] = sys_style([], S); cc = sc(i, :); st = '-'; if n > 1, cc = col; st = ls{1 + mod(i - 2, 4)}; end      % 비교할 때 색은 결과, 선 모양은 시스템
        hi(end + 1) = plot(ax(4), t, z - m, st, 'Color', cc, 'LineWidth', 1.3 * lw); iv = [iv; z - m]; %#ok<AGROW>
        ni{end + 1} = sprintf('%s − %s (평균 %.3f m)', nm{i}, nm{'GEJCR' == sets(k).sys0}, m); if n > 1, ni{end} = [char(sets(k).name(1)) ': ' ni{end}]; end %#ok<AGROW>
    end
end
lab = {'3D 오차 [m]', '대류권 지연 [m]', ['수신기 시계 [' un{1} ']'], 'Bias 변화 [m]'};
if isempty(sets(1).ref), lab{1} = '3D σ [m]'; end
for c = 1:nr, style_axes(ax(c), S); ylabel(ax(c), lab{c}); end
set(ax(1), 'YScale', 'log');
ev = ev(isfinite(ev) & ev > 0);
if ~isempty(ev), ylim(ax(1), [10 ^ floor(log10(min([pctl(ev, 1); 0.05]))), 10 ^ ceil(log10(max([ev; 0.1])))]); end
q = log10(ylim(ax(1))); yticks(ax(1), 10 .^ (ceil(q(1)):floor(q(2)))); va = {'top', 'bottom'}; th = [0.1 0.05];
for c = 1:2, yline(ax(1), th(c), '--', sprintf('%.0f cm', 100 * th(c)), 'Color', S.ink2, 'LineWidth', 0.9, 'FontName', S.font, 'FontSize', 8, 'LabelVerticalAlignment', va{c}); end
for k = 1:n
    if isempty(sets(k).conv), continue; end
    t = sets(k).conv; if n > 1, t = [sets(k).name '  ' t]; end
    sg{end + 1} = t; %#ok<AGROW>
end
if ~isempty(sg), subtitle(ax(1), sg, 'FontName', S.font, 'FontSize', 9, 'Color', S.ink2, 'Interpreter', 'none'); end
if any(noz), text(ax(2), 0.5, 0.5, '대류권 지연과 시스템 간 Bias를 저장하지 않은 예전 결과입니다. 다시 실행하면 볼 수 있습니다', 'Units', 'normalized', 'HorizontalAlignment', 'center', 'FontName', S.font, 'Color', S.ink2); end
linkaxes(ax, 'x');
if isfield(sets(1).info, 'tlim'), xlim(ax(nr), sets(1).info.tlim); elseif tr(2) > tr(1), xlim(ax(nr), tr); end
set_axis_range(ax(nr), 'x', opt.time);
for c = 1:nr - 1, xticks(ax(c), xticks(ax(nr))); xticklabels(ax(c), {}); end
xlabel(ax(nr), sets(1).info.xlabel);
if n > 1
    lg = legend(ax(1), hn, {sets.name}, 'Orientation', 'horizontal', 'Location', 'northeast', 'Box', 'off', 'Interpreter', 'none'); lg.TextColor = S.ink; lg.FontName = S.font;
end
if isb
    robust_range(ax(4), iv);
    if sk, subtitle(ax(4), '선: 평균에서 변한 크기 (전체 시간)   범례의 평균: 처음 1시간을 뺀 값', 'FontName', S.font, 'FontSize', 8.5, 'Color', S.ink2); end
    lg = legend(ax(4), hi, ni, 'NumColumns', 3, 'Location', 'northeast', 'Box', 'off', 'Interpreter', 'none'); lg.TextColor = S.ink; lg.FontName = S.font;
end
end
