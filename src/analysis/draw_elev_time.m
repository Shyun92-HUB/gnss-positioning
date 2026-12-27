function draw_elev_time(ax, t, el, info, S)
% DRAW_ELEV_TIME  위성 하나의 시계열 그림에서 맨 아래 칸 ax(end) 에 고도각 [°] 을 그리고, 위 칸들과 시간축을 맞춘다.
n = numel(ax);
plot(ax(n), t, el, '.', 'Color', S.ink2, 'MarkerSize', 5);
style_axes(ax(n), S);
ylim(ax(n), [0 90]); yticks(ax(n), 0:30:90);
ylabel(ax(n), '고도각 [°]');
linkaxes(ax, 'x');
time_axis(ax, info, info.opt.time);
for j = 1:n - 1, xticks(ax(j), xticks(ax(n))); xticklabels(ax(j), {}); end      % 눈금은 맨 아래 칸과 같게
end
