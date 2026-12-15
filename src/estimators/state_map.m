function sm = state_map(estimator, ekf_cfg, nf)
% STATE_MAP  추정기·동역학 설정에 따른 상태 벡터 배치 (어느 인덱스가 무엇인지).
%
%   sm = state_map('lsq')                 % [r(3), c·dtr]                         n = 4
%   sm = state_map('ekf', cfg.ekf)        % dynamics='pv'    : [r(3), v(3), c·dtr, c·ḋtr]  n = 8
%                                         % dynamics='static': [r(3), c·dtr, c·ḋtr]        n = 5
%   ekf.sat_bias.enable = true 이면 GPS 위성 32 개의 의사거리 편향 상태를 뒤에 붙인다 (n + 32).
%     sm.bias(sat) = 그 위성 편향 상태의 인덱스 (sat = 1..32)
%     위성이 보이지 않을 때도 상태는 유지하고 Gauss–Markov 전파만 한다 → 평균은 0 으로, 분산은
%     정상상태 σ_b² 로 저절로 돌아가므로 위성 출몰에 따른 상태 추가·삭제 로직이 필요 없다.
% 설계 이유: 측정 모델·과정 모델이 인덱스를 하드코딩하지 않고 이 표를 참조하게 해서,
%   상태를 추가(위성 편향, PPP 대류권, RTK 모호정수)해도 다른 함수를 고치지 않게 한다.

%   sm = state_map('rtk', cfg.rtk, nf)    % RTK: [r(3), (v(3)), N(32×nf), (I(32)), (Z_r, Z_b)]
%     dynamics 'static': 위치만,  'kinematic': 위치 + 속도 (WNA, ekf.q_acc_h/v)
%     수신기 시계 상태 없음 (이중차분으로 소거). sm.amb(sat, f) = 단일차분 모호정수 [cycle] 인덱스
%     위성 32 × 주파수 nf 개를 고정 크기로 두고, 보이지 않는 위성은 x = 0, P = 0 (비활성)으로 둔다
%     (RTKLIB rtkpos 과 같은 방식: 상태 추가·삭제 대신 활성/비활성).
%   sm = state_map('ppp')                 % PPP: [r(3), c·dtr, ZWD, B(32)]   n = 37
%     B(sat) = IF 모호 [m] (sm.amb(sat)), 보이지 않는 위성은 비활성 (x = P = 0). 속도 상태 없음:
%     kinematic 은 매 epoch 위치 분산을 크게 다시 풀어 준다 (RTKLIB ppp-kinematic 과 같음, run_ppp).
switch lower(estimator)
    case 'ppp'
        sm = struct('pos', 1:3, 'vel', [], 'clk', 4, 'drift', [], 'trp', 5, 'n', 5, 'bias', []);
        sm.amb = sm.n + (1:32)';
        sm.n = sm.n + 32;
    case 'rtk'
        rc = ekf_cfg;
        if strcmpi(rc.dynamics, 'kinematic')
            sm = struct('pos', 1:3, 'vel', 4:6, 'clk', [], 'drift', [], 'n', 6, 'bias', []);
        else
            sm = struct('pos', 1:3, 'vel', [], 'clk', [], 'drift', [], 'n', 3, 'bias', []);
        end
        sm.nf = nf;
        sm.amb = sm.n + reshape(1:32 * nf, 32, nf);
        sm.n = sm.n + 32 * nf;
        % rtk.iono = 'est' (항상) 또는 'auto' (이중 주파수일 때 자리만 만들고, 기선 ≥ iono_auto_km 인 epoch 에만
        %   rtk_ion 이 활성화): 위성별 단일차분 경사 전리층 지연 I^s [m, L1] (32 개, 비활성은 x = P = 0)
        sm.ion = [];
        if isfield(rc, 'iono') && (strcmpi(rc.iono, 'est') || (strcmpi(rc.iono, 'auto') && nf >= 2))
            sm.ion = sm.n + (1:32);
            sm.n = sm.n + 32;
        end
        % rtk.trop_est = 'est' | 'auto': 천정 습윤지연 잔차 [Z_rover, Z_base] [m] (rtk_trop, 비활성은 x = P = 0)
        sm.trp = [];
        if isfield(rc, 'trop_est') && any(strcmpi(rc.trop_est, {'est', 'auto'}))
            sm.trp = sm.n + (1:2);
            sm.n = sm.n + 2;
        end
    case 'lsq'
        sm = struct('pos', 1:3, 'vel', [], 'clk', 4, 'drift', [], 'n', 4, 'bias', []);
    case 'ekf'
        switch lower(ekf_cfg.dynamics)
            case 'pv'
                sm = struct('pos', 1:3, 'vel', 4:6, 'clk', 7, 'drift', 8, 'n', 8, 'bias', []);
            case 'static'
                sm = struct('pos', 1:3, 'vel', [], 'clk', 4, 'drift', 5, 'n', 5, 'bias', []);
        end
        if isfield(ekf_cfg, 'sat_bias') && ekf_cfg.sat_bias.enable
            sm.bias = sm.n + (1:32);
            sm.n = sm.n + 32;
        end
end
end
