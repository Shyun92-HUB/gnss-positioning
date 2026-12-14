function test_dgnss_dual()
% TEST_DGNSS_DUAL  이중 주파수(무전리층 IF 조합) DGNSS, 신호 선택·충분성 판단, RTKLIB 비교.
%
% 1) signal_plan: IF 계수 (Σcoef = 1, 전리층 1차 항 소거), 잡음 증폭, 단일 주파수 전리층 배율
% 2) 설정 오류: 잘못된 코드, dual 에 코드 1개·같은 대역, SPP 에 L1 이외 신호
% 3) 헤더 검사: 파일에 없는 신호 → 오류 (ANSG 는 L5 없음), RINEX 2 의 L2C 위상 대체 (C2X → L2W)
% 4) 영기선 (SEJN−SEJN, L1+L2W IF): 해 = 기준국 좌표
% 5) 충분성 판단과 해 없음 epoch: L1+L5 는 L5 위성이 적어 위성 < 4 epoch 가 생김 → 'lack' 로 해를 내지 않음,
%    signal_check.on_fail = 'error' 이면 측위 전에 멈춤
% 6) RTKLIB 2.4.3 DGPS (pos1-ionoopt = dual-freq, -GL1C -GL2W) 비교
%    RTKLIB 결과 만들기:
%      write_rtklib_conf('data/rtklib/<pair>_dgps_dual_rtklib.conf', cfg)   % cfg.freq_mode='dual', signals.G={'C1C','C2W'}
%      rnx2rtkp -k <conf> -o data/rtklib/<pair>_dgps_dual.pos <rover obs> <base obs> <BRDC nav>
%    RTKLIB DGPS 한 epoch 의 계산 (동역학 off, niter 1; rtkpos.c udpos, pntpos.c):
%      x⁻ = 이동국 SPP 해, P⁻ = 30² I  →  x⁺ = x⁻ + K (z − h(x⁻))   (이중차분 IF 코드, 분산 ×3)
%      주의: pntpos 는 측위 모드가 single 이 아니면 ionoopt 를 BRDC(Klobuchar), tropopt 를 SAAS 로 바꾼다.
%      → 이중 주파수 설정이어도 사전정보 SPP 는 L1 코드 + Klobuchar (IF SPP 가 아님).
%    이 절차를 내 측정 모델(meas_model_dgnss)로 재현해 RTKLIB 해와 비교한다 (내 L1 SPP = RTKLIB L1 SPP, 0.1 mm).
%    사전정보 대신 IF SPP 를 넣으면 중앙값 24 mm 차이가 남는다 (이중 주파수는 측정 분산이 커서 사전정보 영향이 큼).
%    위성 구성 차이: RTKLIB 은 P2(C2W) 가 없는 위성에서 C2(L2C) 를 대신 쓴다 (rinex.c decode_obsdata).
%      내 쪽은 주파수마다 코드 하나를 고정해 그 위성을 뺀다 → 위성 수가 다른 epoch 는 따로 집계.
% 7) 단일(L1) vs 이중(L1+L2W IF) 정확도 (기준 = 이동국 NGII 성과): IF 잡음 증폭 √Σcoef² = 2.98 확인

fprintf('test_dgnss_dual\n');
root = fileparts(fileparts(mfilename('fullpath')));
C = gnss_const();

% ---- 1) signal_plan
s12 = signal_plan(struct('signals', struct('G', {{'C1C'; 'C2W'}}), 'freq_mode', 'dual'));
s15 = signal_plan(struct('signals', struct('G', {{'C1C'; 'C5X'}}), 'freq_mode', 'dual'));
s5 = signal_plan(struct('signals', struct('G', 'C5X'), 'freq_mode', 'single'));
fprintf('  L1/L2 coef [%.4f %.4f] amp %.3f / L1/L5 coef [%.4f %.4f] amp %.3f / L5 단일 전리층 배율 %.4f\n', ...
    s12.coef, s12.amp, s15.coef, s15.amp, s5.iono_scale);
check(abs(sum(s12.coef) - 1) < 1e-12 && abs(sum(s12.coef ./ s12.freq.^2)) * C.f_L1^2 < 1e-12 && ...
    abs(s12.amp - 2.978) < 1e-3, 'L1/L2 IF: Σcoef = 1 (거리·시계 보존), Σcoef/f² = 0 (전리층 소거), 증폭 2.978');
check(abs(sum(s15.coef) - 1) < 1e-12 && abs(s15.amp - 2.588) < 1e-3, 'L1/L5 IF: Σcoef = 1, 증폭 2.588');
check(abs(s5.iono_scale - (C.f_L1 / C.f_L5)^2) < 1e-12 && s5.nf == 1 && strcmp(s5.phase{1}, 'L5X'), ...
    'L5 단일: 전리층 배율 (f_L1/f_L5)² = 1.793, 위상 코드 L5X');

% ---- 2) 설정 오류
bad = {struct('signals', struct('G', 'C3X'), 'freq_mode', 'single'), ...
       struct('signals', struct('G', 'C1C'), 'freq_mode', 'dual'), ...
       struct('signals', struct('G', {{'C1C'; 'C1W'}}), 'freq_mode', 'dual')};
nerr = 0;
for k = 1:numel(bad)
    try, signal_plan(bad{k}); catch, nerr = nerr + 1; end
end
check(nerr == 3, '잘못된 코드 C3X, dual 에 코드 1개, dual 에 같은 대역(C1C, C1W) → 모두 오류');
f = fullfile(tempdir, 'test_dgnss_dual_spp.json');
fid = fopen(f, 'w'); fprintf(fid, '{"mode":"spp","signals":{"G":["C1C","C2W"]},"freq_mode":"dual"}'); fclose(fid);
try, load_config(f, root); ok = false; catch, ok = true; end
delete(f);
check(ok, 'SPP 에 이중 주파수 → 설정 오류 (SPP 는 L1 단일만 지원)');

if ~isfile(fullfile(root, 'data', 'raw', 'daily', 'CNJU3350.26o'))
    fprintf('  [skip] 관측 데이터 없음\n'); return;
end
warning('off', 'run_positioning:signal');
cw = onCleanup(@() warning('on', 'run_positioning:signal'));

% ---- 3) 헤더 검사
c = load_config('config/sejn_ansg_dgnss_lsq.json', root);
c.freq_mode = 'dual'; c.signals.G = {'C1C'; 'C5X'}; c.output.name = '';
try
    evalc('run_positioning(c);'); msg = '';
catch e
    msg = e.message;
end
fprintf('  ANSG L1+L5 요청 → %s\n', strrep(msg, newline, ' / '));
check(contains(msg, 'C5X'), 'ANSG(L5 없음)에 C5X 요청 → 측위 전에 오류, 파일에 있는 코드 목록 표시');
o = read_rinex_obs(fullfile(root, 'data', 'raw', 'daily', 'CNJU3350.26o'), struct('systems', 'G', 'codes', {{'C1C'}}));
sx = signal_plan(struct('signals', struct('G', {{'C1C'; 'C2X'}}), 'freq_mode', 'dual'));
ph = check_signal_header(o.header, sx, true, 'CNJU');
check(isequal(ph, {'L1C', 'L2W'}), 'RINEX 2.11 의 L2C(C2X): 위상 L2X 가 없어 같은 대역 L2W 로 대체 (위상은 관측 유무 판단용)');

% ---- 4) 영기선
c = load_config('config/sejn_cnju_dgnss_lsq.json', root);
c.data.obs = c.data.base_obs; c.data.ref_xyz = c.data.base_xyz;
c.freq_mode = 'dual'; c.signals.G = {'C1C'; 'C2W'}; c.output.name = '';
evalc('sol = run_positioning(c);');
e0 = sqrt(sum((sol.x(sol.valid, :) - c.data.base_xyz(:)').^2, 2));
fprintf('  영기선 SEJN−SEJN (L1+L2W IF): 유효 %d / %d, 위치 오차 최대 %.2e m\n', sum(sol.valid), numel(sol.valid), max(e0));
check(mean(sol.valid) > 0.99 && max(e0) < 1e-6, '영기선: 해 = 기준국 좌표 (1 µm 이내)');

% ---- 5) 충분성 판단과 해 없음 epoch
c = load_config('config/sejn_cnju_dgnss_lsq.json', root);
c.freq_mode = 'dual'; c.signals.G = {'C1C'; 'C5X'}; c.output.name = '';
c.signal_check.min_frac = 0.95;      % 기본 90% 에서는 L1+L5 (≥4개 93.6%) 가 "충분" → 판정 경로 확인용으로 높임
evalc('[sol, ~, aux] = run_positioning(c);');
fprintf('  %s\n', aux.avail.lines{:});
[ninv, cnt, txt] = invalid_summary(sol);
nlack = 0; if isfield(cnt, 'lack'), nlack = cnt.lack; end
fprintf('  SEJN→CNJU L1+L5: 해 없음 %d epoch%s, 사전 판단 위성<4 epoch %d\n', ninv, txt, sum(aux.avail.n_used < 4));
check(~aux.avail.ok && aux.avail.frac_ge4 < c.signal_check.min_frac, ...
    'L1+L5: 위성 ≥4 epoch %.1f%% < 기준 %.0f%% → "부족" 판정', 100 * aux.avail.frac_ge4, 100 * c.signal_check.min_frac);
check(nlack > 0 && all(~sol.valid(strcmp(sol.stat, 'lack'))) && abs(nlack - sum(aux.avail.n_used < 4)) <= 0.5 * sum(aux.avail.n_used < 4), ...
    '위성 부족 epoch 는 해를 내지 않음 (lack %d, 사전 판단 %d 와 같은 규모)', nlack, sum(aux.avail.n_used < 4));
c.estimator = 'ekf'; c.ekf.dynamics = 'pv'; c.ekf.clock_model = 'white';
evalc('sol = run_positioning(c);');
[ninv, ~, txt] = invalid_summary(sol);
fprintf('  같은 설정 EKF: 해 없음 %d epoch%s\n', ninv, txt);
check(sum(strcmp(sol.stat, 'lack')) > 0 && ~any(sol.valid(strcmp(sol.stat, 'lack'))), ...
    'EKF 도 위성 < 4 (ekf.min_sats) 이면 예측만 하고 해를 내지 않음');
c.estimator = 'lsq'; c.signal_check.on_fail = 'error';
try, evalc('run_positioning(c);'); ok = false; catch e, ok = strcmp(e.identifier, 'run_positioning:signal'); end
check(ok, 'signal_check.on_fail = "error" → 측위 전에 멈춤');

% ---- 6) RTKLIB 비교, 7) 단일 vs 이중
pairs = {'sejn_cnju', 'suwn_ansg', 'chwn_pusn', 'sejn_ansg', 'sejn_suwn', 'sejn_chwn'};
has_rtk = all(cellfun(@(p) isfile(fullfile(root, 'data', 'rtklib', [p '_dgps_dual.pos'])), pairs));
if ~has_rtk, fprintf('  [skip] RTKLIB 이중 주파수 결과 없음 → RTKLIB 비교 생략\n'); end
fprintf('\n  기준국→이동국  기선   | RTKLIB 재현 비교 (같은 위성 수 epoch): n    50%%    95%%   최대 [mm] | 위성 수 다름 | U평균 내/RTKLIB [m]\n');
T = struct();
for k = 1:numel(pairs)
    p = pairs{k};
    cs1 = load_config(['config/' p '_dgnss_lsq.json'], root); cs1.output.name = '';
    cd2 = cs1; cd2.freq_mode = 'dual'; cd2.signals.G = {'C1C'; 'C2W'};
    ref = cs1.data.ref_xyz(:)';
    evalc('s1 = run_positioning(cs1);'); evalc('[s2, ~, a2] = run_positioning(cd2);');
    T(k).name = upper(strrep(p, '_', '→')); T(k).bl = norm(ref - cs1.data.base_xyz(:)') / 1e3;
    T(k).e1 = enu_errors(s1, ref); T(k).e2 = enu_errors(s2, ref);
    T(k).v1 = s1.valid; T(k).v2 = s2.valid;
    T(k).q1 = sum(s1.ssr(s1.valid)) / sum(s1.dof(s1.valid)); T(k).q2 = sum(s2.ssr(s2.valid)) / sum(s2.dof(s2.valid));
    T(k).av = a2.avail;
    if ~has_rtk, continue; end
    rt = read_rtklib_pos(fullfile(root, 'data', 'rtklib', [p '_dgps_dual.pos']));
    cv = cd2; cv.lsq.validate = false;                       % RTKLIB 은 DGPS 해에 χ² 검사를 하지 않음
    cv.fde.method = 'none';                                  % RTKLIB DGPS 에는 위성 단위 제외가 없음
    evalc('sv = run_positioning(cv);');
    cp = load_config('config/sejn_spp_lsq.json', root); cp.data.obs = cs1.data.obs; cp.output.name = '';
    cp.fde.method = 'none';
    evalc('spp = run_positioning(cp);');                      % 사전정보 = L1 + Klobuchar SPP
    [d, same] = rtklib_dgps_replay(cv, spp, rt, sv);
    eu = enu_errors(rt, ref);
    T(k).d = d(same); T(k).ndiff = sum(~same & isfinite(d));
    T(k).umean = [mean(T(k).e2(s2.valid, 3)), mean(eu(rt.valid, 3))];
    fprintf('  %-12s %5.1f km |                              %5d %6.2f %6.2f %6.2f     | %5d        | %+.3f / %+.3f\n', ...
        T(k).name, T(k).bl, numel(T(k).d), 1e3 * pctl(T(k).d, 50), 1e3 * pctl(T(k).d, 95), 1e3 * max(T(k).d), ...
        T(k).ndiff, T(k).umean);
end

fprintf('\n  단일(C1C) vs 이중(C1C+C2W IF), χ² 검사 on, 기준 = 이동국 NGII 성과 [m]\n');
fprintf('  기준국→이동국  기선   방식    유효   H_RMS  U_RMS  U평균 | vᵀWv/(m−4)\n');
[~, o] = sort([T.bl]);
for k = o
    for j = 1:2
        e = T(k).(sprintf('e%d', j)); v = T(k).(sprintf('v%d', j)); S = error_stats(e(v, :));
        if j == 1, h = sprintf('%-12s %5.1f km', T(k).name, T(k).bl); lab = 'L1'; else, h = blanks(21); lab = 'L1+L2 IF'; end
        fprintf('  %s  %-8s %5d  %5.2f  %5.2f  %+5.2f |   %.3f\n', h, lab, sum(v), S.H.rms, S.U.rms, S.U.mean, T(k).(sprintf('q%d', j)));
    end
end

for k = 1:numel(T)
    S1 = error_stats(T(k).e1(T(k).v1, :)); S2 = error_stats(T(k).e2(T(k).v2, :));
    r = S2.U.rms / S1.U.rms;
    check(T(k).av.ok && mean(T(k).v2) > 0.99 && r > 2 && r < 4.5, ...
        '%s: L1+L2W 충분 판정, 가용 %.1f%%, U RMS 비 이중/단일 %.2f (IF 증폭 2.98 근처)', T(k).name, 100 * mean(T(k).v2), r);
    if has_rtk
        check(numel(T(k).d) > 0.9 * 2858 && pctl(T(k).d, 50) < 2e-4 && max(T(k).d) < 2e-3, ...
            '%s: RTKLIB DGPS 갱신 재현 차이 중앙값 %.2f mm (< 0.2 mm), 최대 %.2f mm (< 2 mm)', ...
            T(k).name, 1e3 * pctl(T(k).d, 50), 1e3 * max(T(k).d));
    end
end
end

% ------------------------------------------------------------------------
function [d, same] = rtklib_dgps_replay(cfg, spp, rt, sol)
% RTKLIB DGPS 한 epoch 를 내 측정 모델로 재현: x⁻ = SPP, P⁻ = diag(30²,30²,30², 1e12), 1회 갱신
%   d(j) = |x⁺ − x_RTKLIB| (RTKLIB 해 j 번째), same(j) = 내 DGNSS 해와 RTKLIB 의 위성 수가 같음
root = cfg.root;
sp = signal_plan(cfg);
codes = reshape([sp.codes; sp.snr; sp.phase], 1, []);
nav = read_rinex_nav(fullfile(root, cfg.data.nav));
obs = read_rinex_obs(fullfile(root, cfg.data.obs), struct('systems', 'G', 'codes', {codes}));
bo = read_rinex_obs(fullfile(root, cfg.data.base_obs), struct('systems', 'G', 'codes', {codes}));
sm = state_map('lsq');
key = @(w, t) round((w * 604800 + t) * 1000);
ko = key(obs.ep_week, obs.ep_tow); kb = key(bo.week, bo.tow); ks = key(spp.week, spp.tow); km = key(sol.week, sol.tow);
n = numel(rt.tow);
d = nan(n, 1); same = false(n, 1);
for j = 1:n
    kr = key(rt.week(j), rt.tow(j));
    i = find(ko == kr, 1); js = find(ks == kr, 1); jm = find(km == kr, 1);
    rb = find(kb == kr);
    if isempty(i) || isempty(js) || ~spp.valid(js) || isempty(rb), continue; end
    r = find(obs.epoch_idx == i);
    ep = struct('week', obs.ep_week(i), 'tow', obs.ep_tow(i), 'sat', obs.sat(r), 'P', obs.val(r, 1), ...
        'L', obs.val(r, 3), 'Pf', obs.val(r, 1:3:end), 'Lf', obs.val(r, 3:3:end), 'sp', sp);
    sv = sat_posclk(ep.week, ep.tow, ep.sat, ep.P, nav);
    ep.base = struct('sat', bo.sat(rb), 'P', bo.val(rb, 1), 'L', bo.val(rb, 3), 'xyz', cfg.data.base_xyz(:)', ...
        'Pf', bo.val(rb, 1:3:end), 'Lf', bo.val(rb, 3:3:end));
    ep.base.sv = sat_posclk(bo.week(rb(1)), bo.tow(rb(1)), ep.base.sat, ep.base.P, nav);
    x0 = [spp.x(js, :)'; 0];
    [v, H, R] = meas_model_dgnss(x0, sm, ep, sv, nav, cfg);
    if numel(v) < 4, continue; end
    P0 = diag([900 900 900 1e12]);
    x1 = x0 + P0 * H' / (H * P0 * H' + R) * v;
    d(j) = norm(x1(1:3)' - rt.x(j, :));
    same(j) = ~isempty(jm) && sol.ns(jm) == rt.ns(j);
end
same = same & isfinite(d);
end

function v = pctl(x, p)
x = sort(x(isfinite(x)));
if isempty(x), v = NaN; return; end
v = x(max(1, min(numel(x), round(p / 100 * numel(x)))));
end
