function sat_ticks(ax, sat)
% SAT_TICKS  위성별 막대의 가로축: 위성 이름을 세로로 적는다. 자리가 모자라면 겹치지 않게 몇 개씩 건너뛰어 적는다.
%   sat - 위성 번호 (막대 순서)
n = numel(sat);
nc = ax.Parent.GridSize(2);                                         % 가로로 놓인 칸 수: 코드와 위상이 나란하면 2,
if isa(ax.Parent.Parent, 'matlab.graphics.layout.TiledChartLayout'), nc = nc * ax.Parent.Parent.GridSize(2); end      % 결과 두 개까지 나란하면 4
room = floor(60 / nc) - 1.5 * nc * (nc > 1);                             % 겹치지 않게 적을 수 있는 이름 수 (기본 창 크기 기준. 칸이 나뉘면 세로축 글자 자리만큼 더 준다)
k = 1:ceil(n / room):n;
xlim(ax, [0.3, n + 0.7]); xticks(ax, k); xticklabels(ax, sat_str(sat(k))); xtickangle(ax, 90);
ax.XAxis.FontSize = 8; ax.XAxis.TickLength = [0 0];
end
