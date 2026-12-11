function sv = sat_posclk(week, tow_rx, sat, P, nav)
% SAT_POSCLK  관측 시각과 의사거리로 신호 송신 시각을 구하고, 그 시각의 위성 위치·속도·시계를 계산.
%
%   sv = sat_posclk(week, tow_rx, sat, P, nav)
%   입력: week, tow_rx - 수신 시각(수신기 시계 기준, RINEX epoch) [GPST]
%         sat - N×1 위성번호,  P - N×1 의사거리 [m],  nav - read_rinex_nav 결과
%   출력: sv (각 필드 N×1 또는 N×3)
%         .rs   위성 위치 (송신 시각의 ECEF) [m]       .vs   위성 속도 [m/s] (수치미분)
%         .dts  위성 시계오차 [s] (상대론 포함, TGD 제외)  .ddts 시계 드리프트 [s/s]
%         .tgd  TGD [s],  .var  궤도·시계 오차 분산 [m²] (URA),  .health
%         .week, .tow  송신 시각,  .eph_idx  사용한 궤도력 행,  .ok  사용 가능 여부
%
% 송신 시각 (RTKLIB satposs 와 같은 순서):
%   1) t_tx = t_rx - P/c                 P/c ≈ 0.067~0.086 s (전파시간 + 시계오차 포함)
%   2) t_tx ← t_tx - dt_poly(t_tx)       위성 시계 다항식으로 "위성 시각 → GPS 시각" 보정
%   3) rs, dts = eph2posclk(t_tx)
%   - 수신기 시계오차 dtr 은 아직 모르지만 P 안에 c·dtr 로 들어 있으므로 t_rx - P/c 에 자동 반영된다
%     (P = ρ + c(dtr - dts) + ... 이므로 t_rx - P/c ≈ t_rx - ρ/c - dtr + dts). 남는 오차는 대기지연/c 로
%     수십 ns → 위성 이동 ~0.1 mm 수준이라 무시 가능.
%   - 지구 자전(Sagnac)은 여기서가 아니라 geodist 에서 보정한다. rs 는 "송신 시각의 ECEF" 이고,
%     수신 시각의 ECEF 로 돌리는 것은 기하거리 계산의 일부로 처리한다.
%   - 속도는 1 ms 뒤 위치와의 차분으로 구한다 (해석해보다 단순, 정확도 mm/s 수준으로 충분).
%
% 사용 불가(ok=false): 궤도력 없음, health ≠ 0, 의사거리 없음.

C = gnss_const();
sat = sat(:); P = P(:);
N = numel(sat);
wk = week(:) .* ones(N, 1);
tt = tow_rx(:) .* ones(N, 1) - P / C.c;
[wk, tt] = norm_time(wk, tt);

% 궤도력 선택은 RTKLIB satposs 와 같이 "수신 epoch 시각"(teph) 기준. 송신 시각(≈ 0.07 s 전)으로
% 고르면 정각 epoch 에서 다른 궤도력이 뽑혀 RTKLIB 과 위치가 수십 cm 달라진다.
idx = select_eph(nav.eph, sat, week, tow_rx);
idx(isnan(P)) = 0;

% 2) 위성 시계 다항식으로 송신 시각 보정 (상대론 항 제외 — RTKLIB ephclk 와 동일)
[~, d0, r0] = eph2posclk(nav.eph, idx, wk, tt);
dt_poly = d0 - r0;
dt_poly(isnan(dt_poly)) = 0;
[wk, tt] = norm_time(wk, tt - dt_poly);

% 3) 위치·시계, 4) 수치미분 속도
dt_fd = 1e-3;
[rs,  dts]  = eph2posclk(nav.eph, idx, wk, tt);
[rs2, dts2] = eph2posclk(nav.eph, idx, wk, tt + dt_fd);

sv.rs = rs;
sv.vs = (rs2 - rs) / dt_fd;
sv.dts = dts;
sv.ddts = (dts2 - dts) / dt_fd;
sv.week = wk;
sv.tow = tt;
sv.eph_idx = idx;
sv.tgd = nan(N, 1); sv.var = nan(N, 1); sv.health = nan(N, 1);
has = idx > 0;
sv.tgd(has)    = nav.eph.tgd(idx(has));
sv.var(has)    = ura_variance(nav.eph.sva(idx(has)));
sv.health(has) = nav.eph.health(idx(has));
sv.ok = has & sv.health == 0 & all(isfinite(rs), 2) & isfinite(dts);
end

function [w, t] = norm_time(w, t)
% tow 를 [0, 604800) 으로 정규화 (주 경계 근처의 송신 시각 처리)
c = floor(t / 604800);
w = w + c;
t = t - c * 604800;
end
