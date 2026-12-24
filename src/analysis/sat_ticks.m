function sat_ticks(ax, sat)
% SAT_TICKS  위성별 막대의 가로축: 위성 이름을 세로로 적는다. 자리가 모자라면 겹치지 않게 몇 개씩 건너뛰어 적는다.
%   sat - 위성 번호 (막대 순서)
n = numel(sat);
room = 60;                                                          % 한 줄에 겹치지 않게 적을 수 있는 이름 수
if isa(ax.Parent.Parent, 'matlab.graphics.layout.TiledChartLayout'), room = 40; end      % 결과 두 개를 나란히 볼 때는 폭이 절반
k = 1:ceil(n / room):n;
xlim(ax, [0.3, n + 0.7]); xticks(ax, k); xticklabels(ax, sat_str(sat(k))); xtickangle(ax, 90);
ax.XAxis.FontSize = 8; ax.XAxis.TickLength = [0 0];
end
