function ep = snr_drop(ep, obs, r)
% SNR_DROP  SNR 마스크에 걸린 위성의 의사거리·위상을 NaN 으로 바꾼다 (관측이 없는 위성과 같게 처리됨).
%   ep - 한 epoch 의 관측 (P, L: n×1, Pf, Lf: n×nf 가운데 있는 것),  obs.snr_bad - snr_mask 의 결과 (없으면 그대로),  r - ep 에 해당하는 obs 의 행
% 위성 위치 계산(의사거리로 송신 시각을 구함)과 사이클 슬립 검출이 끝난 뒤에 부른다.
if ~isfield(obs, 'snr_bad'), return; end
bad = obs.snr_bad(r);
if ~any(bad), return; end
for f = {'P', 'L', 'Pf', 'Lf'}
    if isfield(ep, f{1}), ep.(f{1})(bad, :) = NaN; end
end
end
