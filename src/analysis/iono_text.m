function t = iono_text(sol)
% IONO_TEXT  RTK 에서 전리층 상태를 추정한 epoch 의 비율 문구 (rtk.iono)
q = 100 * mean(sol.ion_on(sol.valid)); t = sprintf('epoch 의 %.0f%% 에서 추정', q);
if ~(q > 0), t = '추정 안 함'; elseif q == 100, t = '추정'; end
end
