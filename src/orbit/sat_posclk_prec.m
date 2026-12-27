function sv = sat_posclk_prec(week, tow_rx, sat, P, peph)
% SAT_POSCLK_PREC  정밀궤도·시계로 송신 시각의 위성 위치·속도·시계를 계산한다 (sat_posclk 의 정밀 제품판).
%
%   sv = sat_posclk_prec(week, tow_rx, sat, P, peph)
%   입력: week, tow_rx - 수신 시각 (RINEX epoch, GPST),  sat - N×1,  P - N×1 의사거리 [m]
%         peph - struct(sp3, clk, nint) (peph_posclk 참고)
%   출력: sv - sat_posclk 와 같은 필드
%         .rs  위성 질량중심(CoM) ECEF [m] (송신 시각)     .vs 속도 [m/s] (수치미분)
%         .dts 위성 시계 [s] = 정밀 시계 + 상대론 주기항     .rel 상대론 주기항 [s]
%         .ddts, .week, .tow (송신 시각), .ok,  .var 궤도·시계 오차 분산 [m²]
%         .tgd = 0 (정밀 시계는 C1W/C2W IF 기준, 코드 Bias는 측정 모델에서 OSB 로 처리)
%
% 송신 시각: t_tx = t_rx − P/c − dts(t_tx)    (sat_posclk 와 같은 순서, dts 는 한 번 갱신)
% 상대론 주기항 (IERS Conventions 2010 식 10.10, RTKLIB satposs 의 정밀궤도 경로와 같음):
%   Δt_rel = −2 (r · v) / c²
%   방송 시계 다항식은 이 항을 빼고 만들어 사용자가 F·e·√A·sin E 로 더한다(eph2posclk).
%   정밀 시계도 이 항을 포함하지 않으므로 같은 크기(최대 약 ±45 ns)를 더한다. 두 식은 케플러 궤도에서 같다.
% 위성 안테나 PCO (질량중심 → 위상중심)는 여기서 더하지 않는다: 주파수·위성 자세(태양 방향)에 따라
%   달라 측정 모델 단계에서 처리한다.
% 분산: CODE 최종 궤도 ≈ 2.5 cm, 시계 ≈ 75 ps (≈ 2.2 cm) (IGS 제품 정확도 표) → σ² = 0.025² + 0.022².
%   방송궤도 URA(약 2 m)와 비교하면 SPP 가중에서 사실상 0 에 가깝다.

C = gnss_const();
sat = sat(:); P = P(:); N = numel(sat);
wk = week(:) .* ones(N, 1);
tt = tow_rx(:) .* ones(N, 1) - P / C.c;
[wk, tt] = norm_time(wk, tt);
[~, d0] = peph_posclk(peph, sat, wk, tt);
d0(isnan(d0)) = 0;
[wk, tt] = norm_time(wk, tt - d0);
dt_fd = 1e-3;
[rs, dts, ok] = peph_posclk(peph, sat, wk, tt);
[rs2, dts2] = peph_posclk(peph, sat, wk, tt + dt_fd);
vs = (rs2 - rs) / dt_fd;
rel = -2 * sum(rs .* vs, 2) / C.c^2;
sv.rs = rs; sv.vs = vs;
sv.dts = dts + rel; sv.rel = rel;
sv.ddts = (dts2 - dts) / dt_fd;
sv.week = wk; sv.tow = tt;
sv.tgd = zeros(N, 1);
sv.var = (0.025^2 + 0.022^2) * ones(N, 1);
sv.health = zeros(N, 1);
sv.eph_idx = zeros(N, 1);
sv.ok = ok & isfinite(P) & all(isfinite(vs), 2);
end

function [w, t] = norm_time(w, t)
c = floor(t / 604800);
w = w + c;
t = t - c * 604800;
end
