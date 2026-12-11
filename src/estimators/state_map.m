function sm = state_map(estimator, ekf_cfg)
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

switch lower(estimator)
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
