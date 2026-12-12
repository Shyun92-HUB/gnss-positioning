function [x, info] = bancroft(rs, pr)
% BANCROFT  의사거리로부터 수신기 위치·시계를 초기값 없이 닫힌 형태로 구한다 (Bancroft, 1985).
%
%   [x, info] = bancroft(rs, pr)
%   입력: rs - N×3 위성 위치 (송신 시각의 ECEF) [m]   (sat_posclk 의 sv.rs)
%         pr - N×1 위성 시계를 보정한 의사거리 P + c·dts [m]
%   출력: x    - 4×1 [수신기 위치 ECEF (m); c·dtr (m)]  (실패 시 NaN)
%         info - ok, status('ok'|'lack'|'complex'), roots(2×4 두 근), pick(고른 근 번호),
%                disc(판별식 / 4A₂² 의 부호 확인용)
%
% 유도:
%   의사거리식 (대기·잡음 무시)  P_i = |s_i − r| + b,   b = c·dtr
%   ⇔ (P_i − b)² = |s_i − r|²
%   4차원 로렌츠 내적 ⟨a, c⟩ = a₁c₁ + a₂c₂ + a₃c₃ − a₄c₄ (= aᵀ M c, M = diag(1,1,1,−1)) 을 쓰면
%   B_i = [s_iᵀ, P_i], y = [rᵀ, b] 에 대해
%     |s_i − r|² − (P_i − b)² = ⟨B_i,B_i⟩ − 2⟨B_i,y⟩ + ⟨y,y⟩ = 0
%   a_i = ⟨B_i,B_i⟩/2,  Λ = ⟨y,y⟩/2 로 두면 위성마다 선형식  ⟨B_i, y⟩ = a_i + Λ
%   행렬로 B M y = a + Λ·1  →  y = M B⁺(a + Λ·1) = v + Λ u,   u = M B⁺ 1,  v = M B⁺ a
%     (B⁺: N = 4 이면 역행렬, N > 4 이면 최소제곱 해 — MATLAB '\')
%   Λ 의 정의 Λ = ⟨y,y⟩/2 에 대입하면 Λ 에 대한 2차 방정식:
%     ⟨u,u⟩ Λ² + 2(⟨u,v⟩ − 1) Λ + ⟨v,v⟩ = 0
%   두 근 중 지구 표면(|r| ≈ 6371 km)에 가까운 해를 고른다 (다른 근은 보통 지구 반대편/우주 공간).
%
% 지구 자전(Sagnac): 송신 시각 ECEF 의 rs 를 수신 시각 ECEF 로 돌린다 (geodist 와 같은 효과).
%   회전각 ωe·τ, τ = (P − b)/c. b 를 모르므로 b = 0 으로 한 번 풀고, 얻은 b 로 다시 한 번 푼다.
%   (수신기 시계 1 ms 를 모르면 회전각 오차 7e-8 rad → 위성 위치 약 2 m. 두 번째 풀이에서 해소)
%
% 설계 이유:
%   - 반복도 초기값도 필요 없어서, 첫 epoch 나 직전 해가 없을 때(콜드 스타트) Gauss–Newton 의
%     초기값으로 쓴다. 대기 지연을 무시하므로 해는 수~수십 m 오차가 있지만, 이후 LSQ 가 1~3 회 만에 수렴.
%   - N > 4 에서 B⁺ 를 쓰는 해는 "가중 LSQ 최적해" 가 아니다 (선형화한 식의 비가중 LSQ). 그래서
%     최종 해가 아니라 초기값으로만 쓴다.
%   - 지구 중심(0)에서 출발하는 Gauss–Newton 도 수렴하지만, 첫 반복에서 고도각·대기 보정을 계산할 수
%     없고 반복 횟수가 많다. Bancroft 초기값이면 첫 반복부터 고도각 마스크·대기 보정이 정상 적용된다.
% 참고: S. Bancroft, "An Algebraic Solution of the GPS Equations", IEEE TAES 21(1), 1985;
%       K. Borre & G. Strang, "Algorithms for Global Positioning", 2012.

C = gnss_const();
pr = pr(:);
n = numel(pr);
x = nan(4, 1);
info = struct('ok', false, 'status', 'lack', 'roots', nan(2, 4), 'pick', 0, 'disc', NaN);
if n < 4 || size(rs, 1) ~= n
    return;
end
M = diag([1 1 1 -1]);
lor = @(a, c) sum((a * M) .* c, 2);       % 행별 로렌츠 내적
R_earth = 6371e3;                          % 평균 지구 반지름 (근 선택용)

b = 0;
for pass = 1:2
    th = C.omega_e * (pr - b) / C.c;       % 전파 시간 동안의 지구 회전각
    rsr = [cos(th) .* rs(:, 1) + sin(th) .* rs(:, 2), ...
          -sin(th) .* rs(:, 1) + cos(th) .* rs(:, 2), rs(:, 3)];
    B = [rsr, pr];
    a = 0.5 * lor(B, B);
    u = (M * (B \ ones(n, 1)))';
    v = (M * (B \ a))';
    A2 = lor(u, u); A1 = 2 * (lor(u, v) - 1); A0 = lor(v, v);
    disc = A1^2 - 4 * A2 * A0;
    info.disc = disc / (4 * A2^2);
    if disc < 0
        % 잡음이 커서 판별식이 음수가 되는 경우: 실수부(중근 근사)를 사용
        info.status = 'complex';
        disc = 0;
    end
    lam = (-A1 + [1; -1] * sqrt(disc)) / (2 * A2);
    Y = [v + lam(1) * u; v + lam(2) * u];
    [~, k] = min(abs(sqrt(sum(Y(:, 1:3).^2, 2)) - R_earth));
    x = Y(k, :)';
    b = x(4);
    info.roots = Y; info.pick = k;
end
info.ok = all(isfinite(x));
if info.ok && ~strcmp(info.status, 'complex'), info.status = 'ok'; end
end
