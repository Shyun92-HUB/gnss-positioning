function e = ppp_est(sol)
% PPP_EST  PPP 가 위치와 함께 추정한 상태의 평균과 표준편차. 요약 글(ppp_est_lines)과 GUI 의 표가 함께 쓴다.
%
%   e = ppp_est(sol)      % sol: run_ppp 의 해 (또는 read_sol_csv)
%   출력: e.ztd, e.zwd - 천정 대류권 지연과 그중 습윤지연 [m],  e.clk - 수신기 시계 c·dtr [m]   (각각 1×2: 평균, 표준편차)
%         e.isb - 시스템 간 Bias [m] (행 = sol.isb_sys 의 시스템, 열 = 평균, 표준편차)
%   저장하지 않은 예전 결과면 ztd, zwd 는 NaN, isb 는 빈 배열.
% 넣은 해의 모든 유효 epoch 으로 계산한다. 수렴 전의 값을 빼려면 GUI 에서 분석 구간을 고른다 (cut_result).
% 표준편차는 값이 시간에 따라 변한 크기이며, 추정의 불확실도가 아니다.
v = sol.valid(:);
ms = @(x) [mean(x(v), 'omitnan'), std(x(v), 'omitnan')];
e.ztd = [NaN NaN]; e.zwd = [NaN NaN]; e.isb = zeros(0, 2); e.clk = ms(sol.clk);
if isfield(sol, 'ztd'), e.ztd = ms(sol.ztd); e.zwd = ms(sol.zwd); end
if isfield(sol, 'isb_sys'), for j = 1:numel(sol.isb_sys), e.isb(j, :) = ms(sol.isb(:, j)); end, end
end
