function [xf, Pf, fi] = rtk_fix(x, P, sm, as, mi, ref, rc)
% RTK_FIX  float 해의 이중차분 모호정수를 LAMBDA 로 정수 고정하고 고정해(조건부 해)를 계산한다.
%
%   [xf, Pf, fi] = rtk_fix(x, P, sm, as, mi, ref, rc)
%   입력: x, P - 갱신 후 float 상태·공분산
%         sm   - state_map('rtk'),  as - 모호정수 관리 상태 (act, lock)
%         mi   - 이번 갱신에 쓰인 측정 행 정보 (ekf_update info.model: sat, freq, type, el)
%         ref  - 기준 위성
%         rc   - cfg.rtk (ar_ratio, ar_min_amb, ar_elmask_deg, ar_min_lock)
%   출력: xf, Pf - 고정해 상태·공분산 (fi.ok = false 이면 x, P 그대로)
%         fi - ok (ratio 검정 통과), ratio = s₂/s₁, nb (고정 대상 수), s (거리 2개),
%              sat, freq (고정한 DD 의 위성·주파수, 기준 = ref), N (고정 정수), a (float DD), D (nb × n)
%
% 1) 고정 대상: 이번 epoch 위상 행에 쓰인 (제외되지 않은) 위성·주파수 중
%      고도각 ≥ ar_elmask_deg, 연속 추적 ≥ ar_min_lock, 기준 위성 제외.
%    측정에 쓰이지 않은 활성 상태(고도각 마스크 아래 등)는 float 이 코드 수준이라 넣으면 안 된다.
% 2) 이중차분 변환: a = D x,  D 의 한 행 = e_{N(s,f)} − e_{N(ref,f)}   (단일차분 → 이중차분)
%      Q_a = D P Dᵀ   (공통 성분이 빠져 정수성이 생김)
% 3) LAMBDA (lambda_ils): 가장 가까운 두 정수해와 거리 s₁ ≤ s₂,  s = (a − ǎ)ᵀ Q_a⁻¹ (a − ǎ)
%    ratio 검정: s₂/s₁ ≥ ar_ratio (기본 3, RTKLIB thresar[0])
%      두 번째 후보가 충분히 멀어야 최적 후보를 믿는다는 경험적 판별 검정.
% 4) 조건부 해 (모든 상태를 정수 제약 Dx = ǎ 로 조건화):
%      xf = x − P Dᵀ Q_a⁻¹ (D x − ǎ)
%      Pf = P − P Dᵀ Q_a⁻¹ D P
%    위치 부분은 x_b − Q_ba Q_a⁻¹ (a − ǎ) 와 같다 (Q_ba = P_b· Dᵀ). Pf 의 위치 블록은 정수를 참값으로 볼 때의 분산.

fi = struct('ok', false, 'ratio', NaN, 'nb', 0, 's', [NaN NaN], 'sat', [], 'freq', [], 'N', [], 'a', [], 'D', [], 'n_var_excl', 0);
xf = x; Pf = P;
k = mi.type == 1 & mi.el >= rc.ar_elmask_deg * pi / 180;
sat = mi.sat(k); f = mi.freq(k);
if isempty(sat), return; end
lk = as.lock(sub2ind(size(as.lock), sat, f));
k2 = lk >= rc.ar_min_lock & sat ~= ref & as.act(sub2ind(size(as.act), sat, f)) & as.act(ref, f)';
sat = sat(k2); f = f(k2);
nb = numel(sat);
fi.nb = nb; fi.sat = sat; fi.freq = f;
if nb < rc.ar_min_amb, return; end
n = numel(x);
D = zeros(nb, n);
D(sub2ind([nb n], (1:nb)', sm.amb(sub2ind(size(sm.amb), sat, f)))) = 1;
D(sub2ind([nb n], (1:nb)', sm.amb(sub2ind(size(sm.amb), ref * ones(nb, 1), f)))) = -1;
Qa = D * P * D'; Qa = (Qa + Qa') / 2;
% 1b) 분산 기준 제외: DD float 의 σ_i = √Qa_ii > ar_max_std [cycle] 인 모호정수는 아직 수렴하지 않은 것
%     (새로 초기화·재시작된 위성). 넣으면 두 번째 후보와의 거리 s₂ 가 줄어 ratio 가 떨어지고
%     epoch 전체가 float 이 된다 → 수렴한 것만으로 고정하고, 나머지는 조건부 해로 함께 좁혀진다.
%     epoch 수 기준(ar_min_lock)과 달리 위성 기하·코드 정밀도에 따른 실제 수렴 정도를 본다.
%     실험 (2026-12-01, 기선 3개 × 9 경우, σmax = 1/0.5/0.3/0.2): fix 수는 ±1 % 로 그대로, 잘못된 고정만
%     늘었다 (후보 수가 줄면 ratio 검정이 쉬워짐) → 기본값 0 (끔). float epoch 의 원인은 미수렴 후보가 아님.
if isfield(rc, 'ar_max_std') && rc.ar_max_std > 0
    kv = sqrt(diag(Qa)) <= rc.ar_max_std;
    fi.n_var_excl = sum(~kv);
    D = D(kv, :); Qa = Qa(kv, kv); sat = sat(kv); f = f(kv);
    nb = numel(sat); fi.nb = nb; fi.sat = sat; fi.freq = f;
    if nb < rc.ar_min_amb, return; end
end
a = D * x;
[F, s, info] = lambda_ils(a, Qa, 2);
fi.a = a; fi.D = D;
if info ~= 0, return; end
fi.s = s;
fi.ratio = min(s(2) / max(s(1), eps), 999.9);         % RTKLIB 출력과 같이 999.9 로 자름
fi.N = F(:, 1);
if fi.ratio < rc.ar_ratio, return; end
K = (P * D') / Qa;
xf = x - K * (a - fi.N);
Pf = P - K * D * P;
Pf = (Pf + Pf') / 2;
fi.ok = true;
end
