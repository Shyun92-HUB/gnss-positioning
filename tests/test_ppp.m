function test_ppp()
% TEST_PPP  PPP 엔진: (1) 합성 관측 (참값을 아는 독립 순방향 모델) (2) SUWN 하루 정지 PPP vs IGS20
%           (3) RTKLIB 비교 (4) 동적 PPP (5) G+E 정지 PPP (ISB 추정, OSB 있음/없음)
%           (6) CHWN G+E+C+J (CODE MGEX, 참값 없음 → G 단독과의 일관성).
%   CODE 제품(data/products), ANTEX 가 없으면 건너뛴다.
fprintf('test_ppp\n');
root = fileparts(fileparts(mfilename('fullpath')));
cfg = load_config('config/suwn_ppp_static.json', root);
need = [cfg.data.sp3(:)', {cfg.data.clk, cfg.data.bia, cfg.data.antex, cfg.data.obs}];
if ~all(cellfun(@(p) isfile(fullfile(root, p)), need)), fprintf('  [skip] 제품 또는 관측 파일 없음\n'); return; end
C = gnss_const();
xs = [-3062023.48960755, 4055447.72548554, 3841818.05791009];   % SUWN IGS20 표지 (CODE 주간 SNX)
llh = ecef2llh(xs); Rn = rot_ecef2enu(llh(1), llh(2));
ref = xs + 1.570 * Rn(3, :);                                     % SNX 편심 UNE 1.570 → ARP (= RINEX 표지)
check(norm(ref - cfg.data.ref_xyz(:)') < 1e-3, '설정 ref_xyz = SNX 표지 + 1.570 m 위 (ARP)');

% ---------------- (1) 합성: 보정 항을 끈 순방향 모델로 3 시간 관측을 만들고 참값 복원
sp = signal_plan(cfg);
nav = read_rinex_nav(fullfile(root, cfg.data.nav));
ob = read_rinex_obs(fullfile(root, cfg.data.obs), struct('systems', 'G', ...
    'codes', {reshape([sp.codes; sp.snr; sp.phase], 1, [])}));
c2 = cfg;
c2.ppp.sat_ant = false; c2.ppp.osb = false; c2.ppp.tide = false; c2.ppp.windup = false; c2.ppp.ant_corr = 'none';
c2.rtk.slip_method = 'gf';                 % 합성 코드 잡음(σ ≈ 1 m)이 MW 에 그대로 들어가므로 GF·LLI 만
pp = ppp_products(c2, ob.header, sp);
keep = ob.ep_tow(ob.epoch_idx) - ob.ep_tow(1) < 3 * 3600;
fn = {'epoch_idx', 'week', 'tow', 'sys', 'prn', 'sat', 'val', 'lli', 'ssi'};
so = ob;
for k = 1:numel(fn), if isfield(ob, fn{k}), so.(fn{k}) = ob.(fn{k})(keep, :); end, end
rng(7);
B = 50 * randn(32, 1);                                 % IF 모호 참값 [m]
lam = C.c ./ sp.freq(:)'; co = sp.coef(:)';
w = cfg.weight;
zt = @(t) 0.12 + 0.03 * sin(2 * pi * t / 21600);       % ZWD 참값 [m]
ct = @(t) 3000 + 0.05 * t;                             % 수신기 시계 참값 [m]
zhd = trop_saastamoinen(ecef2llh(ref), pi / 2, 0);
ue = unique(so.epoch_idx);
t0 = ob.ep_tow(ue(1));
slip_ep = ue(200); slip_sat = NaN;
for q = 1:numel(ue)
    e = ue(q); r = find(so.epoch_idx == e);
    s = so.sat(r); t = ob.ep_tow(e) - t0;
    P = 2.2e7 * ones(numel(r), 1);
    for it = 1:2
        sv = sat_posclk_prec(ob.ep_week(e), ob.ep_tow(e), s, P, pp.peph);
        [rho, ~] = geodist(sv.rs, ref); P = rho - C.c * sv.dts + ct(t);
    end
    [~, el] = sat_azel(sv.rs, ref);
    [mh, mw] = trop_nmf(ob.ep_week(e), ob.ep_tow(e), ecef2llh(ref), el);
    m = rho - C.c * sv.dts + zhd * mh + zt(t) * mw + ct(t);
    sl = sp.amp * sqrt(w.a^2 + w.b^2 ./ sin(max(el, 0.05)).^2);
    Pif = m + w.eratio * sl .* randn(numel(r), 1);
    Lif = m + B(s) + sl .* randn(numel(r), 1);
    L = Lif ./ lam;                                    % 주파수별 위상 [cycle]: Σ co_k λ_k L_k = Lif
    if e == slip_ep                                    % 위성 하나 L1 에 +10 cycle 슬립 (LLI 없음 → GF 로 검출)
        [~, kk] = max(el); slip_sat = s(kk); L(kk, 1) = L(kk, 1) + 10;
    end
    if ~isnan(slip_sat) && e > slip_ep
        kk = find(s == slip_sat); L(kk, 1) = L(kk, 1) + 10;
    end
    so.val(r, :) = [Pif, 45 * ones(numel(r), 1), L(:, 1), Pif, 45 * ones(numel(r), 1), L(:, 2)];
    so.lli(r, :) = 0;
end
so.ep_week = ob.ep_week; so.ep_tow = ob.ep_tow;
[s1, ~, a1] = run_ppp(c2, so, nav, sp);
v = s1.valid;
iv = find(v);
E = (Rn * (s1.x(iv, :) - ref)')';
tt = (s1.tow(iv) - t0) / 3600;
kl = tt > 2.5;
ezwd = s1.zwd(iv) - zt(s1.tow(iv) - t0);
eclk = s1.clk(iv) - ct(s1.tow(iv) - t0);
nis = s1.nis(iv) ./ s1.nis_dof(iv);
fprintf('  합성 3 h (위성 L1 슬립 G%02d @ %.2f h, GF 검출 %d): 마지막 30분 오차 E %+.1f N %+.1f U %+.1f mm, ZWD %+.1f mm, 시계 %+.1f mm\n', ...
    slip_sat, (ob.ep_tow(slip_ep) - t0) / 3600, a1.nslip(2), 1e3 * mean(E(kl, :)), 1e3 * mean(ezwd(kl)), 1e3 * mean(eclk(kl)));
Pn = zeros(sum(kl), 1); kk = find(kl);
for q = 1:numel(kk)
    Pe = Rn * squeeze(s1.Pxyz(iv(kk(q)), :, :)) * Rn';
    Pn(q) = E(kk(q), :) / Pe * E(kk(q), :)';
end
fprintf('           평균 NIS/dof %.2f (기대 1), 마지막 30분 평균 NEES %.2f (기대 3, 시간 상관이라 참고값)\n', mean(nis), mean(Pn));
check(all(v(ue(2:end))) && a1.nslip(2) >= 1 && all(abs(mean(E(kl, :))) < 0.01) && abs(mean(ezwd(kl))) < 0.01, ...
    '합성: 모든 epoch 해, 슬립 검출, 2.5 h 뒤 위치 오차 < 1 cm, ZWD 오차 < 1 cm');
check(abs(mean(nis) - 1) < 0.15, '합성: NIS/dof 평균 ≈ 1 (측정 분산 모델이 잡음과 일치)');

% ---------------- (2) SUWN 하루 정지 PPP (모든 보정)
tic; [sol, res, aux] = run_positioning(cfg); rt = toc;
v = sol.valid; iv = find(v);
E = (Rn * (sol.x(iv, :) - ref)')';
tt = (sol.tow(iv) - sol.tow(1)) / 3600;
fprintf('  SUWN 하루 (%.1f s): 해 %d / %d epoch, 슬립 [LLI GF 공백 MW] %s, 재초기화 %d\n', rt, numel(iv), numel(sol.tow), ...
    mat2str(aux.nslip(1:4)), sum(sol.reinit));
fprintf('  %s\n', aux.pp.info);
for hh = [0.5 1 2 6 24]
    k = find(tt <= hh, 1, 'last');
    sd = sqrt(diag(Rn * squeeze(sol.Pxyz(iv(k), :, :)) * Rn'));
    fprintf('    %4.1f h: E %+6.1f N %+6.1f U %+6.1f mm  (σ %.1f %.1f %.1f)  ZTD %.3f m\n', hh, 1e3 * E(k, :), 1e3 * sd, sol.ztd(iv(k)));
end
e3 = vecnorm(E, 2, 2);
kc = find(e3 >= 0.1, 1, 'last');
if isempty(kc), tc = 0; else, tc = tt(min(kc + 1, numel(tt))); end
p = res.type == 1 & ~res.excluded; c = res.type == 2 & ~res.excluded;
fprintf('  수렴 (3D 오차가 이후 계속 < 10 cm): %.2f h,  사후 잔차 RMS: 위상 %.2f cm, 코드 %.2f m\n', tc, 100 * rms_(res.v(p)), rms_(res.v(c)));
check(all(abs(E(end, :)) < 0.02) && tc < 2, 'SUWN 정지 PPP: 24 h 뒤 E, N, U 모두 < 2 cm (IGS20 기준), 10 cm 수렴 < 2 h');

% ---------------- (3) RTKLIB 2.4.3 ppp-static 과 비교 (data/rtklib/suwn_ppp_static_rtklib.pos 가 있을 때)
%   만드는 법: write_rtklib_conf → rnx2rtkp -k <conf> -o <pos> <obs> <nav> <sp3 ×3> <clk>  (docs/README.md)
fr = fullfile(root, 'data', 'rtklib', 'suwn_ppp_static_rtklib.pos');
if isfile(fr)
    rk = read_rtklib_pos(fr);
    Er = (Rn * (rk.x - ref)')'; tr = (rk.tow - sol.tow(1)) / 3600;
    e3r = vecnorm(Er, 2, 2); kr = find(e3r >= 0.1, 1, 'last');
    [~, i1, i2] = intersect(round(sol.tow(iv)), round(rk.tow));
    D = E(i1, :) - Er(i2, :); m = tt(i1) >= 6;
    fprintf('  RTKLIB ppp-static: 24 h E %+.1f N %+.1f U %+.1f mm, 10 cm 수렴 %.2f h (내 %.2f h)\n', 1e3 * Er(end, :), tr(min(kr + 1, end)), tc);
    fprintf('  내 − RTKLIB (6~24 h): 평균 E %+.1f N %+.1f U %+.1f, RMS E %.1f N %.1f U %.1f mm\n', 1e3 * mean(D(m, :)), 1e3 * sqrt(mean(D(m, :).^2)));
    check(all(abs(mean(D(m, :))) < 0.01) && all(sqrt(mean(D(m, :).^2)) < 0.02), ...
        'RTKLIB ppp-static 과 수렴 뒤(6~24 h) 평균 차 < 1 cm, RMS < 2 cm');
else
    fprintf('  [skip] RTKLIB PPP 결과 없음 (%s)\n', fr);
end

% ---------------- (4) SUWN 동적(kinematic) PPP: 매 epoch 위치를 새로 풀어 정지국을 이동체처럼 처리
ck = load_config('config/suwn_ppp_kin.json', root);
sk = run_positioning(ck);
iv = find(sk.valid); E = (Rn * (sk.x(iv, :) - ref)')'; tt = (sk.tow(iv) - sk.tow(1)) / 3600;
m = tt >= 3;
rm = sqrt(mean(E(m, :).^2)); p95 = prctile_(vecnorm(E(m, :), 2, 2), 95);
fprintf('  동적 PPP 3~24 h (%d epoch): RMS E %.1f N %.1f U %.1f cm, 95%% 3D %.1f cm\n', sum(m), 100 * rm, 100 * p95);
if isfile(ck.data.rtklib_pos) || isfile(fullfile(root, ck.data.rtklib_pos))
    rk = read_rtklib_pos(fullfile(root, ck.data.rtklib_pos));
    Er = (Rn * (rk.x - ref)')'; mr = (rk.tow - sk.tow(1)) / 3600 >= 3;
    fprintf('  RTKLIB ppp-kine 3~24 h: RMS E %.1f N %.1f U %.1f cm, 95%% 3D %.1f cm\n', 100 * sqrt(mean(Er(mr, :).^2)), ...
        100 * prctile_(vecnorm(Er(mr, :), 2, 2), 95));
end
check(all(rm < 0.03) && p95 < 0.1, '동적 PPP: 수렴 뒤(3~24 h) E, N, U RMS < 3 cm, 95%% 3D < 10 cm');

% ---------------- (5) SUWN G+E 정지 PPP: 시스템 간 Bias(ISB, E − G) 1 개를 더 추정
%   (a) CODE OSB 사용, Galileo E1+E5a (C1X+C5X): CODE 시계 기준 (C1C, C5Q) 과 같은 주파수
%   (b) 기본 PPP (OSB 없음), Galileo E1+E5b (C1X+C7X): CODE OSB 에 C7* 가 없어 (a) 로는 못 푸는 조합
cg = load_config('config/suwn_ppp_ge_static.json', root);
if ~isfile(fullfile(root, cg.data.obs)), fprintf('  [skip] G+E 관측 없음\n'); return; end
cb = cg; cb.ppp.osb = false; cb.signals.E = {'C1X', 'C7X'};
cs = {'G+E E1+E5a, CODE OSB', cg; 'G+E E1+E5b, OSB 없음', cb};
for i = 1:2
    [sg, rg, ag] = run_positioning(cs{i, 2});
    iv = find(sg.valid); E = (Rn * (sg.x(iv, :) - ref)')'; tt = (sg.tow(iv) - sg.tow(1)) / 3600;
    e3 = vecnorm(E, 2, 2);
    kc = find(e3 >= 0.1, 1, 'last'); if isempty(kc), tc = 0; else, tc = tt(min(kc + 1, end)); end
    m = tt >= 1; isb = sg.isb(iv(m));
    q = rg.type == 2 & ~rg.excluded; ss = sat_sys(rg.sat);
    rr = arrayfun(@(s) rms_(rg.v(q & ss == s)), ag.sp.sys);
    fprintf('  %s: 위성 G %.1f + E %.1f, 24 h E %+.1f N %+.1f U %+.1f mm, 10 cm 수렴 %.2f h, ISB %.2f~%.2f m, 코드 잔차 G %.2f E %.2f m\n', ...
        cs{i, 1}, mean(sg.ns_sys(iv, 1)), mean(sg.ns_sys(iv, 2)), 1e3 * E(end, :), tc, min(isb), max(isb), rr);
    check(numel(iv) >= numel(sg.tow) - 1 && all(abs(E(end, :)) < 0.02) && tc < 1 && max(isb) - min(isb) < 0.5, ...
        sprintf('SUWN %s: 해 %d epoch, 24 h 뒤 E, N, U < 2 cm (IGS20), 10 cm 수렴 < 1 h, 1 h 뒤 ISB 변동 < 0.5 m', cs{i, 1}, numel(iv)));
end

% ---------------- (6) CHWN G+E+C+J (CODE MGEX): BeiDou B1C+B2a, QZSS L1+L5, ISB 3 개
%   CHWN 은 IGS20 참값이 없어 같은 제품의 G 단독 24 h 해와의 일관성, 시스템별 코드 잔차로 확인한다.
cm = load_config('config/chwn_ppp_gecj_static.json', root);
need = [cm.data.sp3(:)', {cm.data.clk, cm.data.bia, cm.data.obs}];
if ~all(cellfun(@(p) isfile(fullfile(root, p)), need)), fprintf('  [skip] MGEX 제품 또는 CHWN 관측 없음\n'); return; end
c1 = cm; c1.systems = {'G'}; c1.signals = struct('G', {cm.signals.G});
s1 = run_positioning(c1);
[sm, rm_, am] = run_positioning(cm);
x1 = s1.x(find(s1.valid, 1, 'last'), :); iv = find(sm.valid);
ll = ecef2llh(x1); Rc = rot_ecef2enu(ll(1), ll(2));
d = 1e3 * (Rc * (sm.x(iv(end), :) - x1)')';
q = rm_.type == 2 & ~rm_.excluded; ss = sat_sys(rm_.sat);
rr = arrayfun(@(s) rms_(rm_.v(q & ss == s)), am.sp.sys);
fprintf('  CHWN G+E+C+J (MGEX): 위성 %s, 24 h 해 − G 단독 E %+.1f N %+.1f U %+.1f mm, 코드 잔차 %s m (%s)\n', ...
    mat2str(mean(sm.ns_sys(iv, :), 1), 3), d, mat2str(rr, 3), am.sp.sys);
check(numel(iv) >= numel(sm.tow) - 1 && all(rr < 1.5) && norm(d) < 20, ...
    'CHWN G+E+C+J: 모든 epoch 해, 시스템별 코드 잔차 < 1.5 m, 24 h 해가 G 단독과 2 cm 이내');
end

function r = rms_(x), r = sqrt(mean(x.^2)); end
function p = prctile_(x, q), x = sort(x(:)); p = x(max(1, ceil(q / 100 * numel(x)))); end
