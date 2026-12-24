function note_outside(ax, v)
% NOTE_OUTSIDE  세로축 범위를 벗어나 보이지 않는 값이 있으면 그 개수를 왼쪽 아래에 적는다 (축 범위를 정한 뒤에 부른다).
% 범위를 고정하면 큰 잔차가 그림에서 사라지므로, 없는 것으로 오해하지 않게 하기 위해서다.
S = viz_style();
n = sum(v < ax.YLim(1) | v > ax.YLim(2));
if n > 0
    text(ax, 0.01, 0.05, sprintf('세로축 범위 밖 %d개', n), 'Units', 'normalized', 'FontName', S.font, 'FontSize', 9, ...
        'Color', S.ink, 'BackgroundColor', 'w', 'Margin', 1, 'VerticalAlignment', 'bottom');
end
end
