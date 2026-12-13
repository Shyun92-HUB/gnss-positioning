function [x, P, info] = ekf_update(x, P, fun, ecfg, fopt)
% EKF_UPDATE  측정 갱신 (이상치 게이팅, 위성 단위 FDE, Joseph 형식, NIS 계산, 선택적 반복 EKF).
%
%   [x, P, info] = ekf_update(x⁻, P⁻, fun, ecfg, fopt)
%   입력: fun  - 측정 모델 핸들 [v, H, R, mi] = fun(x)   (v = z - h(x))
%         ecfg - cfg.ekf (gate_sigma, min_sats, iterations, nis_check, nis_alpha)
%         fopt - cfg.fde (생략 또는 method 'none' 이면 FDE 없음)
%   info.excl, excl_w: w-검정으로 제외한 위성과 그때의 w.  info.w, mdb: 남은 위성의 w 와 MDB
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

if nargin < 5 || isempty(fopt), fopt = struct('method', 'none'); end
n = numel(x);
x_pri = x;
info.updated = false; info.gate_fail = false; info.nis_fail = false;
info.nis = NaN; info.dof = 0; info.m = 0; info.rej_sat = [];
info.excl = []; info.excl_w = []; info.w = []; info.mdb = [];
info.excl_model = []; info.excl_v = []; info.excl_sig = [];

[v, H, R, mi] = fun(x_pri);
% 측정 행 식별자: 기본은 위성 번호. 한 위성이 여러 행을 갖는 모델(RTK: 위상·코드 × 주파수)은 mi.id 를 준다.
% 아래의 rej_sat, excl, 반복 갱신·사후 잔차의 행 대응은 모두 이 식별자 기준이다.
rid = row_id(mi);
S = H * P * H' + R;
z = abs(v) ./ sqrt(diag(S));
rej = z > ecfg.gate_sigma;
if sum(rej) > numel(v) / 2
    info.gate_fail = true;
    rej(:) = false;
end
keep = ~rej;
info.rej_sat = rid(rej);
info.model = model_rows(mi, keep);
if sum(keep) < ecfg.min_sats
    info.m = sum(keep);
    return;
end
keep_sat = rid(keep);
v = v(keep); H = H(keep, :); R = R(keep, keep);

% 위성 단위 이상치 제거 (fopt.method = 'wtest'): 사전 혁신의 w-검정 (wtest 'innov')
%   w_i = (S⁻¹ν)_i / √(S⁻¹)_ii.  max|w_i| > k 이면 그 위성을 빼고 다시 검사 (최대 max_exclude 개).
%   식별 조건: 남는 위성 ≥ min_sats + 1 (= 빼기 전 m ≥ min_sats + 2). 사전 정보가 약한 pv 모델에서는
%   LSQ 와 같이 리던던시 ≥ 2 가 있어야 어느 위성인지 구별되기 때문이다.
%   trigger = 'global' 이면 NIS 검사에 실패한 epoch 에서만 한다.
%   'raim' 은 LSQ 전용 (EKF 에서는 FDE 를 하지 않음).
if strcmpi(fopt.method, 'wtest')
    kcrit = fde_param(fopt);
    while true
        S = H * P * H' + R;
        nis = v' * (S \ v);
        fail = nis > chi2_inv(1 - ecfg.nis_alpha, numel(v));
        if strcmpi(fopt.trigger, 'global') && ~fail, break; end
        if numel(v) < ecfg.min_sats + 2 || numel(info.excl) >= fopt.max_exclude, break; end
        w = wtest(v, H, R, P, 'innov');
        [wmax, j] = max(abs(w));
        if wmax <= kcrit, break; end
        info.excl(end + 1) = keep_sat(j);
        info.excl_w(end + 1) = w(j);
        kk = true(numel(v), 1); kk(j) = false;
        v = v(kk); H = H(kk, :); R = R(kk, kk); keep_sat = keep_sat(kk);
    end
    [~, lam0] = fde_param(fopt);
    [info.w, info.mdb] = wtest(v, H, R, P, 'innov', lam0);
end
S = H * P * H' + R;
[~, loc] = ismember(keep_sat, rid);
info.model = model_rows(mi, loc);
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
        [ok, loc] = ismember(keep_sat, row_id(mii));
        if ~all(ok), break; end
        % (주의) 상관된 R (RTK 이중차분) 도 부분행렬 Ri(loc, loc) 이 그대로 맞는 공분산이다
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
ridp = row_id(mp);
[~, loc] = ismember(keep_sat, ridp);
loc = loc(loc > 0);
info.v_post = vp(loc);
info.sig = sqrt(diag(Rp(loc, loc)));
info.model = model_rows(mp, loc);
if ~isempty(info.excl)
    le = find(ismember(ridp(:), info.excl(:)));
    info.excl_model = model_rows(mp, le);
    info.excl_v = vp(le);
    info.excl_sig = sqrt(diag(Rp(le, le)));
end
end

function id = row_id(mi)
if isfield(mi, 'id'), id = mi.id; else, id = mi.sat; end
end
