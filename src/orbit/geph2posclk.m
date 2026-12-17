function [rs, dts] = geph2posclk(geph, idx, week, tow)
% GEPH2POSCLK  GLONASS 방송 궤도력(상태벡터)으로 위성 위치와 시계를 계산한다.
%
%   [rs, dts] = geph2posclk(geph, idx, week, tow)
%   입력: geph - read_rinex_nav 의 nav.geph,  idx - N×1 레코드 행 (0 = 없음)
%         week, tow - N×1 (또는 스칼라) 계산 시각 [GPST]
%   출력: rs  - N×3 위성 위치 [m] (PZ-90.11, WGS84/ITRF 와 cm 수준 차이라 변환하지 않음)
%         dts - N×1 위성 시계오차 [s]. 없는 행은 NaN
%
% 시계 (GLONASS ICD 2008, RTKLIB geph2clk):
%   dts = −τn + γn·(t − tb)
%   GLONASS 방송 시계에는 궤도 이심률에 따른 상대론 항이 이미 들어 있다 → 따로 더하지 않는다.
%
% 궤도 (GLONASS ICD 부록 A.3.1.2, RTKLIB geph2pos): 기준 시각 tb 의 상태 [r, v] 를 지구고정 좌표계에서
%   운동방정식으로 t 까지 적분한다. 4차 Runge-Kutta, 한 걸음 최대 60 s (RTKLIB TSTEP).
%   r̈ = −μ/r³·r − (3/2)·J2·μ·a²/r⁵·[(1 − 5z²/r²)x, (1 − 5z²/r²)y, (3 − 5z²/r²)z]
%       + ωe²·[x, y, 0] + 2ωe·[ẏ, −ẋ, 0] + a_LS
%   마지막 두 항은 회전 좌표계의 원심력·코리올리 힘, a_LS 는 방송된 달·해 섭동 가속도(구간 내 상수).
%   상수(PZ-90): μ = 3.9860044e14, J2 = 1.0826257e-3, a = 6378136 m, ωe = 7.292115e-5 rad/s.
%
% 설계 이유: 방송 상태벡터는 30 분마다 오고 |t − tb| ≤ 15 분에서 쓰므로, 해석적 섭동 대신 짧은 수치적분이
%   ICD 가 정한 방법이다. 위성을 행으로 묶어 한꺼번에 적분한다 (걸음 수가 다르면 끝난 행은 멈춤).

C = gnss_const();
idx = idx(:);
N = numel(idx);
week = week(:) .* ones(N, 1); tow = tow(:) .* ones(N, 1);
rs = nan(N, 3); dts = nan(N, 1);
ok = idx > 0;
if ~any(ok), return; end
k = idx(ok);
t = (week(ok) - geph.week(k)) * 604800 + (tow(ok) - geph.toe(k));     % t − tb [s]
dts(ok) = -geph.taun(k) + geph.gamn(k) .* t;

x = [geph.pos(k, :), geph.vel(k, :)];
acc = geph.acc(k, :);
TSTEP = 60;
while true
    act = abs(t) > 1e-9;
    if ~any(act), break; end
    h = sign(t(act)) .* min(abs(t(act)), TSTEP);
    x(act, :) = rk4(x(act, :), h, acc(act, :), C);
    t(act) = t(act) - h;
end
rs(ok, :) = x(:, 1:3);
end

function x = rk4(x, h, acc, C)
k1 = deq(x, acc, C);
k2 = deq(x + k1 .* (h / 2), acc, C);
k3 = deq(x + k2 .* (h / 2), acc, C);
k4 = deq(x + k3 .* h, acc, C);
x = x + (k1 + 2 * k2 + 2 * k3 + k4) .* (h / 6);
end

function xd = deq(x, acc, C)
% 운동방정식 (RTKLIB deq 와 같은 꼴)
r2 = sum(x(:, 1:3).^2, 2); r3 = r2 .* sqrt(r2);
w = C.omega_e_glo; w2 = w^2;
a = 1.5 * C.j2_glo * C.mu_glo * C.re_glo^2 ./ (r2 .* r3);
b = 5 * x(:, 3).^2 ./ r2;
c = -C.mu_glo ./ r3 - a .* (1 - b);
xd = [x(:, 4:6), ...
      (c + w2) .* x(:, 1) + 2 * w * x(:, 5) + acc(:, 1), ...
      (c + w2) .* x(:, 2) - 2 * w * x(:, 4) + acc(:, 2), ...
      (c - 2 * a) .* x(:, 3) + acc(:, 3)];
end
