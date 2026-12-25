function draw_sat_elev(ax1, ax2, D, S)
% DRAW_SAT_ELEV  위성 하나의 값(잔차, SNR)을 고도각에 따라 그린다: (위) 산점도, (아래) 고도각 5° 구간별 통계와 같은 시스템 전체의 비교.
%
%   draw_sat_elev(ax1, ax2, D, S)
%   D: el [°], v, up (뜨는 중), color, name            이 위성 (뺀 관측은 넣지 않는다)
%      el_all [°], v_all, name_all                     비교 대상 (같은 시스템의 모든 위성)
%      stat 'rms' | 'mean',  ylabel, ylabel2,  opt, opt2 (위, 아래 칸의 세로 범위, [] = 자동)
% 뜰 때와 질 때를 나누는 이유: 같은 고도각이라도 방위각이 달라 다중경로가 다르다. 하나로 섞으면 그 차이가 산포로 보인다.
% 구간 통계를 두는 이유: 저고도에서 커지는 정도가 이 위성만의 것인지 시스템 전체의 것인지 바로 견줄 수 있다.
hold(ax1, 'on'); hold(ax2, 'on');
h = gobjects(0); n = {};
c = {D.color, dark_color(D.color)}; t = {'뜨는 중', '지는 중'};
for k = 1:2
    m = D.up == (k == 1);
    if any(m)
        h(end + 1) = plot(ax1, D.el(m), D.v(m), '.', 'Color', c{k}, 'MarkerSize', 6); %#ok<AGROW>
        n{end + 1} = t{k}; %#ok<AGROW>
    end
end
style_axes(ax1, S);
if strcmp(D.stat, 'rms'), yline(ax1, 0, 'Color', S.axis, 'LineWidth', 0.8, 'HandleVisibility', 'off'); end
ylabel(ax1, D.ylabel); xticklabels(ax1, {});
set_axis_range(ax1, 'y', D.opt); note_outside(ax1, D.v);
edge = 0:5:90; mid = edge(1:end - 1) + 2.5;
a = bin_stat(D.el, D.v, edge, D.stat); b = bin_stat(D.el_all, D.v_all, edge, D.stat);
hb = bar(ax2, mid, a, 0.8, 'FaceColor', D.color, 'EdgeColor', 'none');
hl = plot(ax2, mid, b, '-o', 'Color', S.ink, 'MarkerFaceColor', S.ink, 'MarkerSize', 4, 'LineWidth', 1.2);
style_axes(ax2, S); ax2.XGrid = 'off';
ylabel(ax2, D.ylabel2); xlabel(ax2, '고도각 [°]');
if strcmp(D.stat, 'mean')                        % 평균(SNR)은 0 부터 그리면 차이가 보이지 않는다
    v = [a b]; v = v(isfinite(v));
    if ~isempty(v), ylim(ax2, [5 * floor(min(v) / 5 - 0.2), 5 * ceil(max(v) / 5 + 0.4)]); end
else
    v = max([a b]); if v > 0, ylim(ax2, [0 1.5 * v]); end       % 위쪽은 범례 자리
end
set_axis_range(ax2, 'y', D.opt2); note_outside(ax2, a);
for ax = [ax1 ax2], xlim(ax, [0 90]); xticks(ax, 0:15:90); end
% 범례는 세로로: 가로로 두면 좁은 칸에서 옆 칸과 겹친다. 잔차는 저고도, SNR 은 고고도에서 크므로 빈 쪽에 둔다
loc = 'northeast'; if strcmp(D.stat, 'mean'), loc = 'northwest'; end
lg = [legend(ax1, h, n, 'Location', loc, 'Box', 'off'), ...
    legend(ax2, [hb hl], {D.name, D.name_all}, 'Location', loc, 'Box', 'off')];
set(lg, 'TextColor', S.ink, 'FontName', S.font); lg(2).ItemTokenSize(1) = 16;
end
