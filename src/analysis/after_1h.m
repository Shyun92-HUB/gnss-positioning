function [k, on] = after_1h(sol)
% AFTER_1H  첫 epoch 부터 1 시간이 지난 epoch. PPP 의 수렴 전 값을 통계에서 뺄 때 쓴다 (ppp_est, compare_results, write_outputs).
%   k - N×1 논리,  on - 뺐는지. 자료가 2 시간보다 짧으면 빼지 않는다 (k 는 모두 true)
% 수렴한 때가 아니라 1 시간으로 정한 이유: 수렴 시간은 결과마다 달라, 두 결과를 같은 구간으로 비교할 수 없다.
t = (sol.week(:) - sol.week(1)) * 604800 + sol.tow(:) - sol.tow(1);
on = t(end) >= 7200; k = true(size(t)); if on, k = t >= 3600; end
end
