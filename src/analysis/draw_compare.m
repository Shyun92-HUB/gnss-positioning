function tl = draw_compare(parent, C, kind, opt, dl)
% DRAW_COMPARE  compare_results 의 결과를 그린다.
%
%   tl = draw_compare(parent, C, kind, opt, dl)  % opt: plot_opts,  dl: 'time' 에서 그릴 DOP ('GPHV' 의 조합, 기본 'P')
%   kind - 'time' ENU 오차·위성 수·DOP 를 겹쳐 그림 | 'diff' 위치 차이 A − B 시계열
%          'overlay' 수평 오차를 한 축에 겹쳐 그림 | 'side' 수평 오차를 같은 축 범위로 나란히
% 색은 결과(A, B), DOP 의 종류는 선 모양으로 구분한다.
if nargin < 5, dl = 'P'; end
S = viz_style();
col = S.series([1 2], :);
nr = numel(C.R);
lw = S.line_w * opt.line_width;
day = unique({C.R.day}, 'stable');
xi = struct('xlabel', sprintf('GPST 시각 [h] (%s)', strjoin(day, ', '))); if isfield(C, 'info'), xi = C.info; end      % C.info: 화면이 정한 가로축 (time_axis)
switch kind
    case 'time'
        lab = {'E [m]', 'N [m]', 'U [m]', 'N_{sat}', 'DOP'}; key = {'e', 'n', 'u', 'nsat', 'dop'};
        id = find(ismember('GPHV', dl)); nm = {'GDOP', 'PDOP', 'HDOP', 'VDOP'}; ls = {':', '-', '--', '-.'};
        if isscalar(id), lab{5} = nm{id}; ls{id} = '-'; end
        tl = tiledlayout(parent, 5, 1, 'TileSpacing', 'compact', 'Padding', 'compact');
        ax = gobjects(5, 1); h = gobjects(nr, 1);
        for c = 1:5
            ax(c) = nexttile(tl); hold(ax(c), 'on');
            for k = 1:nr
                if c == 5
                    for q = id, plot(ax(5), C.R(k).t, C.R(k).dop(:, q), ls{q}, 'Color', col(k, :), 'LineWidth', lw, 'DisplayName', nm{q}); end
                else
                    Y = [C.R(k).enu, C.R(k).ns];
                    h(k) = plot(ax(c), C.R(k).t, Y(:, c), '-', 'Color', [col(k, :) 0.75], 'LineWidth', lw);
                    if c < 4 && C.R(k).rtk                  % RTK: 전체는 옅게, 고정해는 그 위에 진하게
                        y = Y(:, c); y(~C.R(k).fix) = NaN; h(k).Color = pale_color(col(k, :));
                        h(k) = plot(ax(c), C.R(k).t, y, '.-', 'Color', col(k, :), 'LineWidth', lw, 'MarkerSize', 4);
                    end
                end
            end
        end
        nl = {C.R.name}; hl = h;
        if any([C.R.rtk]), hl(end + 1) = plot(ax(1), NaN, NaN, '-', 'Color', pale_color(S.ink2), 'LineWidth', 2); nl{end + 1} = '옅은 색: 실수해'; end
        if all([C.R.rtk])                               % 수렴 전의 큰 오차 때문에 cm 크기의 해가 한 줄로 보이지 않게
            for c = 1:3, if isempty(opt.(key{c})), robust_range(ax(c), reshape(cell2mat(arrayfun(@(r) r.enu(:, c), C.R(:), 'UniformOutput', false)), [], 1)); end, end
        end
        if all([C.R.ppp])                               % PPP: 처음 1 시간을 뺀 값에 맞춘다 (draw_enu_timeseries 와 같음)
            for c = 1:3
                g = @(f) reshape(cell2mat(arrayfun(@(r) r.enu(f(r), c), C.R(:), 'UniformOutput', false)), [], 1);
                if isempty(opt.(key{c})), robust_range(ax(c), g(@(r) true(size(r.late))), g(@(r) r.late)); end
            end
        end
        lg = legend(ax(1), hl, nl, 'Orientation', 'horizontal', 'Location', 'northoutside', 'Box', 'off', 'Interpreter', 'none');
        lg.TextColor = S.ink; lg.FontName = S.font;
        if numel(id) > 1                                % 선 모양의 뜻. 위쪽에 범례 자리를 남긴다
            q = arrayfun(@(r) max(r.dop(:, id), [], 'all'), C.R);
            if any(isfinite(q)), ylim(ax(5), [0, 1.45 * max(q)]); end
            hd = arrayfun(@(q) plot(ax(5), NaN, NaN, ls{q}, 'Color', S.ink, 'LineWidth', 1), id);
            lg = legend(ax(5), hd, nm(id), 'Orientation', 'horizontal', 'Location', 'northeast', 'Box', 'off');
            lg.TextColor = S.ink; lg.FontName = S.font;
        end
        finish(ax, lab, key, [min(arrayfun(@(r) r.t(1), C.R)), max(arrayfun(@(r) r.t(end), C.R))]);
    case 'diff'
        tl = tiledlayout(parent, 3, 1, 'TileSpacing', 'compact', 'Padding', 'compact');
        ax = gobjects(3, 1); nm = 'ENU';
        for c = 1:3
            ax(c) = nexttile(tl); hold(ax(c), 'on');
            plot(ax(c), C.t, C.d(:, c), '.', 'Color', S.series(1, :), 'MarkerSize', 5);
            d = C.d(:, c);
            ax(c).Subtitle.String = sprintf('평균 %.3f, 표준편차 %.3f, 최대 %.3f m', mean(d), std(d), max(abs(d)));
            ax(c).Subtitle.Color = S.ink2; ax(c).Subtitle.FontSize = 9;
        end
        finish(ax, arrayfun(@(q) ['\Delta' q ' [m]'], nm, 'UniformOutput', false), {}, C.t([1 end])');
    case 'overlay'
        tl = tiledlayout(parent, 1, 1, 'TileSpacing', 'compact', 'Padding', 'compact');
        lim = common_lim();
        ax = nexttile(tl); hold(ax, 'on');
        h = gobjects(nr, 1); ln = cell(nr, 1);
        [~, o] = sort(arrayfun(@(r) r.stat.H.rms, C.R), 'descend');       % 넓게 퍼진 쪽을 먼저 그려 좁은 쪽이 가려지지 않게
        for k = reshape(o, 1, [])
            points(ax, k);
        end
        for k = 1:nr                                    % 타원은 점 위에 더 진한 파랑·빨강으로 그린다
            e = C.R(k).enu(C.R(k).use, 1:2);
            if opt.ellipse && size(e, 1) > 2
                xy = error_ellipse(cov(e), 0.95, 200) + mean(e, 1);
                plot(ax, xy(:, 1), xy(:, 2), '-', 'Color', S.strong(k, :), 'LineWidth', 2.2);
            end
            h(k) = plot(ax, NaN, NaN, 'o', 'Color', col(k, :), 'MarkerFaceColor', col(k, :), 'MarkerSize', 6);
            ln{k} = sprintf('%s   수평 RMS %.3f m, 95%% %.3f m', C.R(k).name, C.R(k).stat.H.rms, C.R(k).stat.H.p95);
        end
        if any([C.R.rtk]), h(end + 1) = plot(ax, NaN, NaN, '.', 'Color', pale_color(S.ink2), 'MarkerSize', 14); ln{end + 1} = '옅은 색: 실수해'; end
        plot(ax, 0, 0, '+', 'Color', S.ink, 'MarkerSize', 10, 'LineWidth', 1.2);
        style_axes(ax, S);
        axis(ax, 'equal'); xlim(ax, [-lim lim]); ylim(ax, [-lim lim]);
        set_axis_range(ax, 'x', opt.scatter); set_axis_range(ax, 'y', opt.scatter);
        xlabel(ax, 'E [m]'); ylabel(ax, 'N [m]');
        lg = legend(ax, h, ln, 'Location', 'northoutside', 'Box', 'off', 'Interpreter', 'none');
        lg.TextColor = S.ink; lg.FontName = S.font;
    case 'side'
        tl = tiledlayout(parent, 1, nr, 'TileSpacing', 'compact', 'Padding', 'compact');
        lim = common_lim();
        for k = 1:nr
            ax = nexttile(tl); hold(ax, 'on');
            e = C.R(k).enu(C.R(k).use, 1:2);
            points(ax, k);
            if opt.ellipse && size(e, 1) > 2
                xy = error_ellipse(cov(e), 0.95, 200) + mean(e, 1);
                plot(ax, xy(:, 1), xy(:, 2), '-', 'Color', S.strong(k, :), 'LineWidth', 2);
            end
            plot(ax, 0, 0, '+', 'Color', S.ink, 'MarkerSize', 10, 'LineWidth', 1.2);
            style_axes(ax, S);
            axis(ax, 'equal'); xlim(ax, [-lim lim]); ylim(ax, [-lim lim]);
            set_axis_range(ax, 'x', opt.scatter); set_axis_range(ax, 'y', opt.scatter);
            xlabel(ax, 'E [m]'); ylabel(ax, 'N [m]');
            title(ax, C.R(k).name, 'Color', col(k, :), 'Interpreter', 'none', 'FontSize', 10);
            subtitle(ax, sprintf('수평 RMS %.3f m, 95%% %.3f m', C.R(k).stat.H.rms, C.R(k).stat.H.p95), 'FontName', S.font, 'FontSize', 9, 'Color', S.ink2);
        end
end

    function points(ax, k)             % 통계에 쓴 epoch 의 수평 오차. RTK 는 실수해를 옅게, 고정해를 진하게
        % (중첩 함수라 본 함수의 e, h 등과 다른 이름을 쓴다)
        pf = C.R(k).enu(C.R(k).use & C.R(k).fix, :); pl = C.R(k).enu(C.R(k).use & ~C.R(k).fix, :);
        if C.R(k).rtk, scatter(ax, pl(:, 1), pl(:, 2), 6, pale_color(col(k, :)), 'filled', 'MarkerFaceAlpha', 0.6); end
        scatter(ax, pf(:, 1), pf(:, 2), 6, col(k, :), 'filled', 'MarkerFaceAlpha', 0.25 + 0.25 * C.R(k).rtk);
    end

    function lim = common_lim()        % 두 결과가 함께 쓰는 산점도 범위: 점의 99.5% 가 들어가게
        lim = 1e-4;
        for q = 1:nr, lim = max(lim, pctl(max(abs(C.R(q).enu(C.R(q).use, 1:2)), [], 2), 99.5)); end
        st = 10 ^ floor(log10(lim)) / 2; lim = ceil(lim * 1.1 / st) * st;
    end

    function finish(ax, lab, key, tl2)
        m = numel(ax);
        for q = 1:m
            style_axes(ax(q), S);
            ylabel(ax(q), lab{q});
            if q <= 3, yline(ax(q), 0, 'Color', S.axis, 'LineWidth', 0.8, 'HandleVisibility', 'off'); end
            if ~isempty(key), set_axis_range(ax(q), 'y', opt.(key{q})); end
        end
        linkaxes(ax, 'x');
        if tl2(2) > tl2(1), xi.tlim = tl2; elseif isfield(xi, 'tlim'), xi = rmfield(xi, 'tlim'); end
        time_axis(ax, xi, opt.time);
        for q = 1:m - 1, xticks(ax(q), xticks(ax(m))); xticklabels(ax(q), {}); end
    end
end
