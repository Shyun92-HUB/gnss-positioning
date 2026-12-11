function idx = select_eph(eph, sat, week, tow, max_dtoe)
% SELECT_EPH  각 위성에 대해 주어진 시각에 쓸 방송궤도력(행 번호)을 고른다.
%
%   idx = select_eph(eph, sat, week, tow)
%   idx = select_eph(eph, sat, week, tow, max_dtoe)
%   입력: eph      - read_rinex_nav 의 nav.eph 표
%         sat      - N×1 위성번호
%         week,tow - 시각 (스칼라 또는 N×1). RTKLIB satposs 와 같이 "수신 epoch 시각"(teph)
%         max_dtoe - |t - toe| 허용 최대값 [s] (기본 7201 = RTKLIB MAXDTOE 7200 + 1)
%   출력: idx      - N×1 eph 행 번호, 쓸 궤도력이 없으면 0
%
% 선택 규칙 (RTKLIB 2.4.3 seleph 와 동일): 같은 위성의 궤도력 중 |t - toe| 가 가장 작은 것.
%   - 동점(정각 epoch 에서 toe 가 1시간 전·후인 두 궤도력)은 RTKLIB 처럼 "나중에 전송된"
%     궤도력(ttr 이 큰 것, 같으면 toe 가 큰 것)을 고른다. RTKLIB 은 궤도력을 (ttr, toe) 순으로
%     정렬한 뒤 t <= tmin 조건으로 마지막 후보를 남기기 때문이다.
%     (RTKLIB 비교에서 이 규칙이 달라 정각 epoch 12개만 위치가 최대 0.44 m 달랐던 것을 맞춤)
%   - GPS 방송궤도력은 toe 기준 ±2 시간(적합구간 4 시간) 동안 유효하도록 만들어진다.
%     toe 에서 멀어질수록 다항식 외삽 오차가 커지므로 가장 가까운 toe 를 쓴다.
%   - 건강상태(health)는 여기서 거르지 않고 호출 쪽(sat_posclk)에서 위성을 제외한다.
%     "가장 가까운 궤도력이 unhealthy 이면 그 위성은 쓰지 않는다" 는 RTKLIB 동작과 맞추기 위함.
%   - 후처리이므로 ttr(전송시각) > t 인 "미래의" 궤도력도 허용한다(RTKLIB 기본 동작).
%     실시간 모사가 필요하면 ttr <= t 조건을 추가하면 된다.

if nargin < 5 || isempty(max_dtoe), max_dtoe = 7201; end
sat = sat(:);
N = numel(sat);
week = week(:) .* ones(N, 1);
tow  = tow(:)  .* ones(N, 1);
idx = zeros(N, 1);
for k = 1:N
    cand = find(eph.sat == sat(k));
    if isempty(cand), continue; end
    dt = abs(time_diff(eph.week(cand), eph.toe(cand), week(k), tow(k)));
    m = min(dt);
    if m > max_dtoe, continue; end
    tie = cand(dt <= m + 1e-6);
    if numel(tie) > 1
        % ttr 은 궤도력 주(week) 기준 주중 초 → 주 경계를 넘을 수 있어 연속 초로 비교
        key = [eph.week(tie) * 604800 + eph.ttr(tie), eph.week(tie) * 604800 + eph.toe(tie)];
        [~, o] = sortrows(key, [-1 -2]);
        idx(k) = tie(o(1));
    else
        idx(k) = tie;
    end
end
end
