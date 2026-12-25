function tl = draw_sat_compare(parent, R, info, name, what, sat, by, opt, who)
% DRAW_SAT_COMPARE  두 결과의 위성별 잔차 또는 SNR 을 한 그래프에 겹쳐 그린다. 색 = 결과 (A 파랑, B 주황).
%
%   tl = draw_sat_compare(parent, R, info, name, what, sat, by, opt)
%   R, info, name - 결과 두 개의 cell: (res, sol), 시간축 정보 (draw_enu_timeseries), 이름
%   who - 두 쪽을 부르는 짧은 이름 (기본 {'A', 'B'}. 한 결과의 이동국과 기준국을 겹칠 때 {'이동국', '기준국'})
%   what - 'res' 사후 잔차 | 'snr',  sat - [] 전체 또는 위성 번호,  by - 'el' | 'time',  opt - plot_opts
%   (위) 고도각 또는 시간에 따른 값
%   (아래) 전체: 위성마다 막대 두 개 (잔차 RMS, SNR 평균) | 위성 하나: 고도각 5° 구간마다 막대 두 개, 시간이면 고도각
%   위성 하나를 고도각으로 볼 때: 아래 칸의 선은 같은 시스템 전체 위성의 값
% 뜨는 중과 지는 중은 나누지 않는다 (색이 네 가지가 되어 두 결과의 비교가 흐려진다). 나란히 볼 때만 나눈다 (draw_sat_elev).
% 점의 크기는 같게 하고 (크기가 다르면 큰 쪽이 더 넓게 퍼진 것처럼 보인다), 한쪽이 다른 쪽을 덮지 않도록 두 결과의 점을 섞어서 그린다.
S = viz_style();
if nargin < 9, who = {'A', 'B'}; end
col = S.series([1 2], :);
bt = strcmp(by, 'time'); snr = strcmp(what, 'snr');
if ~isequal(info{1}.xlabel, info{2}.xlabel), info{1}.xlabel = 'GPST 시각 [h] (A 와 B 의 날짜가 다름)'; end
if all(cellfun(@(q) isfield(q, 'tlim'), info)), q = [info{1}.tlim info{2}.tlim]; info{1}.tlim = [min(q) max(q)]; end
D = cell(1, 2); G = cell(1, 2); nex = 0;             % D: 그릴 값, G: 같은 시스템 전체 위성의 값
for k = 1:2
    r = R{k}.res; s = R{k}.sol;
    t = ((s.week - info{k}.w0) * 604800 + s.tow - info{k}.tow0) / 3600;
    d = struct('sat', r.sat(:), 'el', r.el(:) * 180 / pi, 't', reshape(t(r.epoch), [], 1), 'typ', 2 * ones(numel(r.sat), 1), 'v', nan(numel(r.sat), 1));
    if snr
        if isfield(r, 'snr'), d.v = r.snr(:); end
    else
        d.v = r.v(:); d.v(r.excluded) = NaN;
        if isfield(r, 'type'), d.typ = r.type(:); end
    end
    m = isfinite(d.v);
    if ~isempty(sat), G{k} = structfun(@(q) q(m & sys_style(d.sat, S) == sys_style(sat, S)), d, 'UniformOutput', false); end
    if ~isempty(sat), m = m & d.sat == sat; nex = nex + sum(~isfinite(d.v) & d.sat == sat); else, nex = nex + sum(~m); end
    D{k} = structfun(@(q) q(m), d, 'UniformOutput', false);
end
if all(cellfun(@(d) isempty(d.v), D))
    t = {'두 결과 모두 그릴 값이 없습니다.'}; 
    for k = 1:2, if snr && isfield(R{k}.res, 'note') && ~isempty(R{k}.res.note), t{end + 1} = [who{k} ': ' R{k}.res.note]; end, end %#ok<AGROW>
    tl = draw_message(parent, t); return;
end
if snr
    kinds = 2; lab = {'', 'SNR'}; unit = {'', 'dBHz'}; scale = [1 1]; rg = {[], opt.snr}; rg2 = rg; stat = 'mean'; low = {'', '평균 SNR [dBHz]'};
else
    kinds = intersect([2 1], [D{1}.typ; D{2}.typ], 'stable'); lab = {'위상 잔차', '코드 잔차'}; unit = {'mm', 'm'}; scale = [1e3 1];
    rg = {opt.res_phase, opt.res_code}; rg2 = {[], opt.rms_code}; stat = 'rms'; low = {'위상 RMS [mm]', '코드 RMS [m]'};
end
nk = numel(kinds); one_t = bt && ~isempty(sat);
if one_t, tl = tiledlayout(parent, nk + 1, 1, 'TileSpacing', 'compact', 'Padding', 'compact'); ax = gobjects(nk + 1, 1);
else, tl = tiledlayout(parent, 2, nk, 'TileSpacing', 'compact', 'Padding', 'compact'); end
for j = 1:nk
    q = kinds(j);
    a = nexttile(tl, j); hold(a, 'on');
    v = cellfun(@(d) d.v(d.typ == q) * scale(q), D, 'UniformOutput', false);
    x = cell(1, 2); c = cell(1, 2); h = gobjects(1, 2); ln = cell(1, 2);
    for k = 1:2
        m = D{k}.typ == q; x{k} = D{k}.el(m); if bt, x{k} = D{k}.t(m); end
        c{k} = repmat(col(k, :), sum(m), 1);
        if isempty(v{k}), t = [name{k} '   값 없음'];
        elseif snr, t = sprintf('%s   평균 %.1f dBHz', name{k}, mean(v{k}));
        else, t = sprintf('%s   RMS %.*f %s', name{k}, q, sqrt(mean(v{k} .^ 2)), unit{q}); end
        h(k) = plot(a, NaN, NaN, 'o', 'Color', col(k, :), 'MarkerFaceColor', col(k, :), 'MarkerSize', 6); ln{k} = t;
    end
    x = vertcat(x{:}); y = vertcat(v{:}); c = vertcat(c{:});
    i = randperm(RandStream('mt19937ar', 'Seed', 0), numel(y));             % 섞는 순서는 늘 같다 (그릴 때마다 그림이 달라지지 않게)
    scatter(a, x(i), y(i), 6, c(i, :), 'filled', 'MarkerFaceAlpha', 0.3 + 0.3 * ~isempty(sat));
    style_axes(a, S);
    if ~snr, yline(a, 0, 'Color', S.axis, 'LineWidth', 0.8, 'HandleVisibility', 'off'); end
    ylabel(a, sprintf('%s [%s]', lab{q}, unit{q}));
    set_axis_range(a, 'y', rg{q}); note_outside(a, vertcat(v{:}));
    lg = legend(a, h, ln, 'Location', 'northoutside', 'Box', 'off', 'Interpreter', 'none');
    lg.TextColor = S.ink; lg.FontName = S.font;
    if one_t, ax(j) = a; continue; end
    if bt
        if isfield(info{1}, 'tlim'), xlim(a, info{1}.tlim); end
        set_axis_range(a, 'x', opt.time); xlabel(a, info{1}.xlabel);
    else
        xlim(a, [0 90]); xticks(a, 0:15:90); xlabel(a, '고도각 [°]');
    end
    b = nexttile(tl, nk + j); hold(b, 'on');
    if isempty(sat)                                     % 위성마다 막대 두 개. 한쪽에만 있는 위성은 막대 하나
        u = unique([D{1}.sat(D{1}.typ == q); D{2}.sat(D{2}.typ == q)]); Y = nan(numel(u), 2);
        for k = 1:2
            s = D{k}.sat(D{k}.typ == q);
            for i = 1:numel(u)
                x = v{k}(s == u(i));
                if isempty(x), continue; end
                if snr, Y(i, k) = mean(x); else, Y(i, k) = sqrt(mean(x .^ 2)); end
            end
        end
        X = 1:numel(u);
    else
        edge = 0:5:90; X = edge(1:end - 1) + 2.5; Y = nan(numel(X), 2);
        for k = 1:2, Y(:, k) = bin_stat(D{k}.el(D{k}.typ == q), v{k}, edge, stat); end
    end
    w = 0.4 * (X(2:end) - X(1:end - 1)); if isempty(w), w = 0.4; end
    hb = gobjects(1, 4); ls = {'-o', '--s'};
    for k = 1:2, hb(k) = bar(b, X + (k - 1.5) * w(1), Y(:, k), 0.4, 'FaceColor', col(k, :), 'EdgeColor', 'none'); end
    if ~isempty(sat)                                    % 이 위성만의 특징인지 보는 기준: 같은 시스템 전체 위성의 값
        for k = 1:2
            m = G{k}.typ == q;
            hb(2 + k) = plot(b, X, bin_stat(G{k}.el(m), G{k}.v(m) * scale(q), edge, stat), ls{k}, 'Color', S.strong(k, :), ...
                'MarkerFaceColor', S.strong(k, :), 'MarkerSize', 4, 'LineWidth', 1.4);
        end
        [s1, nm] = sys_style(sat, S); nm = nm{'GEJCR' == s1}; id = char(sat_str(sat));
        loc = 'northeast'; if snr, loc = 'northwest'; end               % 범례는 세로로: 가로로 두면 좁은 칸에서 옆 칸과 겹친다. 잔차는 저고도, SNR 은 고고도에서 크므로 빈 쪽에 둔다
        lg = legend(b, hb, {[who{1} ' ' id], [who{2} ' ' id], [who{1} ' ' nm ' 전체'], [who{2} ' ' nm ' 전체']}, 'Location', loc, 'Box', 'off');
        lg.TextColor = S.ink; lg.FontName = S.font;
    end
    style_axes(b, S); b.XGrid = 'off';
    ylabel(b, low{q});
    set_axis_range(b, 'y', rg2{q}); note_outside(b, Y(:));
    if isempty(sat), sat_ticks(b, u); else, xlim(b, [0 90]); xticks(b, 0:15:90); xlabel(b, '고도각 [°]'); end
end
if one_t
    ax(end) = nexttile(tl);
    info{1}.opt = opt;
    draw_elev_time(ax, [D{1}.t; D{2}.t], [D{1}.el; D{2}.el], info{1}, S);
elseif nex > 0 && ~snr
    xlabel(tl, sprintf('이상 위성으로 제외한 잔차 %d개는 그리지 않음 (A, B 합계)', nex), 'FontName', S.font, 'FontSize', 9, 'Color', S.ink2);
end
end
