function tl = draw_snr(parent, res, sat, by, sol, info)
% DRAW_SNR  위성별 신호 세기 SNR (C/N0 [dBHz], 관측 파일의 S?? 값, res 는 snr_table 로 고른 주파수).
%
%   tl = draw_snr(parent, res, sat, by, sol, info)
%   sat - [] 전체 위성: (위) 고도각 또는 시간에 따른 SNR, (아래) 위성별 평균
%         위성 번호: 고도각이면 draw_sat_elev, 시간이면 SNR 과 고도각 시계열
%   by  - 'el' | 'time',  값이 없으면(예전 결과, 관측 파일에 SNR 없음) 안내 문구만 그린다
% 이상 위성으로 제외한 관측도 그린다: SNR 은 해와 무관한 측정값이고, 왜 이상했는지 보는 단서이기 때문이다.
S = viz_style();
if ~isfield(res, 'snr') || ~any(isfinite(res.snr))
    t = {'그릴 SNR 이 없습니다.'}; if isfield(res, 'note') && ~isempty(res.note), t{2} = res.note; end
    tl = draw_message(parent, t);
    return
end
bt = strcmp(by, 'time');
ok = isfinite(res.snr);
el = res.el * 180 / pi;
t = ((sol.week - info.w0) * 604800 + sol.tow - info.tow0) / 3600;
t = t(res.epoch);
[s, nm, col] = sys_style(res.sat, S);
tl = tiledlayout(parent, 2, 1, 'TileSpacing', 'compact', 'Padding', 'compact');
a1 = nexttile(tl); a2 = nexttile(tl); hold(a1, 'on'); hold(a2, 'on');
if ~isempty(sat)
    k = ok & res.sat == sat;
    q = sys_style(sat, S); g = find('GEJCR' == q);
    if bt
        plot(a1, t(k), res.snr(k), '.', 'Color', col(g, :), 'MarkerSize', 6);
        style_axes(a1, S); ylabel(a1, 'SNR [dBHz]');
        set_axis_range(a1, 'y', info.opt.snr); note_outside(a1, res.snr(k));
        draw_elev_time([a1; a2], t(res.sat == sat), el(res.sat == sat), info, S);
        subtitle(a2, mark_slips([a1; a2], res, sat, sol, info, S), 'FontName', S.font, 'FontSize', 9, 'Color', S.ink2);
    else
        f = ok & s == q;
        D = struct('el', el(k), 'v', res.snr(k), 'up', elev_trend(res.epoch(k), el(k)), 'color', col(g, :), 'name', char(sat_str(sat)), ...
            'el_all', el(f), 'v_all', res.snr(f), 'name_all', [nm{g} ' 전체'], 'stat', 'mean', 'ylabel', 'SNR [dBHz]', ...
            'ylabel2', '평균 SNR [dBHz]', 'opt', info.opt.snr, 'opt2', info.opt.snr);
        draw_sat_elev(a1, a2, D, S);
    end
    if any(k)
        a1.Subtitle.String = sprintf('%d epoch, 평균 %.1f, 최소 %.1f, 최대 %.1f dBHz', sum(k), mean(res.snr(k)), min(res.snr(k)), max(res.snr(k)));
        a1.Subtitle.Color = S.ink2; a1.Subtitle.FontSize = 9;
    end
    return
end
if bt, x = t; else, x = el; end
SYS = 'GEJCR'; h = gobjects(0); ln = {};
[u, ~, iu] = unique(res.sat(ok)); su = sys_style(u, S);
mu = accumarray(iu, res.snr(ok)) ./ accumarray(iu, 1);
for g = 1:5
    k = ok & s == SYS(g);
    if ~any(k), continue; end
    h(end + 1) = scatter(a1, x(k), res.snr(k), 5, col(g, :), 'filled', 'MarkerFaceAlpha', 0.25); %#ok<AGROW>
    ln{end + 1} = nm{g}; %#ok<AGROW>
    m = find(su == SYS(g));
    bar(a2, m, mu(m), 0.7, 'FaceColor', col(g, :), 'EdgeColor', 'none');
end
style_axes(a1, S); style_axes(a2, S);
ylabel(a1, 'SNR [dBHz]'); set_axis_range(a1, 'y', info.opt.snr); note_outside(a1, res.snr(ok));
if bt
    if isfield(info, 'tlim'), xlim(a1, info.tlim); end
    set_axis_range(a1, 'x', info.opt.time); xlabel(a1, info.xlabel);
else
    xlim(a1, [0 90]); xticks(a1, 0:15:90); xlabel(a1, '고도각 [°]');
end
if numel(h) > 1
    lg = legend(a1, h, ln, 'Orientation', 'horizontal', 'Location', 'southeast', 'Box', 'off');
    if isa(parent, 'matlab.graphics.layout.TiledChartLayout'), lg.Orientation = 'vertical'; end      % 두 결과를 나란히: 폭이 좁다
    lg.TextColor = S.ink; lg.FontName = S.font;
end
a2.XGrid = 'off';
ylim(a2, [5 * floor(min(mu) / 5 - 0.2), 5 * ceil(max(mu) / 5 + 0.2)]);          % 0 부터 그리면 위성 간 차이가 보이지 않는다
set_axis_range(a2, 'y', info.opt.snr); note_outside(a2, mu);
sat_ticks(a2, u);
ylabel(a2, '평균 SNR [dBHz]');
end
