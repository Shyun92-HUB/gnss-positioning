function style_axes(ax, S)
% STYLE_AXES  축 하나에 공통 스타일 적용 (옅은 격자, 회색 축과 테두리, 보조 글자색, 한글 글꼴).
set(ax, 'FontName', S.font, 'FontSize', S.font_size, 'XColor', S.ink2, 'YColor', S.ink2, ...
    'GridColor', S.grid, 'GridAlpha', 1, 'MinorGridColor', S.grid, 'Box', 'on', ...
    'TickDir', 'in', 'LineWidth', 0.6);
grid(ax, 'on');
ax.Title.Color = S.ink;
ax.Title.FontWeight = 'normal';
end
