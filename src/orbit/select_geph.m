function idx = select_geph(geph, sat, week, tow, max_dtoe)
% SELECT_GEPH  GLONASS 위성마다 쓸 방송 궤도력(상태벡터) 레코드를 고른다.
%
%   idx = select_geph(geph, sat, week, tow, max_dtoe)
%   입력: geph - nav.geph,  sat - N×1 위성번호 (GLONASS 가 아닌 위성은 0),  week, tow - 시각 [GPST]
%         max_dtoe - 허용 |t − tb| [s] (기본 1800, RTKLIB MAXDTOE_GLO)
%   출력: idx - N×1 레코드 행 (없으면 0)
%
% 규칙 (RTKLIB 2.4.3 seleph 의 GLONASS 분기와 같음):
%   |t − tb| ≤ 1800 s 인 레코드 중 |t − tb| 가 가장 작은 것.
%   GLONASS 궤도력은 30분마다(hh:15, hh:45) 오므로 정각·30분 관측 epoch 는 앞뒤 두 레코드와 정확히 15분 떨어진다.
%   이때 RTKLIB 은 정렬 순서(프레임 시각 tof 오름차순)에서 뒤의 것, 즉 새 레코드를 쓴다 → 같게 맞춘다.
%   건강 여부는 여기서 보지 않는다 (sat_posclk 가 svh ≠ 0 이면 제외).

if nargin < 5 || isempty(max_dtoe), max_dtoe = 1800; end
sat = sat(:); N = numel(sat);
week = week(:) .* ones(N, 1); tow = tow(:) .* ones(N, 1);
idx = zeros(N, 1);
for k = 1:N
    cand = find(geph.sat == sat(k));
    if isempty(cand), continue; end
    dt = abs((geph.week(cand) - week(k)) * 604800 + geph.toe(cand) - tow(k));
    m = min(dt);
    if m > max_dtoe, continue; end
    tie = cand(dt <= m + 1e-6);
    [~, o] = max(geph.week(tie) * 604800 + geph.tof(tie));
    idx(k) = tie(o);
end
end
