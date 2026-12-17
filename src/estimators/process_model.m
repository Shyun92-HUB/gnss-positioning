function [F, Q] = process_model(ecfg, dt, x, sm, sb2)
% PROCESS_MODEL  EKF 상태 전이행렬 F 와 과정잡음 공분산 Q (시간 간격 dt).
%
%   [F, Q] = process_model(ecfg, dt, x, sm)
%   [F, Q] = process_model(ecfg, dt, x, sm, sb2)     % 위성 편향 상태가 있을 때
%   입력: ecfg - cfg.ekf,  dt - 시간 간격 [s],  x - 현재 상태(ENU 회전용 위치),  sm - state_map
%         sb2  - 32×1 위성별 편향 정상상태 분산 σ_b² [m²] (sat_bias_var 로 계산)
%
% ---- 위성별 의사거리 편향 (sat_bias.enable) ----
% 1차 Gauss–Markov (FOGM):  ḃ = -b/τ + w
%   이산화:  b_{k+1} = φ b_k + w_k,   φ = e^{-dt/τ},   Var(w_k) = σ_b² (1 - φ²)
%   → 정상상태 분산 σ_b², 자기상관 R(Δt) = σ_b² e^{-|Δt|/τ}  (데이터 자기상관으로 τ 식별)
%   대상: 방송궤도·시계 오차, Klobuchar 잔여 전리층, 대류권 잔차, P1-C1 편향, 느린 다중경로.
%   이것들은 epoch 마다 독립인 잡음이 아니라 수십 분 이어지는 편향이므로, R(백색) 에 넣으면
%   필터가 "시간평균으로 줄어든다" 고 오판한다 (static 필터 NEES 457 의 원인).
%
% ---- 위치·속도 ----
% 'pv' : 백색잡음 가속도 (WNA, nearly-constant-velocity) 모델. 축마다 연속시간
%        ṙ = v,  v̇ = w,  E[w(t)w(s)] = q_a δ(t-s)   [q_a: m²/s³]
%        이산화하면
%          F = [I  dt·I; 0  I],   Q = [q dt³/3  q dt²/2; q dt²/2  q dt]
%        q 는 ENU 에서 수평 q_acc_h, 수직 q_acc_v 로 따로 주고 ECEF 로 회전한다:
%          Q_ecef = Rᵀ diag(q_h, q_h, q_v) R   (R: ECEF→ENU 회전)
%        선택 이유: 정지·이동 모두 한 모델로 다룰 수 있고(q 로 조절), RTK/PPP 이동체로
%        확장할 때 그대로 쓴다. 정지국은 q 를 작게 두면 속도 ≈ 0 으로 수렴한다.
% 'static': 위치 랜덤워크  F = I,  Q_r = q_pos_static · dt · I
%        "참 동역학 = 정지" 인 관측소에서 모델이 맞을 때의 필터 거동을 보기 위한 실험용.
%
% ---- 수신기 시계 (c·dtr [m], c·ḋtr [m/s]) ----
% 'allan': 2상태 시계 모델 (바이어스 랜덤워크 + 드리프트 랜덤워크).
%        Allan 분산 계수 h0 (백색 주파수잡음), h-2 (랜덤워크 주파수잡음) 로부터
%          S_b = c²·h0/2,   S_d = c²·2π²·h-2
%          F_clk = [1 dt; 0 1],
%          Q_clk = [S_b dt + S_d dt³/3,  S_d dt²/2;  S_d dt²/2,  S_d dt]
%        (Brown & Hwang, "Introduction to Random Signals and Applied Kalman Filtering")
%        선택 이유: 발진기의 물리적 잡음 특성에서 Q 가 정해져 파라미터 의미를 설명할 수 있다.
% 'white': 매 epoch 시계 바이어스를 사실상 새로 추정 (Q_bb = q_clk_white, 매우 큼).
%        드리프트는 바이어스와 분리(F_bd = 0)해 쓰지 않는다. 시계 점프·조정(steering)이 있는
%        수신기에서도 안전하며, 시계에 관해서는 LSQ 와 같은 효과다.

C = gnss_const();
n = sm.n;
F = eye(n);
Q = zeros(n);

switch lower(ecfg.dynamics)
    case 'pv'
        p = sm.pos; v = sm.vel;
        F(p, v) = dt * eye(3);
        llh = ecef2llh(x(p)');
        R = rot_ecef2enu(llh(1), llh(2));
        Qa = R' * diag([ecfg.q_acc_h, ecfg.q_acc_h, ecfg.q_acc_v]) * R;
        Q(p, p) = Qa * dt^3 / 3;
        Q(p, v) = Qa * dt^2 / 2;
        Q(v, p) = Qa * dt^2 / 2;
        Q(v, v) = Qa * dt;
    case 'static'
        Q(sm.pos, sm.pos) = ecfg.q_pos_static * dt * eye(3);
end

b = sm.clk; d = sm.drift;
if isempty(b), cm = 'none'; else, cm = lower(ecfg.clock_model); end   % RTK: 시계 상태 없음 (이중차분)
switch cm
    case 'allan'
        Sb = C.c^2 * ecfg.h0 / 2;
        Sd = C.c^2 * 2 * pi^2 * ecfg.h_2;
        F(b, d) = dt;
        Q(b, b) = Sb * dt + Sd * dt^3 / 3;
        Q(b, d) = Sd * dt^2 / 2;
        Q(d, b) = Sd * dt^2 / 2;
        Q(d, d) = Sd * dt;
    case 'white'
        F(b, d) = 0;
        Q(b, b) = ecfg.q_clk_white;
end

% ---- 시스템 간 편향 ISB (다중 GNSS, sm.isb) ----
% 랜덤워크 ISB_{k+1} = ISB_k + w,  Var(w) = q_isb · dt   [q_isb: m²/s]
%   ISB 는 수신기 내부 코드 지연 차와 시스템 시각 차(GGTO, 수 ns)로 하루 동안 거의 일정하다.
%   상수로 두면(q = 0) 수신기 재시작 등 변화에 못 따라가므로 작은 q 를 준다 (기본 1e-4 m²/s → 1 시간 0.6 m).
if isfield(sm, 'isb') && ~isempty(sm.isb)
    Q(sub2ind([n n], sm.isb, sm.isb)) = ecfg.q_isb * dt;
end

if ~isempty(sm.bias)
    phi = exp(-dt / ecfg.sat_bias.tau_s);
    jb = sm.bias;
    F(sub2ind([n n], jb, jb)) = phi;
    Q(sub2ind([n n], jb, jb)) = sb2(:)' * (1 - phi^2);
end
end
