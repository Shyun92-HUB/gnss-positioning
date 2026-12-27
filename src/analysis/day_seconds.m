function [t, day0] = day_seconds(sol)
% DAY_SECONDS  원점(어느 날의 0 시, GPST)부터 잰 epoch 의 시각 [s]. 자정을 넘으면 86400 보다 크다.
%   [t, day0] = day_seconds(sol)      % t: N×1,  day0: 원점 [week, tow]
% 원점은 첫 epoch 이 있는 날. 화면은 두 결과의 원점을 맞추거나 (align_days) 구간의 첫날로 옮기려고 sol.day0 에 따로 적는다.
if isfield(sol, 'day0'), day0 = sol.day0; else, day0 = [sol.week(1), floor(sol.tow(1) / 86400) * 86400]; end
t = (sol.week(:) - day0(1)) * 604800 + sol.tow(:) - day0(2);
end
