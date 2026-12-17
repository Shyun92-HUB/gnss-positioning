function [var, var_noise] = meas_variance(el, wcfg, var_eph, var_ion, var_trp, efact)
% MEAS_VARIANCE  의사거리 한 개의 오차 분산 [m²] (측정 공분산 R 의 대각 원소).
%
%   [var, var_noise] = meas_variance(el, wcfg, var_eph, var_ion, var_trp)
%   입력: el      - N×1 고도각 [rad]
%         wcfg    - 설정 cfg.weight (type, a, b, eratio, efact_gps, cbias)
%         var_eph - N×1 궤도·시계 분산 (URA²),  var_ion, var_trp - 모델 잔여오차 분산
%         efact   - (선택) N×1 시스템 오차 배율. 'rtklib' 에서 efact_gps 대신 쓴다
%                   (RTKLIB EFACT_GPS = EFACT_GAL = EFACT_CMP = 1, EFACT_GLO = 1.5: GLONASS 코드 잡음·FDMA 편향)
%   출력: var       - N×1 전체 분산
%         var_noise - N×1 수신기 잡음 항만
%
% 모델 (err 계수는 RTKLIB 과 같이 a, b [m] 에 code/phase 비 eratio 를 곱해 의사거리 σ 로 씀):
%   'equal'    : σ² = eratio²(a² + b²)                             고도각 무관, 모델 분산 미포함 (순수 OLS)
%   'elevation': σ² = eratio²(a² + b²/sin²el) + σ²_eph + σ²_ion + σ²_trp
%   'rtklib'   : σ² = efact² · eratio²(a² + b²/sin el) + σ²_cbias + σ²_eph + σ²_ion + σ²_trp
%                (RTKLIB 2.4.3 pntpos varerr: b²/sin el — 제곱이 아님에 주의.
%                 σ_cbias = 0.3 m 는 RTKLIB ERR_CBIAS: 코드 편향(TGD/DCB) 잔여오차.
%                 C1C 에 남는 P1-C1 편향이 바로 이 항에 해당한다.)
%
% 기본값 a = b = 0.003 m, eratio = 100 → 수신기 잡음 σ ≈ 0.42 m(천정) ~ 0.98 m(15°).
%
% 설계 이유: 가중치는 "각 측정을 얼마나 믿을지" 를 정한다. 낮은 고도각은 다중경로와
%   대기 모델 오차가 커서 분산을 키운다. 모델 오차(궤도·전리층·대류권)를 R 에 넣으면
%   NIS/NEES 해석에서 "필터가 알고 있는 오차 크기" 가 실제와 맞는지 볼 수 있다.

el = el(:);
s = sin(el);
f = wcfg.eratio;
switch lower(wcfg.type)
    case 'equal'
        var_noise = f^2 * (wcfg.a^2 + wcfg.b^2) * ones(size(el));
        var = var_noise;
    case 'elevation'
        var_noise = f^2 * (wcfg.a^2 + wcfg.b^2 ./ s.^2);
        var = var_noise + var_eph(:) + var_ion(:) + var_trp(:);
    case 'rtklib'
        if nargin < 6 || isempty(efact), efact = wcfg.efact_gps; end
        var_noise = efact(:).^2 * f^2 .* (wcfg.a^2 + wcfg.b^2 ./ s);
        var = var_noise + wcfg.cbias^2 + var_eph(:) + var_ion(:) + var_trp(:);
    otherwise
        error('meas_variance:type', '알 수 없는 weight.type: %s', wcfg.type);
end
end
