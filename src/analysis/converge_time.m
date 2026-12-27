function [h, txt] = converge_time(sol, xyz)
% CONVERGE_TIME  PPP 의 수렴 시간: 3D 오차가 기준 아래로 내려가 자료 끝까지 계속 그 아래에 머물기 시작한 때.
%
%   [h, txt] = converge_time(sol, xyz)
%   입력: xyz - 이동국 기준 좌표 (1×3 ECEF). 정확한 좌표여야 뜻이 있다 (측위해의 평균에는 수렴 전의 오차가 들어간다)
%   출력: h   - 1×2, 첫 epoch 부터 걸린 시간 [h] (10 cm, 5 cm). 도달하지 못하면 NaN
%         txt - 화면과 요약에 쓰는 문구
% '처음 내려간 때' 로 하지 않는 이유: 수렴 전에도 오차가 기준 아래를 잠깐 지나가기 때문이다.
% 머문 시간이 1 시간보다 짧으면 수렴한 것으로 보지 않는다 (자료의 끝에서 우연히 작았던 것과 구분할 수 없다).
% 해가 없는 epoch 은 판단에서 뺀다.
THR = [0.10 0.05]; HOLD = 1;
h = nan(1, 2);
t = ((sol.week - sol.week(1)) * 604800 + sol.tow - sol.tow(1)) / 3600;
v = sol.valid(:) & all(isfinite(sol.x), 2);
d = vecnorm(sol.x - reshape(xyz, 1, 3), 2, 2); d = d(v); tv = t(v);
s = cell(1, 2);
for k = 1:2
    i = find(d >= THR(k), 1, 'last'); if isempty(i), i = 0; end
    if i < numel(d) && tv(end) - tv(i + 1) >= HOLD, h(k) = tv(i + 1); end
    s{k} = sprintf('%.0f cm 이내 %.2f시간', 100 * THR(k), h(k));
    if isnan(h(k)), s{k} = sprintf('%.0f cm 이내에 계속 머물지 않음', 100 * THR(k)); end
end
txt = ['수렴 시간: ' strjoin(s, ', ')];
if all(isnan(h)), txt = '수렴 시간: 3D 오차가 10 cm 이내에 계속 머물지 않음 (이동국 기준 좌표가 정확한지도 확인해 주세요)'; end
end
