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
%
% 다중 GNSS (RTKLIB 2.4.3 pntpos prange·satexclude, ephemeris var_uraeph 와 같은 규칙):
%   .tgd  "첫 주파수 단일 신호"의 군지연 [s]: 측정 모델에서 dts - tgd 로 쓴다.
%         GPS·QZSS: TGD (L1).  Galileo: 궤도력 시계 기준에 맞는 BGD
%           I/NAV(E1/E5b 시계) → BGD E5b/E1 (tgd2),  F/NAV(E1/E5a 시계) → BGD E5a/E1 (tgd)
%         기본(nav.gal_bgd = 'selected')은 위치·시계에 쓴 궤도력과 같은 레코드의 BGD 를 쓴다.
%         RTKLIB 2.4.3 gettgd 는 위성의 "첫 번째" 궤도력(전송시각 ttr 이 가장 이른 레코드, 같으면 toe 가
%         이른 것)의 값을 쓴다. SEJN 2026-335 에서는 그 레코드가 30기 모두 I/NAV 라 같은 BGD(E1,E5b) 이지만
%         하루 중 가장 이른 값이다. BGD 는 같은 I/NAV 안에서도 하루 최대 1.2 ns (0.35 m) 바뀐다.
%         기본은 고른 레코드(같은 시각) 값이고, RTKLIB 과 똑같이 맞춰 비교할 때만
%         nav.gal_bgd = 'rtklib' (cfg.nav_compat = "rtklib" → nav_rtklib_uniq) 를 쓴다.
%         검증 (README 7.11.6): BGD 를 빼면 E1 잔차 RMS 0.83 → 1.61 m. 고른 레코드와 첫 레코드는 차이 없음.
%         BeiDou: TGD1 (B1I/B3I). 방송 위성시계가 B3I 기준이라 B1I 의사거리에는 dts − TGD1.
%   .var  GPS·QZSS·BeiDou: URA 지수 분산 (ura_variance).  Galileo: SISA 분산 (sisa_variance)
%   .health  QZSS 는 비트 0(LEX/L6 건강)을 무시한다. Galileo 는 E1·E5a·E5b 어느 비트든 0 이 아니면 제외.
%   GLONASS: 상태벡터 궤도력(nav.geph, select_geph, geph2posclk). .geph_idx 에 고른 행, .eph_idx 는 0.
%     .tgd = 0, .var = 5² m² (RTKLIB ERREPH_GLO), .health = 건강 플래그.

C = gnss_const();
sat = sat(:); P = P(:);
N = numel(sat);
wk = week(:) .* ones(N, 1);
tt = tow_rx(:) .* ones(N, 1) - P / C.c;
[wk, tt] = norm_time(wk, tt);

% 궤도력 선택은 RTKLIB satposs 와 같이 "수신 epoch 시각"(teph) 기준. 송신 시각(≈ 0.07 s 전)으로
% 고르면 정각 epoch 에서 다른 궤도력이 뽑혀 RTKLIB 과 위치가 수십 cm 달라진다.
gal_nav = 'inav'; if isfield(nav, 'gal_nav'), gal_nav = nav.gal_nav; end
idx = select_eph(nav.eph, sat, week, tow_rx, [], gal_nav);
idx(isnan(P)) = 0;
% GLONASS: 상태벡터 궤도력 (nav.geph) 에서 따로 고른다
isR = sat_sys(sat) == 'R';
gidx = zeros(N, 1);
if any(isR) && isfield(nav, 'geph') && ~isempty(nav.geph.sat)
    gidx(isR) = select_geph(nav.geph, sat(isR), week, tow_rx);
    gidx(isnan(P)) = 0;
end
idx(isR) = 0;

% 2) 위성 시계 다항식으로 송신 시각 보정 (상대론 항 제외 — RTKLIB ephclk 와 동일)
[~, d0, r0] = eph2posclk(nav.eph, idx, wk, tt);
dt_poly = d0 - r0;
if any(gidx)
    [~, dg] = geph2posclk(nav.geph, gidx, wk, tt);
    dt_poly(gidx > 0) = dg(gidx > 0);       % GLONASS 시계는 상대론 항을 따로 두지 않는다
end
dt_poly(isnan(dt_poly)) = 0;
[wk, tt] = norm_time(wk, tt - dt_poly);

% 3) 위치·시계, 4) 수치미분 속도
dt_fd = 1e-3;
[rs,  dts]  = eph2posclk(nav.eph, idx, wk, tt);
[rs2, dts2] = eph2posclk(nav.eph, idx, wk, tt + dt_fd);
if any(gidx)
    g = gidx > 0;
    [rg,  dg]  = geph2posclk(nav.geph, gidx, wk, tt);
    [rg2, dg2] = geph2posclk(nav.geph, gidx, wk, tt + dt_fd);
    rs(g, :) = rg(g, :); dts(g) = dg(g); rs2(g, :) = rg2(g, :); dts2(g) = dg2(g);
end

sv.rs = rs;
sv.vs = (rs2 - rs) / dt_fd;
sv.dts = dts;
sv.ddts = (dts2 - dts) / dt_fd;
sv.week = wk;
sv.tow = tt;
sv.eph_idx = idx;
sv.tgd = nan(N, 1); sv.var = nan(N, 1); sv.health = nan(N, 1);
has = idx > 0;
% 군지연을 꺼낼 레코드: 기본은 고른 궤도력. RTKLIB 흉내(nav.gal_bgd = 'rtklib')면 모든 시스템에서
%   위성의 첫 레코드 (RTKLIB gettgd 는 시스템을 가리지 않고 첫 레코드를 쓴다. GPS 는 TGD 가 하루 내내
%   같아 차이가 없고, Galileo BGD·BeiDou TGD1 은 레코드마다 바뀔 수 있다)
itg = idx;
rtk_tgd = isfield(nav, 'gal_bgd') && strcmpi(nav.gal_bgd, 'rtklib');
if rtk_tgd && any(has), itg(has) = first_eph(nav.eph, sat(has)); end
sv.tgd(has)    = nav.eph.tgd(itg(has));
sv.var(has)    = ura_variance(nav.eph.sva(idx(has)));
sv.health(has) = nav.eph.health(idx(has));
ssys = sat_sys(sat);
isE = has & ssys == 'E';
if any(isE)
    ib = itg(isE);
    if strcmpi(gal_nav, 'fnav')
        sv.tgd(isE) = nav.eph.tgd(ib);
    else
        sv.tgd(isE) = nav.eph.tgd2(ib);
    end
    sv.var(isE) = sisa_variance(nav.eph.sva(idx(isE)));
end
isJ = has & ssys == 'J';
sv.health(isJ) = bitand(uint32(sv.health(isJ)), uint32(hex2dec('FE')));
% GLONASS: 군지연 없음 (L1 C/A 의 τn 이 곧 G1 기준 시계), 궤도·시계 분산 5² m² (RTKLIB ERREPH_GLO)
sv.geph_idx = gidx;
g = gidx > 0;
sv.tgd(g) = 0;
sv.var(g) = 5.0^2;
if any(g), sv.health(g) = nav.geph.svh(gidx(g)); end
has = has | g;
sv.ok = has & sv.health == 0 & all(isfinite(rs), 2) & isfinite(dts);
end

function ib = first_eph(eph, sats)
% RTKLIB gettgd 모사: 위성마다 (ttr, toe) 가 가장 이른 레코드 (uniqnav 정렬 후 첫 레코드)
ib = zeros(numel(sats), 1);
for k = 1:numel(sats)
    r = find(eph.sat == sats(k));
    key = [eph.week(r) * 604800 + eph.ttr(r), eph.week(r) * 604800 + eph.toe(r)];
    [~, o] = sortrows(key);
    ib(k) = r(o(1));
end
end

function [w, t] = norm_time(w, t)
% tow 를 [0, 604800) 으로 정규화 (주 경계 근처의 송신 시각 처리)
c = floor(t / 604800);
w = w + c;
t = t - c * 604800;
end
