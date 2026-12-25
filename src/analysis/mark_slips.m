function s = mark_slips(ax, res, sat, sol, info, S)
% MARK_SLIPS  위성 하나의 시계열 칸들에 사이클 슬립 시각을 세로선으로 긋는다 (실선 이동국, 점선 기준국).
%   출력 s - 부제에 덧붙일 설명 (슬립이 없거나 정보가 없으면 '').  info.slips 가 거짓이면 긋지 않는다.
%   신호 끊김(공백)은 점이 비어 보이므로 긋지 않는다
s = '';
if ~isfield(res, 'obs_tab') || (isfield(info, 'slips') && ~info.slips), return; end
q = res.obs_tab; t = ((sol.week - info.w0) * 604800 + sol.tow - info.tow0) / 3600;
st = {'-', ':'}; w = {'이동국 %d (실선)', '기준국 %d (점선)'}; p = {};
for m = 1:2
    e = unique(q.epoch(q.sat == sat & q.rcv == m & ismember(q.slip, [1 2 4])));
    if isempty(e), continue; end
    for j = 1:numel(ax), xline(ax(j), t(e), st{m}, 'Color', S.series(8, :), 'Alpha', 0.45, 'LineWidth', 0.8, 'HandleVisibility', 'off'); end
    p{end + 1} = sprintf(w{m}, numel(e)); %#ok<AGROW>
end
if ~isempty(p), s = ['세로선: 사이클 슬립 ' strjoin(p, ', ')]; end
end
