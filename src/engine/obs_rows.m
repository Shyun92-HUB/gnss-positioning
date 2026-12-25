function T = obs_rows(i, sat, snr, L, sl, src, sv, rr, mask, rcv)
% OBS_ROWS  수신기 하나의 한 epoch 의 관측 상태: 위성별·주파수별 신호 세기와 사이클 슬립.
%
%   T = obs_rows(i, sat, snr, L, sl, src, sv, rr, mask, rcv)
%   입력: i - epoch 번호,  sat - n×1 위성 번호,  snr - n×nf [dBHz] (관측 파일의 S??),  L - n×nf 위상 (있는지만 본다),
%         sl - n×nf 슬립 여부, src - n×1 원인 (detect_slip: 1 LLI, 2 GF, 3 공백, 4 MW). 슬립을 검사하지 않으면 둘 다 [],
%         sv - 위성 위치 (rs n×3, ok),  rr - 1×3 수신기 위치 [m] (고도각용이라 근사 좌표도 된다),
%         mask - 고도각 마스크 [rad],  rcv - 1 이동국, 2 기준국
%   출력: T - [epoch, sat, 주파수 순번, 고도각, 방위각 [rad], SNR (없으면 NaN), rcv, 슬립 원인 (0 없음)]
% 잔차에 붙이지 않고 따로 모으는 이유: 이중차분 잔차에는 기준 위성과 기준국의 행이 없고, 슬립을 확인하느라 위상을 뺀 위성도 없다.
%   그런 관측이 고정이 안 되는 까닭을 살필 때 필요하므로, 마스크보다 높은 위성을 모두 남긴다.
T = zeros(0, 8);
if numel(rr) ~= 3 || ~all(isfinite(rr)) || norm(rr) < 1e6, return; end      % 위치를 아직 모른다
[az, el] = sat_azel(sv.rs, rr(:)');
snr(~(snr > 0)) = NaN;                                                      % 0 = 기록 없음
[k, f] = find((isfinite(snr) | (isfinite(L) & L ~= 0)) & sv.ok(:) & el >= mask);
k = k(:); f = f(:); j = sub2ind(size(snr), k, f);
c = zeros(numel(k), 1); if ~isempty(sl), c = src(k) .* sl(j); end
T = [repmat(i, numel(k), 1), sat(k), f, el(k), az(k), snr(j), repmat(rcv, numel(k), 1), c(:)];
end
