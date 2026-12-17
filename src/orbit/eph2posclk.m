function [rs, dts, rel, Ek] = eph2posclk(eph, idx, week, tow)
% EPH2POSCLK  방송궤도력으로 위성의 ECEF 위치와 위성 시계오차를 계산한다 (GPS, IS-GPS-200).
%
%   [rs, dts, rel, Ek] = eph2posclk(eph, idx, week, tow)
%   입력: eph      - 궤도력 표, idx - N×1 행 번호(0 이면 결과 NaN)
%         week,tow - 계산 시각 (GPST, 스칼라 또는 N×1). 의사거리 모델에서는 "신호 송신 시각"
%   출력: rs  - N×3 위성 위치, 시각 t 의 ECEF [m]
%         dts - N×1 위성 시계오차 [s] = 시계 다항식 + 상대론 보정 (TGD 는 미포함)
%         rel - N×1 상대론 보정 항 [s] (진단용)
%         Ek  - N×1 이심근점이각 [rad]
%
% 궤도 (IS-GPS-200 Table 20-IV):
%   A  = (√A)^2,  n0 = √(μ/A^3),  tk = t - toe,  n = n0 + Δn
%   Mk = M0 + n·tk                              평균근점이각
%   Ek - e·sin(Ek) = Mk                          케플러 방정식 (Newton 반복)
%   vk = atan2(√(1-e²)·sinEk, cosEk - e)         진근점이각
%   Φk = vk + ω                                  위도인수
%   δu = Cus·sin2Φ + Cuc·cos2Φ,  δr = Crs·sin2Φ + Crc·cos2Φ,  δi = Cis·sin2Φ + Cic·cos2Φ
%   uk = Φk + δu,  rk = A(1 - e·cosEk) + δr,  ik = i0 + IDOT·tk + δi   (2배 주파수 섭동 보정)
%   x' = rk·cos uk,  y' = rk·sin uk                궤도면 좌표
%   Ωk = Ω0 + (Ω̇ - ωe)·tk - ωe·toe               승교점 경도 (지구 자전 반영 → ECEF)
%   x = x'cosΩk - y'cos ik sinΩk,  y = x'sinΩk + y'cos ik cosΩk,  z = y' sin ik
%
% 위성 시계:
%   dt_poly = af0 + af1·(t - toc) + af2·(t - toc)²
%     (RTKLIB eph2clk 처럼 t-toc 를 2회 반복 보정: 다항식 입력이 원래 위성시각 기준이기 때문,
%      영향은 1e-12 s 미만)
%   Δt_rel  = F·e·√A·sinEk,  F = -2√μ/c²         이심률에 의한 주기적 상대론 보정 (최대 약 ±45 ns)
%   dts = dt_poly + Δt_rel
%   TGD 는 신호(주파수)마다 다르게 적용되므로 여기서 빼지 않고 측정 모델에서 처리한다.
%   (L1 단일주파수: dts_L1 = dts - TGD, RTKLIB pntpos 의 P1 - c·TGD 와 동일)
%
% 설계 이유: N 개 위성을 한 번에 계산하도록 벡터화했다 (Python 에서는 numpy 로 그대로).
%   tk 는 time_diff 로 계산해 주 경계를 넘는 경우도 맞게 처리한다.
%
% 다중 GNSS (eph.sys): Galileo 는 같은 식에 시스템 상수만 바꾼다 (RTKLIB eph2pos 와 같음).
%   μ: GPS·QZSS 3.986005e14, Galileo 3.986004418e14.  ωe: 둘 다 7.2921151467e-5 rad/s
%   상대론 항 F 도 F = -2√μ/c² 로 시스템별 μ 를 쓴다.
%   BeiDou (BDS-SIS-ICD): μ = 3.986004418e14, ωe = 7.292115e-5. ωe·toe 항의 toe 는 BDT 주중 초(eph.toes).
%     GEO 위성(PRN 1–5, 59–63)은 Ωk = Ω0 + Ω̇·tk − ωe·toes 로 관성계형 좌표 r_GK 를 만든 뒤
%     r = Rz(ωe·tk)·Rx(−5°)·r_GK 로 바꾼다. GEO 는 경사각이 거의 0 이라 일반식의 Ω, ω 가 잘 정해지지
%     않으므로, 방송 궤도 요소를 5° 기울인 좌표계에서 정의하기 때문이다.

C = gnss_const();
N = numel(idx);
idx = idx(:);
rs = nan(N, 3); dts = nan(N, 1); rel = nan(N, 1); Ek = nan(N, 1);
ok = idx > 0;
if ~any(ok), return; end

k = idx(ok);
week = week(:) .* ones(N, 1);  week = week(ok);
tow  = tow(:)  .* ones(N, 1);  tow  = tow(ok);

% 시스템별 상수 (sys 열이 없으면 GPS 로 본다: 예전 표와의 호환)
mu = C.mu_gps * ones(numel(k), 1);
omg = C.omega_e * ones(numel(k), 1);
geo = false(numel(k), 1);
if isfield(eph, 'sys')
    isE = eph.sys(k) == 'E';
    mu(isE) = C.mu_gal;
    omg(isE) = C.omega_e_gal;
    isC = eph.sys(k) == 'C';
    mu(isC) = C.mu_bds;
    omg(isC) = C.omega_e_bds;
    geo = isC & (eph.prn(k) <= 5 | eph.prn(k) >= 59);   % BeiDou GEO (RTKLIB eph2pos 와 같은 PRN 구간)
end
if isfield(eph, 'toes'), toes = eph.toes(k); else, toes = eph.toe(k); end

A  = eph.sqrtA(k) .^ 2;
e  = eph.e(k);
tk = time_diff(week, tow, eph.week(k), eph.toe(k));
n  = sqrt(mu ./ A.^3) + eph.deln(k);
M  = eph.M0(k) + n .* tk;

% 케플러 방정식: f(E) = E - e sinE - M = 0,  Newton: E ← E - f/f',  f' = 1 - e cosE
E = M;
for it = 1:30
    dE = (E - e .* sin(E) - M) ./ (1 - e .* cos(E));
    E = E - dE;
    if max(abs(dE)) < 1e-14, break; end
end
sinE = sin(E); cosE = cos(E);

v   = atan2(sqrt(1 - e.^2) .* sinE, cosE - e);
phi = v + eph.omega(k);
s2 = sin(2 * phi); c2 = cos(2 * phi);
u  = phi + eph.cus(k) .* s2 + eph.cuc(k) .* c2;
r  = A .* (1 - e .* cosE) + eph.crs(k) .* s2 + eph.crc(k) .* c2;
ik = eph.i0(k) + eph.idot(k) .* tk + eph.cis(k) .* s2 + eph.cic(k) .* c2;

xp = r .* cos(u);
yp = r .* sin(u);
Om = eph.Omega0(k) + (eph.OmegaDot(k) - omg) .* tk - omg .* toes;
% BeiDou GEO: 궤도면 경도에 지구 자전을 넣지 않고 (관성계에 가까운 좌표) 계산한 뒤 회전한다
Om(geo) = eph.Omega0(k(geo)) + eph.OmegaDot(k(geo)) .* tk(geo) - omg(geo) .* toes(geo);

R = [xp .* cos(Om) - yp .* cos(ik) .* sin(Om), ...
     xp .* sin(Om) + yp .* cos(ik) .* cos(Om), ...
     yp .* sin(ik)];
if any(geo)
    % r_ECEF = Rz(ωe·tk) · Rx(−5°) · r_GK   (BDS-SIS-ICD 5.2.4.12)
    g = find(geo);
    sn = sin(omg(g) .* tk(g)); cs = cos(omg(g) .* tk(g));
    c5 = cosd(-5); s5 = sind(-5);
    xg = R(g, 1); yg = R(g, 2); zg = R(g, 3);
    R(g, :) = [ xg .* cs + yg .* sn * c5 + zg .* sn * s5, ...
               -xg .* sn + yg .* cs * c5 + zg .* cs * s5, ...
               -yg * s5 + zg * c5];
end
rs(ok, :) = R;

% 위성 시계
ts = time_diff(week, tow, eph.toc_week(k), eph.toc_tow(k));
tc = ts;
for it = 1:2
    tc = ts - (eph.af0(k) + eph.af1(k) .* tc + eph.af2(k) .* tc.^2);
end
dt_poly = eph.af0(k) + eph.af1(k) .* tc + eph.af2(k) .* tc.^2;
rel(ok) = (-2 * sqrt(mu) / C.c^2) .* e .* eph.sqrtA(k) .* sinE;   % GPS: = C.F_rel
dts(ok) = dt_poly + rel(ok);
Ek(ok) = E;
end
