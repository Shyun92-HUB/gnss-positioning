function [rs, dts, ok, info] = peph_posclk(peph, sat, week, tow)
% PEPH_POSCLK  정밀궤도(SP3)·정밀시계(CLK) 보간으로 위성 질량중심 위치와 시계를 계산한다.
%
%   [rs, dts, ok, info] = peph_posclk(peph, sat, week, tow)
%   입력: peph - struct: sp3 (read_sp3), clk (read_rinex_clk, 없으면 [] → SP3 시계 사용),
%                        nint (보간 차수, 기본 10 = 11점 Lagrange, RTKLIB NMAX 와 같음)
%         sat  - N×1 위성번호,  week, tow - 계산 시각 (스칼라 또는 N×1, GPST)
%   출력: rs  - N×3 위성 질량중심(CoM) ECEF [m] (시각 t 의 ECEF)
%         dts - N×1 위성 시계 [s] (상대론 주기항 미포함 → 호출 쪽에서 −2 r·v/c² 를 더함)
%         ok  - N×1 계산 가능 여부,  info.clk_src (1 CLK, 2 SP3)
%
% 위치 보간 (RTKLIB pephpos 와 같은 방법):
%   t 에 가장 가까운 nint+1 개 epoch t_j 를 고르고 (경계에서는 한쪽으로 밀어 창을 유지),
%   각 위치를 지구 자전만큼 돌린 뒤 Lagrange 다항식으로 τ = 0 에서 평가한다:
%     τ_j = t_j − t,   p̃_j = R_z(ω_e τ_j) p_j   (t_j 의 ECEF 를 t 의 ECEF 기준 관성계 좌표로)
%     p(t) = Σ_j p̃_j Π_{k≠j} (0 − τ_k)/(τ_j − τ_k)
%   이유: ECEF 좌표는 지구 자전 때문에 시간에 대해 더 굽은 곡선이 된다. 관성계에 가까운 좌표로 돌려 보간한다.
%   다만 11점(차수 10)에서는 회전 보정 유무 차이가 0.01 mm 미만이었다 (test_peph, 15분 간격 G05).
%   보간 오차는 15분 간격에서도 최대 3.4 mm, RMS 0.7 mm → 실제 5분 간격에서는 더 작다.
% 시계 보간: 위성 시계는 위치처럼 매끄럽지 않고(주파수 잡음) 다항식 보간이 맞지 않으므로
%   앞뒤 두 epoch 선형 보간 (RTKLIB pephclk 와 같음).
%   60 s 간격으로 30 s 중간점을 보간하면 RMS 38 ps, 99% 162 ps (4.9 cm) → 관측 간격과 같은 30 s CLK 가 필요한 이유.
%   30 s 관측에서는 송신 시각이 CLK epoch 보다 약 0.07 s 앞일 뿐이라 보간 오차가 무시할 수준이다.
%   두 epoch 중 하나라도 없으면 사용 불가 (SP3 시계로 대신하지 않음: 간격이 5분이라 오차가 커서).
%   peph.clk 이 비어 있으면 SP3 시계를 같은 방식으로 선형 보간한다.
% 범위 밖(첫 epoch 이전, 마지막 epoch 이후) 시각은 ok = false (외삽하지 않음).

if ~isfield(peph, 'nint') || isempty(peph.nint), nint = 10; else, nint = peph.nint; end
C = gnss_const();
sp = peph.sp3;
sat = sat(:); N = numel(sat);
week = week(:) .* ones(N, 1); tow = tow(:) .* ones(N, 1);
rs = nan(N, 3); dts = nan(N, 1); ok = false(N, 1);
info.clk_src = zeros(N, 1);
ts = time_diff(week, tow, sp.week(1), sp.tow(1));          % SP3 첫 epoch 기준 시각
ne = numel(sp.ts);
for i = 1:N
    s = sat(i);
    if s < 1 || s > size(sp.pos, 2) || ts(i) < sp.ts(1) || ts(i) > sp.ts(end), continue; end
    % --- 위치: 가장 가까운 nint+1 점 창
    [~, j0] = min(abs(sp.ts - ts(i)));
    a = j0 - floor(nint / 2);
    a = min(max(a, 1), ne - nint);
    jj = a:a + nint;
    P = squeeze(sp.pos(jj, s, :));
    if any(~isfinite(P(:))), continue; end
    tau = sp.ts(jj) - ts(i);
    ang = C.omega_e * tau;
    Pr = [cos(ang) .* P(:, 1) - sin(ang) .* P(:, 2), sin(ang) .* P(:, 1) + cos(ang) .* P(:, 2), P(:, 3)];
    rs(i, :) = lagrange0(tau, Pr);
    % --- 시계: 선형 보간
    if isfield(peph, 'clk') && ~isempty(peph.clk)
        ck = peph.clk; tc = time_diff(week(i), tow(i), ck.week(1), ck.tow(1)); src = 1;
    else
        ck = sp; tc = ts(i); src = 2;
    end
    k = find(ck.ts <= tc + 1e-9, 1, 'last');
    if isempty(k), continue; end
    if abs(ck.ts(k) - tc) < 1e-9
        d = ck.clk(k, s);
    elseif k < numel(ck.ts)
        c1 = ck.clk(k, s); c2 = ck.clk(k + 1, s);
        d = c1 + (c2 - c1) * (tc - ck.ts(k)) / (ck.ts(k + 1) - ck.ts(k));
    else
        d = NaN;
    end
    if ~isfinite(d), rs(i, :) = NaN; continue; end
    dts(i) = d; ok(i) = true; info.clk_src(i) = src;
end
end

function p = lagrange0(tau, P)
% τ = 0 에서의 Lagrange 보간값 (P: n×3)
n = numel(tau); w = ones(n, 1);
for j = 1:n
    for k = [1:j - 1, j + 1:n]
        w(j) = w(j) * (0 - tau(k)) / (tau(j) - tau(k));
    end
end
p = w' * P;
end
