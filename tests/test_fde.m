function test_fde()
% TEST_FDE  위성 단위 이상치 검출·제거 (Baarda w-검정, RTKLIB 식 RAIM).
%
% 1) 임계값: k = Φ⁻¹(1 − α₀/2) = 3.29, λ₀ = (k + Φ⁻¹(γ))² = 17.07 (α₀ = 0.001, γ = 0.8)
% 2) w-검정 항등식 (SEJN 실제 기하): Σr_i = m − n,  W 대각이면 w_i = v̂_i/√(Q_v)_ii,
%    사전 정보가 매우 약한 EKF 혁신 w('innov') = LSQ 사후 w('post')
% 3) 합성 데이터 (모델과 똑같은 잡음, test_lsq_synthetic 과 같은 생성법):
%    a) 편향 없음: 측정 하나의 오경보율 ≈ α₀, epoch 오경보율 ≈ 1 − (1 − α₀)^m
%    b) 편향 = MDB_i: 그 위성의 |w_i| > k 비율 ≈ γ = 0.8 (MDB 정의 확인)
%    c) 편향 = 3·MDB_i: 그 위성을 정확히 식별해 빼고, 위치 오차가 편향 없는 경우 수준으로 돌아옴
% 4) 실데이터 SEJN→CNJU (L1): none / wtest(always, global) / raim, EKF none / wtest
%    χ² 검사로 버리던 epoch 를 살리는지, 빠지는 위성의 고도각, 남는 큰 오차 epoch 의 검출 한계
% 5) 6개 기선 × (L1, L1+L2 IF): none vs wtest

fprintf('test_fde\n');
root = fileparts(fileparts(mfilename('fullpath')));
if ~isfile(fullfile(root, 'data', 'raw', 'daily', 'SEJN00KOR_R_20263350000_01D_30S_MO.crx'))
    fprintf('  [skip] 데이터 없음\n'); return;
end

% ---- 1) 임계값
fo = struct('method', 'wtest', 'alpha', 0.001, 'power', 0.8, 'trigger', 'always', 'max_exclude', 2);
[k, lam0] = fde_param(fo);
fprintf('  k = %.4f, λ₀ = %.3f (α₀ = %.3g, γ = %.2f)\n', k, lam0, fo.alpha, fo.power);
check(abs(k - 3.2905) < 1e-3 && abs(lam0 - 17.075) < 0.01, 'w-검정 임계값 3.29, 비중심도 17.07');

% ---- 합성 데이터 준비 (SEJN 실제 위성 배치, SPP 측정 모델)
cfg = load_config('config/sejn_spp_lsq.json', root);
nav = read_rinex_nav(fullfile(root, cfg.data.nav));
obs = read_rinex_obs(fullfile(root, cfg.data.obs), struct('systems', 'G', 'codes', {{'C1C'}}));
sm = struct('pos', 1:3, 'clk', 4, 'n', 4);
x_true = [obs.header.approx_xyz(:); 100];
eps_sel = 1:10:numel(obs.ep_tow);
N = numel(eps_sel);
G = cell(N, 1);
for j = 1:N
    i = eps_sel(j);
    r = find(obs.epoch_idx == i);
    ep = struct('week', obs.ep_week(i), 'tow', obs.ep_tow(i), 'sat', obs.sat(r));
    P = obs.val(r, 1);
    for it = 1:3                                     % 무잡음 합성 의사거리 (자기일관)
        ep.P = P;
        sv = sat_posclk(ep.week, ep.tow, ep.sat, P, nav);
        [v, H, R, mi] = meas_model_spp(x_true, sm, ep, sv, nav, cfg);
        P = nan(numel(r), 1);
        P(mi.idx) = ep.P(mi.idx) - v;
    end
    ep.P = P;
    G{j} = struct('ep', ep, 'H', H, 'R', R, 'mi', mi);
end

% ---- 2) w-검정 항등식
g = G{1};
rng(11);
ep = g.ep; ep.P(g.mi.idx) = ep.P(g.mi.idx) + sqrt(diag(g.R)) .* randn(numel(g.mi.idx), 1);
sv = sat_posclk(ep.week, ep.tow, ep.sat, ep.P, nav);
fun = @(x) meas_model_spp(x, sm, ep, sv, nav, cfg);
[x, Pc, info] = lsq_solve(fun, x_true, cfg.lsq);
Rr = diag(info.sig.^2);
[w, ~, rr] = wtest(info.v, info.H, Rr, Pc, 'post', lam0);
Qv = Rr - info.H * Pc * info.H';
e1 = abs(sum(rr) - info.dof);
e2 = max(abs(w - info.v ./ sqrt(diag(Qv))));
% 사전 상태 = LSQ 해, 사전 공분산 매우 큼 → 혁신 = 사후 잔차, S⁻¹ → W Q_v W
[vi, Hi, Ri] = fun(x);
wi = wtest(vi, Hi, Ri, 1e8 * eye(4), 'innov');
e3 = max(abs(wi - w));
fprintf('  항등식: |Σr − (m−n)| = %.1e,  |w − v̂/√Q_v,ii| = %.1e,  |w_innov(P⁻→∞) − w_post| = %.1e\n', e1, e2, e3);
check(e1 < 1e-9 && e2 < 1e-9 && e3 < 1e-4, 'Σr = m − n, w = v̂/√(Q_v)_ii (대각 W), 약한 사전정보의 혁신 w = 사후 w');

% ---- 3) 합성 몬테카를로
rng(3);
T = 4;                                      % epoch 마다 잡음 시행 수
fa_meas = 0; n_meas = 0; fa_ep = 0; fa_ep_th = 0; n_ep = 0;
det = []; idf = []; e_none = []; e_fde = []; e_ref = []; e_all = []; mdbs = [];
for j = 1:N
    g = G{j};
    m = numel(g.mi.idx);
    W = inv(g.R);
    Pt = inv(g.H' * W * g.H);
    [~, mdb, rr] = wtest(zeros(m, 1), g.H, g.R, Pt, 'post', lam0);
    cand = find(rr > 0.2);
    for t = 1:T
        noise = sqrt(diag(g.R)) .* randn(m, 1);
        % a) 편향 없음
        [x0, ~, i0] = solve_case(g, noise, [], 0, nav, sm, cfg, 'none', fo);
        w0 = wtest(i0.v, i0.H, diag(i0.sig.^2), i0.P, 'post');
        fa_meas = fa_meas + sum(abs(w0) > k); n_meas = n_meas + m;
        if m - 4 >= 2
            [~, ~, iw] = solve_case(g, noise, [], 0, nav, sm, cfg, 'wtest', fo);
            fa_ep = fa_ep + ~isempty(iw.excl); fa_ep_th = fa_ep_th + 1 - (1 - fo.alpha)^m; n_ep = n_ep + 1;
        end
        if isempty(cand) || m - 4 < 2, continue; end
        s = cand(randi(numel(cand)));
        % b) 편향 = MDB
        [~, ~, ib] = solve_case(g, noise, s, mdb(s), nav, sm, cfg, 'none', fo);
        wb = wtest(ib.v, ib.H, diag(ib.sig.^2), ib.P, 'post');
        det(end + 1) = abs(wb(s)) > k; %#ok<AGROW>
        mdbs(end + 1) = mdb(s); %#ok<AGROW>
        % c) 편향 = 3·MDB
        [xn, ~, ~] = solve_case(g, noise, s, 3 * mdb(s), nav, sm, cfg, 'none', fo);
        [xf, ~, ic] = solve_case(g, noise, s, 3 * mdb(s), nav, sm, cfg, 'wtest', fo);
        % 기준: 편향 위성을 처음부터 알고 뺀 해 (같은 잡음, 같은 기하 = 최선의 FDE 결과)
        [xo, ~, ~] = solve_case(g, noise, s, 0, nav, sm, cfg, 'none', fo, g.mi.sat(s));
        idf(end + 1) = ~isempty(ic.excl) && ic.excl(1) == g.mi.sat(s); %#ok<AGROW>
        e_none(end + 1) = norm(xn(1:3) - x_true(1:3)); %#ok<AGROW>
        e_fde(end + 1) = norm(xf(1:3) - x_true(1:3)); %#ok<AGROW>
        e_ref(end + 1) = norm(xo(1:3) - x_true(1:3)); %#ok<AGROW>
        e_all(end + 1) = norm(x0(1:3) - x_true(1:3)); %#ok<AGROW>
    end
end
pa = fa_meas / n_meas; pe = fa_ep / n_ep; pe_th = fa_ep_th / n_ep;
fprintf('  합성 %d epoch × %d 시행\n', N, T);
fprintf('  a) 편향 없음: 측정당 |w| > k 비율 %.4f (기대 α₀ = %.4f, 측정 %d개), epoch 오경보(제외 발생) %.4f (기대 %.4f, %d 시행)\n', ...
    pa, fo.alpha, n_meas, pe, pe_th, n_ep);
check(pa < 3 * fo.alpha && pe < 2.5 * pe_th + 0.005, '편향 없을 때 오경보율이 α₀ 수준');
pd = mean(det); sd = sqrt(0.8 * 0.2 / numel(det));
fprintf('  b) 편향 = MDB (중앙값 %.1f m, 범위 %.1f~%.1f m): |w_i| > k 비율 %.3f (기대 γ = 0.80 ± %.3f, %d 시행)\n', ...
    median(mdbs), min(mdbs), max(mdbs), pd, 3 * sd, numel(det));
check(abs(pd - 0.8) < 3 * sd, 'MDB 크기 편향의 검출률 ≈ 0.8 (MDB 정의 확인)');
fprintf('  c) 편향 = 3·MDB: 식별(첫 제외 = 편향 위성) %.3f\n', mean(idf));
fprintf('     3D 오차 RMS: FDE 없음 %.2f m → FDE %.2f m,  편향 위성을 알고 뺀 해 %.2f m (참고: 편향 없이 전체 위성 %.2f m)\n', ...
    rms(e_none), rms(e_fde), rms(e_ref), rms(e_all));
same = abs(e_fde - e_ref) < 1e-6;
fprintf('     FDE 해 = 알고 뺀 해 인 시행 %.3f, 다른 시행 %d개 (잘못 식별 %d, 맞게 뺀 뒤 오경보로 하나 더 제외 %d)\n', ...
    mean(same), sum(~same), sum(~idf), sum(~same & idf));
fprintf('     3D 오차 95%%: FDE %.2f m, 알고 뺀 해 %.2f m  (RMS 는 드문 실패 몇 개가 지배: 잘못 식별하면 3·MDB 편향이 남음)\n', ...
    pctl(e_fde, 95), pctl(e_ref, 95));
check(mean(idf) > 0.97 && mean(same) > 0.97 && pctl(e_fde, 95) < 1.1 * pctl(e_ref, 95), ...
    '큰 편향 위성을 식별해 빼고, 97%% 이상 시행에서 "편향 위성을 알고 뺀 해" 와 같음');

% ---- 4) 실데이터 SEJN→CNJU 상세
fprintf('\n  SEJN→CNJU (L1), 기준 = 이동국 NGII 성과\n');
base = load_config('config/sejn_cnju_dgnss_lsq.json', root); base.output.name = '';
ref = base.data.ref_xyz(:)';
cases = {'LSQ none', 'lsq', 'none', 'always'; 'LSQ wtest always', 'lsq', 'wtest', 'always'; ...
         'LSQ wtest global', 'lsq', 'wtest', 'global'; 'LSQ raim', 'lsq', 'raim', 'always'; ...
         'EKF none', 'ekf', 'none', 'always'; 'EKF wtest always', 'ekf', 'wtest', 'always'};
fprintf('  %-18s %5s %5s %6s %6s %5s %6s %5s  %s\n', '방식', '유효', '무효', 'H_RMS', 'U_RMS', '>5m', '|U|max', '제외', '많이 제외된 위성');
R4 = struct();
for c = 1:size(cases, 1)
    cc = base; cc.estimator = cases{c, 2}; cc.fde.method = cases{c, 3}; cc.fde.trigger = cases{c, 4};
    evalc('[s, rs] = run_positioning(cc);');
    R4(c).s = s; R4(c).rs = rs; R4(c).st = stats(s, ref);
    st = R4(c).st;
    fprintf('  %-18s %5d %5d %6.2f %6.2f %5d %6.2f %5d  %s\n', cases{c, 1}, st.nv, st.ni, st.h, st.u, st.n5, st.umax, st.nx, excl_text(s));
end
a = R4(1).st; b = R4(2).st;
check(b.ni < a.ni && b.ni <= 2 && b.u <= 1.02 * a.u, sprintf('LSQ w-검정: χ² 로 버리던 %d epoch 를 살림 (남은 무효 %d), U RMS %.2f → %.2f m', a.ni, b.ni, a.u, b.u));
a = R4(5).st; b = R4(6).st;
check(b.ni < a.ni && b.u <= 1.02 * a.u, sprintf('EKF w-검정: 무효 %d → %d epoch, U RMS %.2f → %.2f m', a.ni, b.ni, a.u, b.u));
rs = R4(2).rs; ex = rs.excluded;
fprintf('  제외 위성 고도각 중앙값 %.1f° (사용 위성 %.1f°), 제외 위성 최종 잔차 |v| 중앙값 %.1f m\n', ...
    median(rs.el(ex)) * 180 / pi, median(rs.el(~ex)) * 180 / pi, median(abs(rs.v(ex))));
check(median(rs.el(ex)) * 180 / pi < 25, '제외되는 위성은 주로 저고도 (다중경로)');
ww = rs.w(~ex & isfinite(rs.w));
fprintf('  사용 위성 w: 평균 %+.3f, 표준편차 %.3f (모델이 맞으면 1) → R 이 σ 기준 약 %.1f배 보수적, 실제 검출력은 이론보다 낮음\n', ...
    mean(ww), std(ww), 1 / std(ww));
% 남는 큰 오차 epoch: 검출 한계
s = R4(2).s;
eu = enu_errors(s, ref);
[umax, iw] = max(abs(eu(:, 3)));
r = rs.epoch == iw & ~rs.excluded;
[wm, jm] = max(abs(rs.w(r)));
sr = rs.sat(r); el = rs.el(r);
fprintf('  남는 최대 높이 오차 %.2f m epoch: 위성 %d (자유도 %d), 최대 |w| = %.2f (%s, 고도각 %.0f°) < k = %.2f → 검출 한계 (작은 리던던시에서 편향이 해로 흡수됨)\n', ...
    umax, s.ns(iw), s.dof(iw), wm, sat_str_one(sr(jm)), el(jm) * 180 / pi, k);

% ---- 5) 6개 기선 × L1, L1+L2 IF
pairs = {'sejn_cnju', 'suwn_ansg', 'chwn_pusn', 'sejn_ansg', 'sejn_suwn', 'sejn_chwn'};
fprintf('\n  기준국→이동국   신호    | 무효 none→wtest | H_RMS none→wtest | U_RMS none→wtest | >5m   | 제외 | 많이 제외된 위성\n');
ok_all = true;
for p = 1:numel(pairs)
    c0 = load_config(['config/' pairs{p} '_dgnss_lsq.json'], root); c0.output.name = '';
    ref = c0.data.ref_xyz(:)';
    for f = 1:2
        cf = c0;
        if f == 2, cf.freq_mode = 'dual'; cf.signals.G = {'C1C'; 'C2W'}; lab = 'L1+L2 IF'; else, lab = 'L1'; end
        cf.fde.method = 'none';
        evalc('s0 = run_positioning(cf);');
        cf.fde.method = 'wtest';
        evalc('s1 = run_positioning(cf);');
        a = stats(s0, ref); b = stats(s1, ref);
        if f == 1, nm = upper(strrep(pairs{p}, '_', '→')); else, nm = ''; end
        fprintf('  %-14s %-8s | %4d → %-4d     | %5.2f → %-5.2f    | %5.2f → %-5.2f    | %2d→%-2d | %4d | %s\n', ...
            nm, lab, a.ni, b.ni, a.h, b.h, a.u, b.u, a.n5, b.n5, b.nx, excl_text(s1));
        ok_all = ok_all && b.nv >= a.nv && b.u <= 1.03 * a.u && b.h <= 1.03 * a.h;
    end
end
check(ok_all, '6개 기선 × 2 신호: w-검정이 유효 epoch 를 줄이지 않고, H/U RMS 를 3%% 넘게 키우지 않음');
end

% ========================================================================
function [x, P, info] = solve_case(g, noise, s, bias, nav, sm, cfg, method, fo, excl)
% 합성 epoch 하나: 무잡음 의사거리 + 잡음 (+ 위성 s 에 편향) 로 LSQ(+FDE). excl: 미리 뺄 위성
if nargin < 10, excl = []; end
ep = g.ep;
ep.P(g.mi.idx) = ep.P(g.mi.idx) + noise;
if ~isempty(s), ep.P(g.mi.idx(s)) = ep.P(g.mi.idx(s)) + bias; end
sv = sat_posclk(ep.week, ep.tow, ep.sat, ep.P, nav);
fun = @(x) exclude_model(@(xx) meas_model_spp(xx, sm, ep, sv, nav, cfg), x, excl);
fo.method = method;
lo = cfg.lsq; lo.validate = false;
[x, P, info] = fde_lsq(fun, zeros(4, 1), lo, fo);
info.P = P;
end

function st = stats(s, ref)
e = enu_errors(s, ref);
h = hypot(e(:, 1), e(:, 2)); u = e(:, 3);
st.nv = sum(s.valid); st.ni = sum(~s.valid & ~cellfun(@isempty, s.stat));
st.h = sqrt(mean(h.^2, 'omitnan')); st.u = sqrt(mean(u.^2, 'omitnan'));
st.n5 = sum(abs(u) > 5); st.umax = max(abs(u));
st.nx = sum(s.n_excl);
end

function t = excl_text(s)
x = [s.excl{:}];
t = '';
if isempty(x), return; end
[u, ~, j] = unique(x);
c = accumarray(j(:), 1);
[c, o] = sort(c, 'descend'); u = u(o);
n = min(4, numel(u));
ss = sat_str(u(1:n));
parts = cell(1, n);
for q = 1:n, parts{q} = sprintf('%s %d', ss{q}, c(q)); end
t = strjoin(parts, ', ');
end

function s = sat_str_one(sat)
c = sat_str(sat);
s = c{1};
end

function v = rms(x)
v = sqrt(mean(x(:).^2));
end

function v = pctl(x, p)
x = sort(x(isfinite(x)));
v = x(max(1, ceil(p / 100 * numel(x))));
end
