function ob = rtk_synth(tpl, posf, nav, cfg, N, lam, slip)
% RTK_SYNTH  (테스트용) 템플릿 관측의 시각·위성으로 한 수신기의 코드·위상을 합성한다 ([P S L] × L1, L2).
%
%   ob = rtk_synth(tpl, posf, nav, cfg, N, lam, slip)
%   tpl  - read_rinex_obs 결과 (시각·위성 목록, 열 [C1C S1C L1C C2W S2W L2W])
%   posf - @(j) epoch j 의 수신기 ECEF (1×3)
%   N    - 32×2 정수 모호정수 [cycle],  lam - [λ1 λ2]
%   slip - [] 또는 struct(sat, j0, dn): epoch j0 부터 그 위성 위상에 dn(f) cycle 더함 (LLI 없음)
%
% 모델: G = ρ − c·dts + T(건조 × NMF) + c·dtr (dtr: epoch 마다 무작위, 이중차분으로 소거), 전리층 0
%   P_f = G + eratio·σ·n,   φ_f = G/λ_f + N_f + σ/λ_f·n,   σ = √(a² + b²/sin²el)  (필터 가중치 모델과 같음)
C = gnss_const();
w = cfg.weight;
ob = tpl;
ob.val(:) = NaN; ob.lli(:) = 0;
first = find([true; diff(ob.epoch_idx) ~= 0]); last = [first(2:end) - 1; numel(ob.epoch_idx)];
for j = 1:numel(first)
    r = first(j):last(j);
    i = ob.epoch_idx(r(1));
    x = posf(j);
    llh = ecef2llh(x);
    cdtr = 3e4 * randn;
    P = tpl.val(r, 1); P(~isfinite(P)) = 2.2e7;
    for it = 1:3
        sv = sat_posclk(ob.ep_week(i), ob.ep_tow(i), ob.sat(r), P, nav);
        rho = geodist(sv.rs, x);
        [~, el] = sat_azel(sv.rs, x);
        T = trop_saastamoinen(llh, pi / 2, 0) * trop_nmf(ob.ep_week(i), ob.ep_tow(i), llh, el);
        G = rho - C.c * sv.dts + T + cdtr;
        P = G;
    end
    ok = sv.ok & el > 0;
    sig = sqrt(w.a^2 + w.b^2 ./ sin(max(el, 0.01)).^2);
    for f = 1:2
        Pf = G + w.eratio * sig .* randn(numel(r), 1);
        Lf = G / lam(f) + N(ob.sat(r), f) + sig / lam(f) .* randn(numel(r), 1);
        if ~isempty(slip) && j >= slip.j0
            Lf(ob.sat(r) == slip.sat) = Lf(ob.sat(r) == slip.sat) + slip.dn(f);
        end
        Pf(~ok) = NaN; Lf(~ok) = NaN;
        ob.val(r, 3 * f - 2) = Pf; ob.val(r, 3 * f - 1) = 45; ob.val(r, 3 * f) = Lf;
    end
end
end
