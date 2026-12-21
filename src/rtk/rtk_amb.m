function [x, P, as, info] = rtk_amb(x, P, sm, ep, slip, t, dt, rc, as)
% RTK_AMB  단일차분 모호정수 상태 관리: 과정잡음, 슬립·장기 단절 시 재시작, 새 위성 초기화.
%
%   [x, P, as, info] = rtk_amb(x, P, sm, ep, slip, t, dt, rc, as)
%   입력: x, P  - EKF 상태·공분산 (예측 후, 측정 갱신 전)
%         sm    - state_map('rtk')
%         ep    - 이동국 epoch (sat, Pf, Lf, sp, base.sat/Pf/Lf)
%         slip  - max_sat×nf 논리: 이번 epoch 에 슬립(이동국·기준국 detect_slip 의 합)인 위성·주파수
%         t     - 이번 시각 [s] (연속),  dt - 직전 갱신 이후 시간 [s] (첫 epoch 0)
%         rc    - cfg.rtk (std_amb0 [cycle], prn_amb [cycle/√s], max_out_s)
%         as    - 모호정수 관리 상태 ([] 이면 초기화): act (max_sat×nf 활성), t (마지막 관측 시각), lock
%   출력: x, P, as,  info.n_init, n_reset (이번에 초기화·재시작한 상태 수), reset (재시작한 [sat f] 목록)
%
% 순서 (RTKLIB rtkpos udbias 와 같은 흐름):
%   1) 과정잡음: 활성 상태에 Q = prn_amb² · dt  (모호정수는 상수지만, 모델 오차 흡수용 아주 작은 잡음)
%   2) 재시작 (x = 0, P 의 행·열 = 0, 비활성): 슬립, 또는 max_out_s 보다 오래 관측 안 됨
%   3) 초기화 (비활성인데 양쪽에 코드·위상이 있는 위성):
%        N̄ = SDφ − SDP/λ     [cycle]   (단일차분 위상 − 단일차분 코드를 파장으로 나눈 값)
%        분산 std_amb0² (기본 30² cycle²), 다른 상태와 상관 0
%      코드 잡음(SD 0.4 m ≈ 2 cycle)보다 훨씬 큰 분산을 줘서, 초기값은 사실상 정보가 없고
%      이후 위상 DD 측정이 모호정수를 결정하게 한다.
% 비활성 상태를 P = 0 으로 두는 이유: 그 행·열이 0 이면 칼만 이득의 그 행도 0 이 되어 상태가 갱신되지 않고,
%   예측(F = I, Q = 0)에서도 0 으로 남는다 → 상태 벡터 크기를 바꾸지 않고 위성 출몰을 처리.

nf = sm.nf;
C = gnss_const();
ns = C.max_sat;
if isempty(as)
    % act: 활성, t: 마지막 관측 시각, lock: 초기화 이후 연속 관측 epoch 수 (고정 대상 선택에 사용)
    %   행 = 내부 위성번호 (1..max_sat). sm.amb(sat, f) = 0 인 위성(설정에 없는 시스템)은 쓰지 않는다.
    as = struct('act', false(ns, nf), 't', nan(ns, nf), 'lock', zeros(ns, nf));
end
info = struct('n_init', 0, 'n_reset', 0, 'reset', zeros(0, 2));

% 1) 과정잡음
if dt > 0
    j = sm.amb(as.act);
    P(sub2ind(size(P), j, j)) = P(sub2ind(size(P), j, j)) + rc.prn_amb^2 * dt;
end

% 2) 재시작: 슬립 또는 장기 단절
lost = as.act & ~(t - as.t <= rc.max_out_s);
rs = (as.act & slip) | lost;
[si, fi] = find(rs);
for k = 1:numel(si)
    j = sm.amb(si(k), fi(k));
    x(j) = 0; P(j, :) = 0; P(:, j) = 0;
end
as.act(rs) = false;
as.lock(rs) = 0;
info.n_reset = numel(si);
info.reset = [si, fi];

% 3) 새 위성 초기화 + 관측 시각 기록
b = ep.base;
[~, ir, ib] = intersect(ep.sat(:), b.sat(:), 'stable');
fq = signal_rows(ep.sp, ep.sat(ir));             % 위성별 주파수 (시스템마다 다름, 예 L2 ≠ E5b)
lam = C.c ./ fq;
for k = 1:numel(ir)
    s = ep.sat(ir(k));
    if s < 1 || s > ns || sm.amb(s, 1) == 0, continue; end
    for f = 1:nf
        L1 = ep.Lf(ir(k), f); L2 = b.Lf(ib(k), f); P1 = ep.Pf(ir(k), f); P2 = b.Pf(ib(k), f);
        if ~all(isfinite([L1 L2 P1 P2]) & [L1 L2 P1 P2] ~= 0), continue; end
        as.t(s, f) = t;
        if as.act(s, f), as.lock(s, f) = as.lock(s, f) + 1; continue; end
        as.lock(s, f) = 0;
        j = sm.amb(s, f);
        if ~isfinite(lam(k, f)), continue; end
        x(j) = (L1 - L2) - (P1 - P2) / lam(k, f);
        P(j, :) = 0; P(:, j) = 0;
        P(j, j) = rc.std_amb0^2;
        as.act(s, f) = true;
        info.n_init = info.n_init + 1;
    end
end
end
