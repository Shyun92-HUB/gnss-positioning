function sb2 = sat_bias_var(sb2, sbcfg, model)
% SAT_BIAS_VAR  위성별 편향의 정상상태 분산 σ_b² 를 갱신한다 (FOGM 과정잡음의 크기).
%
%   sb2 = sat_bias_var(sb2, sbcfg, model)
%   입력: sb2   - 32×1 현재 값 (처음엔 [] → 기본값으로 채움)
%         sbcfg - cfg.ekf.sat_bias (scale, sigma_m)
%         model - 측정 모델 info (sat, var_bias). 이번 epoch 에 보인 위성만 갱신
%   규칙:
%     sigma_m > 0 : 모든 위성 σ_b = sigma_m (합성 데이터 시험용, 참 모델과 정확히 일치시킬 때)
%     sigma_m = 0 : σ_b² = scale² × (URA² + σ²_ion + σ²_trop + cbias²)   ← 측정 모델의 편향 분산
%                   scale 은 기준국 데이터로 식별 (identify_code_errors: SEJN 실측/모델 ≈ 0.22~0.36)
%   보이지 않는 위성은 마지막 값을 유지 (처음 값은 1 m²).
% 설계 이유: 편향 크기는 고도각(전리층·대류권 경사 계수)과 위성(URA)에 따라 다르므로, 이미 있는
%   RTKLIB 오차 모델의 "모양" 은 살리고 전체 크기만 데이터에 맞춘다.

if isempty(sb2), sb2 = ones(32, 1); end
if sbcfg.sigma_m > 0
    sb2(:) = sbcfg.sigma_m^2;
    return;
end
if nargin >= 3 && ~isempty(model) && ~isempty(model.sat)
    sb2(model.sat) = sbcfg.scale^2 * model.var_bias;
end
end
