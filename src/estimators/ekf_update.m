function [x, P, info] = ekf_update(x, P, fun, ecfg)
% EKF_UPDATE  측정 갱신 (이상치 게이팅, Joseph 형식, NIS 계산, 선택적 반복 EKF).
%
%   [x, P, info] = ekf_update(x⁻, P⁻, fun, ecfg)
%   입력: fun  - 측정 모델 핸들 [v, H, R, mi] = fun(x)   (v = z - h(x))
%         ecfg - cfg.ekf (gate_sigma, min_sats, iterations, nis_check, nis_alpha)
%   info.nis_fail: epoch NIS 검사 실패 → 갱신하지 않음 (x, P = 예측값)
%   출력: x⁺, P⁺, info
%         .updated  갱신 여부 (위성 부족 시 false → 예측값 그대로)
%         .nu  사전 혁신(prefit innovation),  .S 혁신 공분산,  .nis = νᵀS⁻¹ν,  .dof = m
%         .m 사용 측정 수,  .rej_sat 게이팅으로 제외한 위성,  .model 측정 정보
%         .v_post 사후 잔차,  .sig  측정 σ
%
% 수식 (예측 상태 x⁻ 에서 선형화):
%   ν = z - h(x⁻),   S = H P⁻ Hᵀ + R,   K = P⁻ Hᵀ S⁻¹
%   x⁺ = x⁻ + K ν
%   P⁺ = (I - K H) P⁻ (I - K H)ᵀ + K R Kᵀ        ← Joseph 형식
% Joseph 형식 이유: P⁺ = (I-KH)P⁻ 보다 계산량이 많지만, 반올림 오차가 있어도 대칭·양의정부호를
%   유지한다. 시계처럼 분산이 매우 큰 상태(white 모델 1e10 m²)와 작은 상태가 섞일 때 중요.
%
% 이상치 게이팅: 측정 i 의 정규화 혁신 |ν_i| / √S_ii > gate_sigma 이면 제외.
%   ν 와 S 는 "사전" 정보만으로 계산되므로, 나쁜 측정 하나가 다른 측정의 판정을 오염시키지 않는다.
%   절반 넘게 제외되면 측정이 아니라 사전 상태가 틀렸을 가능성이 크므로 게이팅하지 않고
%   info.gate_fail = true 로 알린다(엔진에서 재초기화 판단).
%
% NIS (Normalized Innovation Squared): ε = νᵀ S⁻¹ ν  ~ χ²(m)  (필터 모델이 맞을 때)
%   측정 공분산 R 과 과정잡음 Q 가 실제와 맞는지 "참값 없이" 확인하는 지표.
%
% 반복 EKF (iterations > 1): x_{i+1} = x⁻ + K_i [ z - h(x_i) - H_i (x⁻ - x_i) ]
%   SPP 는 예측 위치 오차(수 m)가 위성 거리에 비해 매우 작아 1회로 충분하다(기본 1).

n = numel(x);
x_pri = x;
info.updated = false; info.gate_fail = false; info.nis_fail = false;
info.nis = NaN; info.dof = 0; info.m = 0; info.rej_sat = [];

[v, H, R, mi] = fun(x_pri);
S = H * P * H' + R;
z = abs(v) ./ sqrt(diag(S));
rej = z > ecfg.gate_sigma;
if sum(rej) > numel(v) / 2
    info.gate_fail = true;
    rej(:) = false;
end
keep = ~rej;
info.rej_sat = mi.sat(rej);
info.model = select_model(mi, keep);
if sum(keep) < ecfg.min_sats
    info.m = sum(keep);
    return;
end
keep_sat = mi.sat(keep);
v = v(keep); H = H(keep, :); R = R(keep, keep); S = S(keep, keep);
info.nu = v;
info.S = S;
info.nis = v' * (S \ v);
info.dof = numel(v);
info.m = numel(v);

% epoch 단위 NIS 검사 (ecfg.nis_check): ε = νᵀS⁻¹ν > χ²(1 − α, m) 이면 갱신하지 않는다.
%   필터 모델(R, Q, 사전 P)이 맞다면 ε ~ χ²(m) 이므로 이 확률은 α. 넘으면 "이 epoch 의 측정 묶음이
%   예측과 통계적으로 맞지 않음" → 이상치 측정일 가능성이 크므로 상태를 오염시키지 않고 예측값만 유지.
%   위성별 게이팅(|ν_i|/√S_ii > gate_sigma)과의 차이: 게이팅은 위성 하나씩 보므로, 사전 분산이 커서
%   S_ii 가 클 때(약한 사전정보)는 수 m 이상치도 통과한다. NIS 는 모든 위성을 함께 보므로 LSQ 의
%   χ² 검사(vᵀWv ~ χ²(m − n))에 대응한다 (사전정보가 약하면 거의 같은 판정).
%   연속 실패 처리(재초기화)는 엔진(run_positioning)이 한다: 사전 상태 자체가 틀렸을 수 있기 때문.
info.nis_fail = false;
if isfield(ecfg, 'nis_check') && ecfg.nis_check && info.dof > 0 && ...
        info.nis > chi2_inv(1 - ecfg.nis_alpha, info.dof)
    info.nis_fail = true;
    return;                                  % x, P 는 입력(예측값) 그대로
end

xi = x_pri;
for it = 1:max(1, ecfg.iterations)
    if it > 1
        [vi, Hi, Ri, mii] = fun(xi);
        [ok, loc] = ismember(keep_sat, mii.sat);
        if ~all(ok), break; end
        v = vi(loc); H = Hi(loc, :); R = Ri(loc, loc);
        v = v - H * (x_pri - xi);          % 선형화 점 보정
    end
    S = H * P * H' + R;
    K = (P * H') / S;
    xi = x_pri + K * v;
end
x = xi;
IKH = eye(n) - K * H;
P = IKH * P * IKH' + K * R * K';
P = (P + P') / 2;
info.updated = true;

% 사후 잔차 (분석용)
[vp, ~, Rp, mp] = fun(x);
[~, loc] = ismember(keep_sat, mp.sat);
loc = loc(loc > 0);
info.v_post = vp(loc);
info.sig = sqrt(diag(Rp(loc, loc)));
info.model = select_model(mp, loc);
end

function mo = select_model(mi, k)
% 규칙: 측정 정보의 숫자 필드는 위성별(행 = 위성)이고, epoch 단위 값은 하위 struct(mi.epoch)에 둔다.
%   위성별 필드만 골라내고 struct 필드는 그대로 복사한다.
fn = fieldnames(mi);
mo = struct();
for j = 1:numel(fn)
    f = mi.(fn{j});
    if isstruct(f)
        mo.(fn{j}) = f;
    else
        mo.(fn{j}) = f(k, :);
    end
end
end
