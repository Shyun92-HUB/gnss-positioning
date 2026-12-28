function sys_legend(tl, g, name, col, S)
% SYS_LEGEND  시스템 색의 범례를 그래프 묶음의 제목 아래에 한 줄로 적는다 (● GPS  ● Galileo …).
%   tl - tiledlayout,  g - 그린 시스템 ('GEJCR' 의 몇 번째),  name, col - sys_style 의 이름과 색
% 그래프 안에 두면 수만 개의 점에 묻혀 읽을 수 없고, 바깥에 둔 legend 는 창 크기에 따라 벌어지거나 잘린다. 그래서 글자로 적는다.
% 시스템이 하나면 적지 않는다. 두 결과를 나란히 볼 때는 양쪽 그래프의 높이가 맞도록 하나여도 적는다.
two = isa(tl.Parent, 'matlab.graphics.layout.TiledChartLayout');
if isempty(g) || (isscalar(g) && ~two), return; end
t = arrayfun(@(k) sprintf('{\\color[rgb]{%.3f %.3f %.3f}●} %s', col(k, :), name{k}), g, 'UniformOutput', false);
subtitle(tl, strjoin(t, repmat(' ', 1, 4 - 2 * two)), 'Interpreter', 'tex', 'FontName', S.font, 'FontSize', 9 - two, 'Color', S.ink);
end
