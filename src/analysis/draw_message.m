function tl = draw_message(parent, lines)
% DRAW_MESSAGE  그릴 자료가 없을 때 그림 대신 안내 문구(cell)를 가운데에 적는다. 출력: tiledlayout
S = viz_style();
tl = tiledlayout(parent, 1, 1);
ax = nexttile(tl); axis(ax, 'off');
text(ax, 0.5, 0.5, lines, 'HorizontalAlignment', 'center', 'FontName', S.font, 'FontSize', 11, 'Color', S.ink2);
end
