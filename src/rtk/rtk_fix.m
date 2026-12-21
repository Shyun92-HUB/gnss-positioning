function [xf, Pf, fi] = rtk_fix(x, P, sm, as, mi, ref, rc)
% RTK_FIX  float 해의 이중차분 모호정수를 LAMBDA 로 정수 고정하고 고정해(조건부 해)를 계산한다.
%
%   [xf, Pf, fi] = rtk_fix(x, P, sm, as, mi, ref, rc)
%   입력: x, P - 갱신 후 float 상태·공분산
%         sm   - state_map('rtk'),  as - 모호정수 관리 상태 (act, lock)
%         mi   - 이번 갱신에 쓰인 측정 행 정보 (ekf_update info.model: sat, ref, freq, type, el)
%         ref  - 기준 위성 (사용하지 않음, 호환용). 행마다 mi.ref (그 위성 시스템의 기준 위성) 를 쓴다
%         rc   - cfg.rtk (ar_ratio, ar_min_amb, ar_elmask_deg, ar_min_lock, ar_subset, ar_subset_p0)
%                rc.ar_excl_sats (선택): 고정 대상에서 뺄 위성 (float 유지). run_rtk 가 epoch 마다 채운다
%                (rtk.bds_geo_igso_ar = 'float' 이고 전리층 상태 추정 중일 때 BeiDou GEO·IGSO)
%   출력: xf, Pf - 고정해 상태·공분산 (fi.ok = false 이면 x, P 그대로)
%         fi - ok (ratio 검정 통과), ratio = s₂/s₁ (고정에 쓴 것), ratio_full (전체 고정 시도의 ratio),
%              nb (고정 대상 DD 수), s (거리 2개), sat, freq, ref (고정 대상 DD 의 위성·주파수·기준 위성),
%              T (고정한 정수 조합, nfix × nb: 전체 고정이면 단위행렬), N (고정 정수 = T·a 의 정수값),
%              a (float DD, nb × 1), D (고정 조합의 상태 변환 = T · D_dd, nfix × n),
%              partial (부분 고정 여부), nfix (고정한 조합 수), ps (bootstrapping 성공률)
%   다중 GNSS: DD 는 시스템 안에서만 만들어지므로 (meas_model_rtk) 행마다 기준 위성이 다를 수 있다.
%     시스템마다 정수성이 따로 성립하고, LAMBDA 는 모든 시스템의 DD 를 한꺼번에 푼다.
%
% 1) 고정 대상: 이번 epoch 위상 행에 쓰인 (제외되지 않은) 위성·주파수 중
%      고도각 ≥ ar_elmask_deg, 연속 추적 ≥ ar_min_lock, 기준 위성 제외, rc.ar_excl_sats 제외
%      (그 위성이 DD 의 위성이든 기준 위성이든 뺀다).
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
% 5) 부분 모호정수 결정 (rc.ar_subset ≠ 'full', 전체 고정의 ratio 검정이 실패했을 때만):
%    다중 GNSS 에서는 모호정수 수가 24~34 로 늘어 ratio = s₂/s₁ 가 1 쪽으로 줄어든다 (차원 효과):
%    수렴이 덜 된 몇 개 때문에 epoch 전체가 float 이 된다 → 믿을 만한 부분만 고정한다.
%    'success_rate': LAMBDA 역상관 공간에서 bootstrapping 성공률 ≥ ar_subset_p0 인 가장 긴 꼬리를 고정 (lambda_ils)
%    'elevation'   : 고도각이 가장 낮은 위성의 DD (모든 주파수) 를 하나씩 빼며 전체 고정을 다시 시도 (비교용)
%    부분집합에도 같은 ratio 검정 (ar_ratio) 과 최소 수 (ar_min_amb) 를 적용한다.
%    고정한 조합 T·a = ǎ 로 4) 와 같은 조건부 해를 계산한다 (D 대신 T·D):
%      나머지 모호정수와 위치는 고정한 조합과의 상관을 통해 함께 좁혀진다.
%    전체 고정을 먼저 시도하므로 ar_subset = 'full' 과 결과가 다른 것은 전체 고정이 실패한 epoch 뿐이다.
%    실험 (2026-12-01, 기선 3개 × 10 경우): success_rate(0.999) 는 35 km G 정지에서 fix +22~36 %, 첫 fix 단축,
%    이동에서는 오고정 증가 (CHWN→PUSN 4 → 8). elevation 은 이동 오고정 급증 (58~202) → 기본 'full'.

fi = struct('ok', false, 'ratio', NaN, 'ratio_full', NaN, 'nb', 0, 's', [NaN NaN], 'sat', [], 'freq', [], 'ref', [], ...
    'T', [], 'N', [], 'a', [], 'D', [], 'n_var_excl', 0, 'partial', false, 'nfix', 0, 'ps', NaN);
xf = x; Pf = P;
k = mi.type == 1 & mi.el >= rc.ar_elmask_deg * pi / 180;
sat = mi.sat(k); f = mi.freq(k); el = mi.el(k);
if isfield(mi, 'ref'), rf = mi.ref(k); else, rf = ref * ones(size(sat)); end
if isempty(sat), return; end
lk = as.lock(sub2ind(size(as.lock), sat, f));
k2 = lk >= rc.ar_min_lock & sat ~= rf & as.act(sub2ind(size(as.act), sat, f)) & as.act(sub2ind(size(as.act), rf, f));
if isfield(rc, 'ar_excl_sats') && ~isempty(rc.ar_excl_sats)
    k2 = k2 & ~ismember(sat, rc.ar_excl_sats) & ~ismember(rf, rc.ar_excl_sats);
end
sat = sat(k2); f = f(k2); rf = rf(k2); el = el(k2);
nb = numel(sat);
fi.nb = nb; fi.sat = sat; fi.freq = f; fi.ref = rf;
if nb < rc.ar_min_amb, return; end
n = numel(x);
D = zeros(nb, n);
D(sub2ind([nb n], (1:nb)', sm.amb(sub2ind(size(sm.amb), sat, f)))) = 1;
D(sub2ind([nb n], (1:nb)', sm.amb(sub2ind(size(sm.amb), rf, f)))) = -1;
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
    D = D(kv, :); Qa = Qa(kv, kv); sat = sat(kv); f = f(kv); rf = rf(kv); el = el(kv);
    nb = numel(sat); fi.nb = nb; fi.sat = sat; fi.freq = f; fi.ref = rf;
    if nb < rc.ar_min_amb, return; end
end
a = D * x;
fi.a = a; fi.D = D;
ratio = @(s) min(s(2) / max(s(1), eps), 999.9);       % RTKLIB 출력과 같이 999.9 로 자름
% 4) 전체 고정
[F, s, info, ~, ps] = lambda_ils(a, Qa, 2);
if info ~= 0, return; end
T = eye(nb);
fi.s = s; fi.ratio_full = ratio(s); fi.ratio = fi.ratio_full; fi.ps = ps; fi.N = F(:, 1); fi.T = T;
ok = fi.ratio_full >= rc.ar_ratio;
% 5) 부분 고정 (전체 고정 실패 시). 실패하면 fi 의 ratio·s 는 전체 고정 시도의 값을 그대로 둔다
mode = 'full';
if isfield(rc, 'ar_subset'), mode = lower(rc.ar_subset); end
if ~ok && ~strcmp(mode, 'full')
    switch mode
        case 'success_rate'
            [Fp, sp, ip, Tp, pp] = lambda_ils(a, Qa, 2, rc.ar_subset_p0);
            if ip == 0 && size(Tp, 1) >= rc.ar_min_amb && ratio(sp) >= rc.ar_ratio
                F = Fp; s = sp; T = Tp; ps = pp; ok = true;
            end
        case 'elevation'
            keep = true(nb, 1);
            usat = unique(sat);
            [~, o] = sort(arrayfun(@(q) max(el(sat == q)), usat));   % 고도각 낮은 위성부터
            for q = usat(o)'
                keep(sat == q) = false;                               % 그 위성의 모든 주파수 DD
                if sum(keep) < rc.ar_min_amb, break; end
                [Fp, sp, ip, ~, pp] = lambda_ils(a(keep), Qa(keep, keep), 2);
                if ip == 0 && ratio(sp) >= rc.ar_ratio
                    I = eye(nb); F = Fp; s = sp; T = I(keep, :); ps = pp; ok = true; break
                end
            end
    end
    if ok
        fi.partial = true; fi.s = s; fi.ratio = ratio(s); fi.ps = ps;
    end
end
if ~ok, return; end
fi.T = T; fi.N = F(:, 1); fi.nfix = size(T, 1);
Dk = T * D;                                         % 고정 조합의 상태 변환
fi.D = Dk;
Qk = Dk * P * Dk'; Qk = (Qk + Qk') / 2;
K = (P * Dk') / Qk;
xf = x - K * (Dk * x - fi.N);
Pf = P - K * Dk * P;
Pf = (Pf + Pf') / 2;
fi.ok = true;
end
