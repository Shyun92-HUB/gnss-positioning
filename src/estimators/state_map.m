function sm = state_map(estimator, ekf_cfg, nf, sys)
% STATE_MAP  추정기·동역학 설정에 따른 상태 벡터 배치 (어느 인덱스가 무엇인지).
%
%   sm = state_map('lsq')                 % [r(3), c·dtr]                         n = 4
%   sm = state_map('ekf', cfg.ekf)        % dynamics='pv'    : [r(3), v(3), c·dtr, c·ḋtr]  n = 8
%                                         % dynamics='static': [r(3), c·dtr, c·ḋtr]        n = 5
%   sm = state_map(est, ekf_cfg, [], sys) % 다중 GNSS (sys = 'GE' 등, 첫 시스템이 시계 기준) — 'lsq', 'ekf' 만
%     LSQ: 시스템마다 시계 상태 하나씩 [r(3), c·dtr_G, c·dtr_E, …]  sm.sysclk = 그 인덱스들
%          (epoch 에 위성이 없는 시스템의 시계 열은 0 이 되므로 lsq_solve 가 그 epoch 에서만 빼고 푼다)
%     EKF: 기준 시스템 시계 + 시스템 간 편향 [..., c·dtr, c·ḋtr, ISB_E, …]  sm.isb = ISB 인덱스들
%          ISB_s = c·dtr_s − c·dtr_기준 [m]: 수신기 내부의 시스템별 코드 지연 차 + 시스템 시각 차(GGTO 등).
%          수신기 시계처럼 빨리 변하지 않으므로 거의 상수(랜덤워크)로 두고, 위성이 없는 epoch 에는 예측만 한다.
%     sm.sys = sys. 측정 모델은 sys_clk_cols(sm, 시스템) 으로 그 시스템 시계에 해당하는 열을 얻는다.
%     sm.share = '' (기본). run_positioning 이 qzss_isb = false 일 때 'J' 로 두고 sys 에서 J 를 뺀다
%     → QZSS 위성이 GPS 시계를 같이 쓴다 (RTKLIB 2.4.3 pntpos 와 같음).
%   ekf.sat_bias.enable = true 이면 GPS 위성 32 개의 의사거리 편향 상태를 뒤에 붙인다 (n + 32).
%     sm.bias(sat) = 그 위성 편향 상태의 인덱스 (sat = 1..32)
%     위성이 보이지 않을 때도 상태는 유지하고 Gauss–Markov 전파만 한다 → 평균은 0 으로, 분산은
%     정상상태 σ_b² 로 저절로 돌아가므로 위성 출몰에 따른 상태 추가·삭제 로직이 필요 없다.
% 설계 이유: 측정 모델·과정 모델이 인덱스를 하드코딩하지 않고 이 표를 참조하게 해서,
%   상태를 추가(위성 편향, PPP 대류권, RTK 모호정수)해도 다른 함수를 고치지 않게 한다.

%   sm = state_map('rtk', cfg.rtk, nf, sys)   % RTK: [r(3), (v(3)), N(ns×nf), (I(ns)), (Z_r, Z_b)]
%     dynamics 'static': 위치만,  'kinematic': 위치 + 속도 (WNA, ekf.q_acc_h/v)
%     수신기 시계 상태 없음 (이중차분으로 소거). sm.amb(sat, f) = 단일차분 모호정수 [cycle] 인덱스
%     sys 에 있는 시스템의 위성 전부(ns 개, 예 G 32 + E 36 = 68) × 주파수 nf 개를 고정 크기로 두고,
%     보이지 않는 위성은 x = 0, P = 0 (비활성)으로 둔다 (RTKLIB rtkpos 과 같은 방식: 상태 추가·삭제 대신 활성/비활성).
%     sm.amb, sm.ion 은 내부 위성번호(1..max_sat)로 바로 색인하는 표이고, sys 에 없는 시스템의 위성은 0.
%     sm.slot(sat) = 그 위성의 자리 번호 (0 = 사용 안 함). 자리는 sys 순서·위성번호 순이라
%     sys = 'G' 이면 예전 배치 (N(32×nf), I(32)) 와 같다.
%   sm = state_map('ppp', [], [], sys)    % PPP: [r(3), c·dtr, ZWD, ISB(시스템 수 − 1), B(사용 위성)]
%     sys = 'G' 이면 [r(3), c·dtr, ZWD, B(32)]  n = 37 (예전 배치 그대로)
%     c·dtr = 첫 시스템(기준) 수신기 시계,  ISB_s = c·dtr_s − c·dtr_기준 [m] (sm.isb, sys(2:end) 순서)
%     B(sat) = IF 모호 [m]: sm.amb 는 내부 위성번호(1..MAXSAT)로 바로 색인하는 표 (sys 에 없는 위성은 0),
%     보이지 않는 위성은 비활성 (x = P = 0). 속도 상태 없음:
%     kinematic 은 매 epoch 위치 분산을 크게 다시 풀어 준다 (RTKLIB ppp-kinematic 과 같음, run_ppp).
if nargin < 4 || isempty(sys), sys = 'G'; end
sys = char(sys);
switch lower(estimator)
    case 'ppp'
        sm = struct('pos', 1:3, 'vel', [], 'clk', 4, 'drift', [], 'trp', 5, 'n', 5, 'bias', []);
        sm.isb = sm.n + (1:numel(sys) - 1);
        sm.n = sm.n + numel(sys) - 1;
        C = gnss_const();
        sats = (1:C.max_sat)';
        ssys = sat_sys(sats);
        used = [];
        for s = sys, used = [used; sats(ssys == s)]; end %#ok<AGROW>
        sm.amb = zeros(C.max_sat, 1);
        sm.amb(used) = sm.n + (1:numel(used))';
        sm.n = sm.n + numel(used);
    case 'rtk'
        rc = ekf_cfg;
        if strcmpi(rc.dynamics, 'kinematic')
            sm = struct('pos', 1:3, 'vel', 4:6, 'clk', [], 'drift', [], 'n', 6, 'bias', []);
        else
            sm = struct('pos', 1:3, 'vel', [], 'clk', [], 'drift', [], 'n', 3, 'bias', []);
        end
        sm.nf = nf;
        C = gnss_const();
        sats = (1:C.max_sat)';
        ssys = sat_sys(sats);
        used = [];
        for s = sys, used = [used; sats(ssys == s)]; end %#ok<AGROW>
        ns = numel(used);
        sm.slot = zeros(C.max_sat, 1);
        sm.slot(used) = 1:ns;
        sm.amb = zeros(C.max_sat, nf);
        sm.amb(used, :) = sm.n + reshape(1:ns * nf, ns, nf);
        sm.n = sm.n + ns * nf;
        % rtk.iono = 'est' (항상) 또는 'auto' (이중 주파수일 때 자리만 만들고, 기선 ≥ iono_auto_km 인 epoch 에만
        %   rtk_ion 이 활성화): 위성별 단일차분 경사 전리층 지연 I^s [m, 그 위성 시스템의 첫 주파수 기준]
        %   (ns 개, 비활성은 x = P = 0)
        sm.ion = [];
        if isfield(rc, 'iono') && (strcmpi(rc.iono, 'est') || (strcmpi(rc.iono, 'auto') && nf >= 2))
            sm.ion = zeros(C.max_sat, 1);
            sm.ion(used) = sm.n + (1:ns);
            sm.n = sm.n + ns;
        end
        % rtk.trop_est = 'est' | 'auto': 천정 습윤지연 잔차 [Z_rover, Z_base] [m] (rtk_trop, 비활성은 x = P = 0)
        sm.trp = [];
        if isfield(rc, 'trop_est') && any(strcmpi(rc.trop_est, {'est', 'auto'}))
            sm.trp = sm.n + (1:2);
            sm.n = sm.n + 2;
        end
    case 'lsq'
        sm = struct('pos', 1:3, 'vel', [], 'clk', 4, 'drift', [], 'n', 4, 'bias', []);
        sm.sysclk = 4 + (0:numel(sys) - 1);
        sm.n = 3 + numel(sys);
    case 'ekf'
        switch lower(ekf_cfg.dynamics)
            case 'pv'
                sm = struct('pos', 1:3, 'vel', 4:6, 'clk', 7, 'drift', 8, 'n', 8, 'bias', []);
            case 'static'
                sm = struct('pos', 1:3, 'vel', [], 'clk', 4, 'drift', 5, 'n', 5, 'bias', []);
        end
        sm.isb = sm.n + (1:numel(sys) - 1);
        sm.n = sm.n + numel(sys) - 1;
        if isfield(ekf_cfg, 'sat_bias') && ekf_cfg.sat_bias.enable
            sm.bias = sm.n + (1:32);
            sm.n = sm.n + 32;
        end
end
sm.sys = sys;
sm.share = '';
if ~isfield(sm, 'isb'), sm.isb = []; end
if ~isfield(sm, 'sysclk'), sm.sysclk = []; end
end
