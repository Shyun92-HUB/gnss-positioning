function [slip, st, info] = detect_slip(st, t, sat, L, P, lli, lam, opt)
% DETECT_SLIP  반송파 위상 사이클 슬립 검출 (한 수신기, 한 epoch). epoch 단위 TurboEdit.
%
%   [slip, st, info] = detect_slip(st, t, sat, L, P, lli, lam, opt)
%   입력: st  - 이전 상태 (처음엔 [] → 초기화). 위성 번호(sat)로 색인하는 배열
%         t   - 이 epoch 의 시각 [s] (연속 시각, 예: week·604800 + tow)
%         sat - 위성 번호 (n×1)
%         L   - 위상 [cycle] (n×nf, 없으면 NaN 또는 0)
%         P   - 의사거리 [m] (n×nf, 없으면 NaN 또는 0). MW 조합에만 쓴다 ([] 이면 MW 생략)
%         lli - RINEX LLI 플래그 (n×nf, 없으면 NaN)
%         lam - 주파수별 파장 [m]: 1×nf (모든 위성 공통) 또는 n×nf (위성별, 다중 GNSS: signal_rows)
%         opt - cfg.rtk:
%               slip_method   'turboedit' (LLI + GF + MW) | 'gf' (LLI + GF) | 'lli' (LLI 만) | 'gf_mw' (GF + MW, LLI 를 보지 않음)
%                             'lli', 'gf_mw' 는 비교용. 공백(max_out_s)은 어느 방식에서나 본다.
%                             'gf_mw' 는 반 사이클 표시(bit 1)도 무시하고, 단일 주파수 epoch 에서는 공백만 본다
%               slip_gf_m     GF 예측 잔차 임계값 [m]
%               slip_mw_k     MW 판정 배수 k (|r| > k σ √(1 + 1/n))
%               slip_mw_sig_min, slip_mw_sig_init  MW σ 하한 / 초기 구간(n < slip_mw_min_n) σ 하한 [WL cycle]
%               slip_mw_min_n 이 개수 이상 쌓이면 추정 σ 사용
%               slip_mw_tau_s MW 평균·분산의 망각 시정수 [s]
%               max_out_s     이보다 오래 끊기면 재시작
%               slip_lli      'reset' (필드 없을 때, RTKLIB 과 같음) | 'verify' (default.json 기본):
%                             LLI 추적 끊김 표시를 GF·MW 로 확인 (아래 1')
%               slip_lli_gf_m 'verify' 에서 LLI 표시를 무시할 GF 예측 잔차 상한 [m] (기본 0.02)
%               slip_lli_gap_s 'verify' 에서 마지막 이중 주파수 GF 부터 확인할 수 있는 최대 간격 [s]
%                             (default.json 10). 30 s 자료는 이 간격을 넘으므로 'reset' 과 같이 동작한다:
%                             30 s 간격에서는 슬립 아닌 GF 예측 잔차 99.9 % 가 24~34 mm 라 2 cm 확인이 약하고,
%                             시험 (SUWN→ANSG 이동 + 전리층, 하루 30 s) 에서 오고정 0 → 10 이 됐다.
%                             1 s 자료의 L2 끊김은 대부분 몇 초라 10 s 안에 확인된다.
%   출력: slip - n×nf 논리. true 이면 그 위성·주파수의 모호정수를 다시 시작해야 함
%         st   - 갱신된 상태
%         info - src (n×1): 0 없음, 1 LLI, 2 GF, 3 공백(새로 보이거나 max_out_s 초과), 4 MW
%                          (여러 개면 앞 순서: 공백 → LLI → GF → MW)
%                gf, dgf (n×1) GF [m] 와 예측 잔차 [m]
%                mw, dmw, mw_thr (n×1) MW [WL cycle], 평균 대비 잔차, 임계값
%                lli_kept (n×1) LLI 표시가 있었지만 GF·MW 가 연속이라 무시한 위성 ('verify')
%                hold (n×nf) 확인을 미룬 위상: 이번 epoch 측정에서 빼야 함 ('verify')
%
% 방법:
%   1) LLI: (LLI & 3) ≠ 0 → 그 주파수 슬립.  bit 0 = 추적 끊김(loss of lock), bit 1 = 반 사이클 모호
%      1 s 데이터 진단 (2026-12-01 00~03 h, 6개 국토지리정보원 관측소): 약한 위성(SNR 31~34 dBHz)에서
%      bit 0 이 2~3 초마다 반복되고, 바로 앞 1 s 에서 GF 가 5 cm 넘게 변한 경우는 0~10 % 였다
%      (Trimble Alloy 인 CHWN 만 63 %). 대부분 실제 슬립이 아닌데 모호정수가 매번 재시작된다
%      → slip_lli = 'verify' 로 GF·MW 가 연속이면 표시를 무시할 수 있게 했다 (1').
%   2) GF (이중 주파수): GF = λ₁φ₁ − λ₂φ₂ = (I₂ − I₁) + λ₁N₁ − λ₂N₂ + (위상 편향, 상수)
%      거리·시계·대류권이 소거되고 전리층과 모호정수만 남는다.
%      검정량: 직전 두 epoch 로 선형 예측한 잔차 (등간격이면 2차 차분 GF_k − 2GF_{k−1} + GF_{k−2}),
%              직전 하나뿐이면 1차 차분.  |d| > slip_gf_m 이면 모든 주파수 슬립.
%      RTKLIB 은 1차 차분을 쓴다. 30 s 간격 SEJN·CNJU 에서는 전리층 변화율 때문에 슬립 아닌 epoch 의
%      |ΔGF| 95% 가 20 mm, 0.05 m 초과가 하루 150~230 건이었다 → 선형 예측으로 95% 11 mm (test_slip).
%      한계: λ₁ΔN₁ ≈ λ₂ΔN₂ 인 조합. 예 (9, 7): ΔGF = 3 mm, (4, 3): 29 mm, (1, 1): −54 mm (경계)
%   3) MW (Melbourne-Wübbena, TurboEdit 의 핵심, Blewitt 1990):
%        MW = (f₁Φ₁ − f₂Φ₂)/(f₁ − f₂) − (f₁P₁ + f₂P₂)/(f₁ + f₂)     [m],  Φ = λφ
%           = λ_WL (N₁ − N₂) + 위상·코드 편향(상수) + 코드 잡음·다중경로
%        WL cycle 단위:  MW/λ_WL = (φ₁ − φ₂) − (f₁P₁ + f₂P₂)/((f₁ + f₂) λ_WL),   λ_WL = c/(f₁ − f₂) = 0.862 m
%      기하·시계·대류권·전리층(1차)이 모두 소거되어 일정한 값 + 잡음. 슬립이면 ΔN₁ − ΔN₂ cycle 만큼 계단.
%      → GF 가 못 보는 (9,7)(ΔWL = 2), (4,3)·(5,4)(ΔWL = 1) 를 볼 수 있다. 둘 다 못 보는 것은 (1,1) 류.
%      검정: 이번 값과 지금까지의 평균 m 의 차 r = MW − m,  |r| > k σ √(1 + 1/n)  (평균 자체의 불확실성 포함)
%      평균·분산은 지수 망각 재귀식 (a = 1 / min(n, τ/Δt)):
%        m ← m + a d,   v ← (1 − a)(v + a d²),   d = MW − m(이전)
%      a = 1/n 이면 Blewitt 의 누적 평균·분산과 같고, n 이 τ/Δt 를 넘으면 최근 τ 초에 가중을 둔다.
%      설계 이유 (SEJN·CNJU 30 s, 고도 15° 이상 진단): 전체 구간 평균은 다중경로로 MW 가 천천히 움직이는 것을
%        따라가지 못해 σ 가 커지고(오경보 0.14~0.31 %, 1-cycle 검출 38~73 %), τ = 600 s 망각은
%        오경보 0.03 %, 1-cycle 검출 59~76 %, 2-cycle 93~100 % 였다.
%      초기 구간(n < slip_mw_min_n)은 σ 추정이 불안정하므로 σ 하한을 slip_mw_sig_init 로 크게 둔다.
%   4) 공백: 처음 보이는 위성, 또는 마지막 위상 이후 max_out_s 가 지나면 슬립으로 본다
%      (RTKLIB 은 maxout = 5 epoch 동안 안 보이면 모호정수 상태를 지운다 → 같은 효과)
%   슬립이 하나라도 걸리면 GF·MW 이력을 이번 값부터 새로 시작한다.
%   MW 는 코드 이상치에도 걸리지만, 그때 모호정수를 다시 시작하는 비용은 작다 (보수적 선택).
%
% 설계 이유: 순수 함수 (상태를 입력·출력으로 주고받음) → 기준국·이동국에 각각 하나씩 쓰고,
%   테스트에서 한 위성 시계열만 따로 넣어 볼 수 있다. 원래 TurboEdit 는 하루치를 앞뒤로 훑는 후처리지만
%   엔진이 epoch 단위(실시간 가능) 구조라 과거 값만 쓰는 재귀형으로 구현했다.

nmax = 168;                                    % 내부 위성번호 1..max_sat (gnss_const, G 1-32 … J 159-168)
n = numel(sat);
nf = size(L, 2);
if size(lam, 1) == 1, lam = repmat(lam, max(n, 1), 1); end   % 위성별 파장 (시스템마다 주파수가 다름)
if isempty(st)
    % t: 마지막 위상 시각, gf/gf2: 직전·그 전 GF [m] (슬립·공백 뒤에는 gf2 없음), tg/tg2: 그 시각
    % mwn/mwm/mwv: MW 개수·평균·분산 [WL cycle]
    z = nan(nmax, 1);
    st = struct('t', z, 'gf', z, 'gf2', z, 'tg', z, 'tg2', z, ...
                'mwn', zeros(nmax, 1), 'mwm', z, 'mwv', z);
end
use_mw = any(strcmp(opt.slip_method, {'turboedit', 'gf_mw'})) && nf >= 2 && ~isempty(P);
use_gf = ~strcmp(opt.slip_method, 'lli');
use_lli = ~strcmp(opt.slip_method, 'gf_mw');
c = 299792458;                                 % gnss_const().c 와 같음 (f = c/λ)
% LLI 처리: 'reset' (기본, RTKLIB 과 같음: 표시되면 슬립) | 'verify' (GF·MW 로 확인, 1') 참고)
lli_mode = 'reset'; lli_gf = 0.02; lli_gap = 10;
if isfield(opt, 'slip_lli'), lli_mode = opt.slip_lli; end
if isfield(opt, 'slip_lli_gf_m'), lli_gf = opt.slip_lli_gf_m; end
if isfield(opt, 'slip_lli_gap_s'), lli_gap = opt.slip_lli_gap_s; end
verify = strcmp(lli_mode, 'verify') && use_lli && use_gf;      % LLI 만 쓰면 확인할 GF 가 없으므로 'reset' 과 같다
% 한쪽 주파수만 빠진 동안 GF·MW 이력을 유지할지. LLI 를 보지 않을 때 이력을 지우면, 빠진 사이의 슬립을 알 길이 없어
% 틀린 모호정수를 계속 쓰게 된다 → 유지했다가 다시 잡힌 epoch 에서 공백을 건너 비교한다.
keep_hist = verify || ~use_lli;
if ~isfield(st, 'pend'), st.pend = false(nmax, nf); end   % 'verify': 확인을 미룬 LLI 표시
slip = false(n, nf);
hld = false(n, nf);
src = zeros(n, 1);
lkept = false(n, 1);
has = isfinite(L) & L ~= 0;
gf = nan(n, 1); dgf = nan(n, 1); mw = nan(n, 1); dmw = nan(n, 1); mthr = nan(n, 1);
for i = 1:n
    s = sat(i);
    if s < 1 || s > nmax || ~any(has(i, :)), continue; end
    % 4) 공백
    dt = t - st.t(s);
    gap = ~(dt <= opt.max_out_s);              % NaN(처음) 포함
    if gap
        slip(i, has(i, :)) = true; src(i) = 3;
    end
    % 1) LLI 표시 (적용 여부는 GF·MW 를 본 뒤 정한다: slip_lli = 'verify')
    lf = false(1, nf); lh = false(1, nf);
    for f = 1:nf
        if use_lli && has(i, f) && isfinite(lli(i, f))
            b = bitand(uint8(lli(i, f)), 3);
            lf(f) = b ~= 0;                        % bit 0 추적 끊김 또는 bit 1 반 사이클
            lh(f) = bitand(b, 2) ~= 0;             % 반 사이클 모호 (GF 로 확인하지 않고 항상 슬립)
        end
    end
    dual = nf >= 2 && all(has(i, 1:2));
    % 2) GF
    gfs = false; dtg = t - st.tg(s);
    if dual
        gf(i) = lam(i, 1) * L(i, 1) - lam(i, 2) * L(i, 2);
        if ~gap && isfinite(st.gf(s))
            if isfinite(st.gf2(s))
                rate = (st.gf(s) - st.gf2(s)) / (st.tg(s) - st.tg2(s));
                dgf(i) = gf(i) - (st.gf(s) + rate * (t - st.tg(s)));   % 선형 예측 잔차
            else
                dgf(i) = gf(i) - st.gf(s);                              % 1차 차분
            end
            gfs = use_gf && abs(dgf(i)) > opt.slip_gf_m;
        end
    end
    % 3) MW
    mws = false; mw_est = false;
    mw_ok = use_mw && dual && all(isfinite(P(i, 1:2)) & P(i, 1:2) ~= 0);
    if mw_ok
        fr = c ./ lam(i, 1:2);                 % 이 위성의 두 주파수 [Hz]
        lwl = c / (fr(1) - fr(2));             % 와이드레인 파장 (GPS L1/L2 0.862 m, Galileo E1/E5b 0.814 m)
        mw(i) = (L(i, 1) - L(i, 2)) - (fr(1) * P(i, 1) + fr(2) * P(i, 2)) / ((fr(1) + fr(2)) * lwl);
        nn = st.mwn(s);
        if ~gap && nn >= 1
            neff = max(1, min(nn, opt.slip_mw_tau_s / max(dt, eps)));
            if nn >= opt.slip_mw_min_n, smin = opt.slip_mw_sig_min; else, smin = opt.slip_mw_sig_init; end
            sig = max(sqrt(max(st.mwv(s), 0)), smin);
            dmw(i) = mw(i) - st.mwm(s);
            mthr(i) = opt.slip_mw_k * sig * sqrt(1 + 1 / neff);
            mws = abs(dmw(i)) > mthr(i);
            mw_est = nn >= opt.slip_mw_min_n;      % 평균·σ 가 충분히 쌓였음
        end
    end
    % 1') LLI 확인 (slip_lli = 'verify'): 추적 끊김 표시(bit 0)만 있고, 이중 주파수 GF 예측 잔차가
    %     slip_lli_gf_m 보다 작고, 충분히 쌓인 MW 도 연속이면 표시를 무시하고 모호정수를 유지한다.
    %     못 보는 조합: GF 는 |λ₁ΔN₁ − λ₂ΔN₂| < slip_lli_gf_m, MW 는 ΔN₁ = ΔN₂ 를 못 본다.
    %     둘을 함께 피하는 최소 조합은 (1,1) 인데 ΔGF = −5.4 cm 라 2 cm 임계값에서 걸린다.
    %     확인할 수 없으면 (단일 주파수, 공백 직후, MW 이력 부족, 반 사이클) 지금처럼 슬립으로 본다.
    %     1 s 진단: 표시의 약 80 % 는 약한 위성에서 L2 가 몇 초 끊겼다가 다시 잡힐 때 난다
    %     (그 epoch 에 L2 없음 또는 직전 epoch 에 L2 없음). 그래서 'verify' 에서는 L2 가 빠진 동안
    %     GF·MW 이력을 지우지 않고, 마지막 GF 가 slip_lli_gap_s 이내이면 공백을 건너 선형 예측으로 확인한다.
    %     (30 s 자료는 마지막 GF 가 slip_lli_gap_s 보다 오래되어 확인하지 않고 'reset' 처럼 슬립으로 본다.)
    %     표시가 단일 주파수 epoch 에 나면 (L1 또는 L2 한쪽만 있음) 그 자리에서는 확인할 수 없다.
    %     이때는 표시된 위상을 이번 epoch 측정에서 빼고 (hold) 확인을 미룬다 (pend). 다음 이중 주파수
    %     epoch 에서 공백을 건너 GF·MW 로 확인해 연속이면 모호정수 유지, 아니면 미룬 주파수까지 슬립.
    %     확인할 길이 없어지면 (마지막 GF 가 slip_lli_gap_s 보다 오래됨, MW 이력 부족) 바로 슬립.
    keep = false;
    if verify && gap
        st.pend(s, :) = false;
    elseif verify
        cand = st.pend(s, 1:nf) | (lf & ~lh);
        if any(cand)
            can_now = dual && isfinite(dgf(i)) && dtg <= lli_gap && mw_est;
            can_later = isfinite(st.tg(s)) && t - st.tg(s) <= lli_gap && st.mwn(s) >= opt.slip_mw_min_n;
            if can_now
                if ~gfs && ~mws && abs(dgf(i)) <= lli_gf
                    keep = true;                   % 표시(이번 + 미룬 것) 무시, 모호정수 유지
                else
                    slip(i, cand) = true;
                    if src(i) == 0, src(i) = 1; end
                end
                st.pend(s, :) = false;
            elseif can_later && ~gfs && ~mws
                hld(i, cand & has(i, :)) = true;   % 이번 측정에서 빼고 확인을 미룸
                st.pend(s, 1:nf) = cand;
            else
                slip(i, cand) = true;
                if src(i) == 0, src(i) = 1; end
                st.pend(s, :) = false;
            end
        end
    end
    lkept(i) = keep;
    if any(lh) || (~verify && any(lf))
        slip(i, lf) = true;                        % 'reset', 또는 반 사이클 표시
        if src(i) == 0, src(i) = 1; end
    end
    if gfs
        slip(i, has(i, :)) = true;
        if src(i) == 0, src(i) = 2; end
    end
    if mws
        slip(i, has(i, :)) = true;
        if src(i) == 0, src(i) = 4; end
    end
    % 이력 갱신: 슬립·공백이면 이번 값부터 새로 시작
    reset = any(slip(i, :));
    if dual
        if reset || ~isfinite(st.gf(s))
            st.gf2(s) = NaN; st.tg2(s) = NaN;
        else
            st.gf2(s) = st.gf(s); st.tg2(s) = st.tg(s);
        end
        st.gf(s) = gf(i); st.tg(s) = t;
    elseif ~keep_hist || reset
        st.gf(s) = NaN; st.gf2(s) = NaN;   % keep_hist: L2 만 빠진 동안은 이력 유지 (공백 건너 예측)
    end
    if mw_ok
        if reset || st.mwn(s) == 0
            st.mwn(s) = 1; st.mwm(s) = mw(i); st.mwv(s) = 0;
        else
            nn = st.mwn(s) + 1;
            a = 1 / max(1, min(nn, opt.slip_mw_tau_s / max(dt, eps)));
            d = mw(i) - st.mwm(s);
            st.mwm(s) = st.mwm(s) + a * d;
            st.mwv(s) = (1 - a) * (st.mwv(s) + a * d^2);
            st.mwn(s) = nn;
        end
    elseif ~keep_hist || reset
        st.mwn(s) = 0;
    end
    st.t(s) = t;
end
info = struct('src', src, 'gf', gf, 'dgf', dgf, 'mw', mw, 'dmw', dmw, 'mw_thr', mthr, 'lli_kept', lkept, 'hold', hld);
end
