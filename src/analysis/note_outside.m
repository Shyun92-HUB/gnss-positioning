function note_outside(ax, v, side)
% NOTE_OUTSIDE  세로축 범위를 벗어나 보이지 않는 값이 있으면 그 개수를 왼쪽 아래에 적는다 (축 범위를 정한 뒤에 부른다).
% 범위를 고정하면 큰 잔차가 그림에서 사라지므로, 없는 것으로 오해하지 않게 하기 위해서다.
% side - 'left' (기본) | 'right'. 시계열은 벗어난 값이 주로 시작 부분에 있어, 그 곡선을 가리지 않게 오른쪽에 적는다 (robust_range).
if nargin < 3, side = 'left'; end
x = 0.01; if strcmp(side, 'right'), x = 0.99; end
S = viz_style();
n = sum(v < ax.YLim(1) | v > ax.YLim(2));
if n > 0
    text(ax, x, 0.05, sprintf('세로축 범위 밖 %d개', n), 'Units', 'normalized', 'FontName', S.font, 'FontSize', 9, ...
        'Color', S.ink, 'BackgroundColor', 'w', 'Margin', 1, 'VerticalAlignment', 'bottom', 'HorizontalAlignment', side);
end
end
