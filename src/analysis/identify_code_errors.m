function E = identify_code_errors(cfg, ref, opts)
% IDENTIFY_CODE_ERRORS  기준국 데이터로 의사거리 오차를 "백색잡음" 과 "천천히 변하는 위성별 편향" 으로 나눠 잰다.
%
%   E = identify_code_errors(cfg, ref)
%   E = identify_code_errors(cfg, ref, opts)   % opts.el_edges [deg], opts.max_lag_s
%   입력: cfg - 설정 (obs/nav/모델),  ref - 관측소 기준 ECEF (1×3)
%
% (1) 백색잡음: 코드-반송파 차(CMC)의 epoch 간 차분
%       CMC = P - λL = 2I + M_P + ε_P - λN (상수)            (반송파 잡음·다중경로는 mm 수준이라 무시)
%       ΔCMC(30 s) = 2ΔI + ΔM_P + (ε_k - ε_{k-1})
%     전리층 변화 2ΔI 는 30 s 에 cm 이하, 다중경로는 정지국에서 수 분 주기라 일부만 들어온다.
%     → σ_w ≈ σ(ΔCMC)/√2. 사이클 슬립(|Δ| > 5 m)은 제외, 이상치에 강한 σ = 1.4826·MAD 사용.
%     고도각 구간별로 구해 σ_w² = a_w² + b_w²/sin²el 을 최소제곱으로 맞춘다.
%
% (2) 편향: 이동국 기준 좌표에서의 사전잔차  r_s(t) = P - h(x_ref, c·dtr=0)
%     epoch 마다 위성 공통 성분(중앙값)을 수신기 시계로 보고 빼면 위성별 편향 + 잡음이 남는다:
%       b_s(t) ≈ r_s(t) - median_s r_s(t)
%     (공통 편향은 시계와 구분할 수 없으므로 어차피 시계 상태가 흡수한다)
%     - σ_b: 고도각 구간별 RMS → 측정 모델의 편향 분산(URA²+σ²_ion+σ²_trop+cbias²)과 비교
%     - τ:   위성 호(arc)별 자기상관이 1/e 로 떨어지는 지연 → 1차 Gauss–Markov 시정수
%
% 주의: 이동국 기준 좌표의 오차(성과 좌표 시점 차이 수십 cm)는 시선벡터에 투영되어 편향에 조금 섞인다.

if nargin < 3, opts = struct(); end
el_edges = getf(opts, 'el_edges', [15 20 25 30 40 50 60 75 90]);
max_lag = getf(opts, 'max_lag_s', 4 * 3600);
C = gnss_const();
lam = C.c / C.f_L1;

nav = read_rinex_nav(abs_path(cfg.root, cfg.data.nav));
obs = read_rinex_obs(abs_path(cfg.root, cfg.data.obs), struct('systems', 'G', 'codes', {{'C1C', 'L1C'}}));
sm = state_map('lsq');
x = [ref(:); 0];

first = find([true; diff(obs.epoch_idx) ~= 0]);
last = [first(2:end) - 1; numel(obs.epoch_idx)];
ne = numel(obs.ep_tow);
B = nan(ne, 32); EL = nan(ne, 32); CMC = nan(ne, 32); VB = nan(ne, 32); VN = nan(ne, 32);
T = (obs.ep_week - obs.ep_week(1)) * 604800 + obs.ep_tow;
for j = 1:numel(first)
    i = obs.epoch_idx(first(j));
    r = first(j):last(j);
    ep.week = obs.ep_week(i); ep.tow = obs.ep_tow(i); ep.sat = obs.sat(r); ep.P = obs.val(r, 1);
    sv = sat_posclk(ep.week, ep.tow, ep.sat, ep.P, nav);
    [v, ~, ~, mi] = meas_model_spp(x, sm, ep, sv, nav, cfg);
    if numel(v) < 4, continue; end
    s = mi.sat;
    B(i, s) = v - median(v);
    EL(i, s) = mi.el * 180 / pi;
    VB(i, s) = mi.var_bias; VN(i, s) = mi.var_noise;
    L = obs.val(r(mi.idx), 2);
    CMC(i, s) = ep.P(mi.idx) - lam * L;
end

% ---- (1) 백색잡음
dC = diff(CMC); dT = diff(T);
elm = (EL(1:end-1, :) + EL(2:end, :)) / 2;
ok = isfinite(dC) & abs(dC) < 5 & abs(dT - 30) < 1;
dC = dC - median(dC(ok));
nb = numel(el_edges) - 1;
E.el_mid = (el_edges(1:end-1) + el_edges(2:end))' / 2;
E.sig_w = nan(nb, 1); E.n_w = zeros(nb, 1);
for b = 1:nb
    m = ok & elm >= el_edges(b) & elm < el_edges(b + 1);
    d = dC(m);
    E.n_w(b) = numel(d);
    if numel(d) > 50
        E.sig_w(b) = 1.4826 * median(abs(d - median(d))) / sqrt(2);
    end
end
g = isfinite(E.sig_w);
A = [ones(sum(g), 1), 1 ./ sind(E.el_mid(g)).^2];
c = max(A \ E.sig_w(g).^2, 0);
E.white_a = sqrt(c(1)); E.white_b = sqrt(c(2));
E.n_slip = sum(isfinite(dC(:)) & abs(dC(:)) >= 5);

% ---- (2) 편향: 크기
E.sig_b = nan(nb, 1); E.sig_b_model = nan(nb, 1); E.sig_n_model = nan(nb, 1);
for b = 1:nb
    m = EL >= el_edges(b) & EL < el_edges(b + 1) & isfinite(B);
    E.sig_b(b) = sqrt(mean(B(m).^2));
    E.sig_b_model(b) = sqrt(mean(VB(m)));
    E.sig_n_model(b) = sqrt(mean(VN(m)));
end

% ---- (2) 편향: 시정수 (위성 호별 자기상관)
lags = (0:30:max_lag)';
K = numel(lags);
acc = zeros(K, 1); cnt = zeros(K, 1);
arcs = 0;
for s = 1:32
    y = B(:, s);
    seg = find_arcs(isfinite(y));
    for a = 1:size(seg, 1)
        idx = seg(a, 1):seg(a, 2);
        if numel(idx) < 240, continue; end          % 2시간 이상 호만
        z = y(idx) - mean(y(idx));
        arcs = arcs + 1;
        n = numel(z);
        for k = 1:min(K, n - 1)
            acc(k) = acc(k) + sum(z(1:n - k + 1) .* z(k:n)) / sum(z.^2);
            cnt(k) = cnt(k) + 1;
        end
    end
end
E.acf_lag_s = lags; E.acf = acc ./ max(cnt, 1); E.acf(cnt == 0) = NaN;
k = find(E.acf < exp(-1), 1);
E.tau_s = NaN;
if ~isempty(k), E.tau_s = lags(k); end
E.n_arcs = arcs;
E.B = B; E.EL = EL; E.T = T;
end

function seg = find_arcs(m)
d = diff([false; m(:); false]);
seg = [find(d == 1), find(d == -1) - 1];
end

function v = getf(s, f, d)
if isfield(s, f), v = s.(f); else, v = d; end
end

function p = abs_path(root, p)
if isempty(regexp(p, '^([A-Za-z]:[\\/]|[\\/])', 'once')), p = fullfile(root, p); end
end
