function k = after_1h(sol)
% AFTER_1H  첫 epoch 부터 1 시간이 지난 epoch (N×1 논리). PPP 시계열의 자동 세로축을 정할 때만 쓴다: 수렴 전의 큰 오차에 맞추면 수렴 뒤의 mm~cm 변화가 한 줄로 보인다.
% 자료가 2 시간보다 짧거나 사용자가 구간을 고른 결과(cut_result)면 모두 true. 통계에는 쓰지 않는다 (통계의 구간은 GUI 의 분석 구간).
t = (sol.week(:) - sol.week(1)) * 604800 + sol.tow(:) - sol.tow(1);
k = true(size(t)); if t(end) >= 7200 && ~isfield(sol, 'cut'), k = t >= 3600; end
end
