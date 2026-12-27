function test_gui_rtk()
% TEST_GUI_RTK  GUI 의 RTK·PPP: 설정 화면(탭, 잠금, 기본값으로), 중지, 고정해·실수해를 나눈 결과 화면
% 측위에 시간이 걸려 test_gui (SPP, DGNSS, 공통 기능)와 나눠 둔다. 결과 파일 이름이 달라 둘을 동시에 돌릴 수 있다.

fprintf('test_gui_rtk\n');
root = fileparts(fileparts(mfilename('fullpath')));
tmp = [tempname '.json'];
api = gnss_gui('config/sejn_spp_lsq.json', 'off');
done = onCleanup(@() cleanup(api, tmp));
F = gui_fields();
val = @(q) subsref(api.read(), substruct('.', 'val', '{}', {find(strcmp({F.key}, q))}));
vis = @(t) any(arrayfun(@(q) strcmp(q.Text, t) && logical(q.Visible), findall([api.fig api.dlg], 'Type', 'uilabel')));
en = @(q) api.enabled(q);

% RTK 설정: 탭, 잠금, 정지·이동 모델, 기본값으로, 저장 값의 형식
api.open('config/sejn_spp_lsq.json'); a = api.tabs(); api.set('mode', 'rtk'); b = api.tabs(); v1 = val('rtk.dynamics'); api.set('mode', 'dgnss'); z = api.tabs();
check(isequal(a, {'측위 방식', '위성과 신호', '보정과 검사'}) && isequal(b, [a, {'미지정수', '사이클 슬립', '필터'}]) && isequal(z, a) && strcmp(v1, 'static'), 'RTK 탭은 RTK 에서만 보이고, 정지 측위로 RTK 를 고르면 정지 모델');
api.open('config/sejn_cnju_rtk.json'); v1 = val('rtk.dynamics'); a = [en('rtk.q_pos_static') en('ekf.q_acc_h')]; api.set('motion', 'kinematic'); v2 = val('rtk.dynamics'); b = en('rtk.dynamics'); api.set('motion', 'static');
check(strcmp(v1, 'kinematic') && isequal(a, [false true]) && strcmp(v2, 'kinematic') && ~b && strcmp(val('rtk.dynamics'), 'static') && isequal([en('rtk.q_pos_static') en('ekf.q_acc_h') en('rtk.dynamics')], [true false true]), ...
    '설정 파일의 이동 모델은 그대로 열리고, 이동 측위면 이동으로 잠기며, 정지 측위를 고르면 정지로 바뀜');
api.open('config/sejn_cnju_rtk.json'); L = @(k) cellfun(en, k); k1 = {'rtk.ar_subset_p0', 'rtk.hold_var', 'rtk.bds_geo_igso_ar', 'rtk.trop_auto_km', 'rtk.std_trop', 'rtk.slip_mw_k', 'rtk.slip_gf_m', 'rtk.std_iono'};
a = L(k1); api.set('rtk.ar_subset', 'success_rate'); api.set('rtk.ar_mode', 'fix_and_hold'); api.set('systems', 'GC'); api.set('rtk.trop_est', 'auto'); b = L(k1);
api.set('rtk.slip_method', 'gf'); z = L(k1); api.set('freq_mode', 'single'); y = L(k1); api.set('rtk.ar_enable', 'off'); x = L({'rtk.ar_ratio', 'rtk.ar_subset_p0', 'rtk.hold_var', 'rtk.ar_mode'});
api.set('freq_mode', 'dual'); k2 = {'rtk.slip_gf_m', 'rtk.slip_mw_k', 'rtk.slip_lli'}; api.set('rtk.slip_method', 'lli'); s1 = L(k2); api.set('rtk.slip_method', 'gf_mw'); s2 = L(k2);
check(~any(s1) && isequal(s2, [true true false]), '슬립 검출: LLI 만이면 GF·MW·LLI 확인이, LLI 를 쓰지 않으면 LLI 처리가 잠김');
check(isequal(a, logical([0 0 0 0 0 1 1 1])) && all(b) && isequal(z, logical([1 1 1 1 1 0 1 1])) && isequal(y, logical([1 1 0 1 1 0 0 0])) && ~any(x), '결과에 영향이 없는 RTK 옵션은 잠김 (고정 범위, Hold, BeiDou, 습윤 지연, MW, 단일 주파수, 고정 끔)');
api.open('config/sejn_cnju_rtk.json'); t = findall(api.fig, 'Type', 'uihtml'); n0 = count(t.HTMLSource, '>변경<'); a = vis('안테나 모델');
api.set('rtk.ant_corr', 'pco_pcv'); api.set('rtk.ar_ratio', 2.5); api.set('rtk.reset_on_reject', 'off'); api.set('rtk.err_corr_s', '15'); api.set('rtk.slip_method', 'gf'); n1 = count(t.HTMLSource, '>변경<'); b = vis('안테나 모델');
api.save(tmp); u = load_config(tmp, root); s = api.state();
check(isempty(s.err) && n0 == 0 && n1 == 5 && ~a && b && u.rtk.ar_ratio == 2.5 && isequal(u.rtk.reset_on_reject, false) && isequal(u.rtk.err_corr_s, 15) && strcmp(u.rtk.slip_method, 'gf') && strcmp(u.rtk.ant_corr, 'pco_pcv'), ...
    '바꾼 RTK 옵션이 요약에 표시되고 그대로 저장됨, 안테나 모델 칸은 안테나 보정을 켤 때만 보임 %s', s.err);
api.set('rtk.err_corr_s', 'abc'); api.save(tmp); s = api.state(); e1 = s.err; api.defaults(); n1 = count(t.HTMLSource, '>변경<'); api.save(tmp); u = load_config(tmp, root); s = api.state(); u0 = load_config('config/sejn_cnju_rtk.json', root);
check(contains(e1, '오차 상관 시간') && isempty(s.err) && n1 == 0 && isequaln(u, u0), '숫자가 아닌 상관 시간은 오류, 기본값으로: 옵션만 되돌리고 파일·좌표·신호는 그대로 %s', s.err);
q = load_config('config/sejn_cnju_rtk.json', root); q.data.antex = 'no_such.atx'; ok = ~fails(@() check_inputs(q)); q.rtk.ant_corr = 'pco'; check(ok && fails(@() check_inputs(q)), '안테나 모델 파일은 안테나 보정을 켤 때만 확인');

% RTK, PPP: 결과 저장과 그래프까지 (해의 정확도는 test_rtk_*, test_ppp 에서 본다)
f = {'config/sejn_cnju_rtk.json', 'config/suwn_ppp_static.json'};
for k = 1:2
    c = load_config(f{k}, root);
    need = {};
    for q = {'obs', 'nav', 'base_obs', 'sp3', 'clk', 'antex'}
        v = c.data.(q{1});
        if ~isempty(v), need = [need; reshape(cellstr(v), [], 1)]; end %#ok<AGROW>
    end
    if ~all(cellfun(@(q) isfile(fullfile(root, q)), need)), fprintf('  [skip] %s 입력 파일 없음\n', f{k}); continue; end
    api.open(f{k}); api.set('output.name', 'gui_rtk');
    if k == 1                                          % RTK 측위 중지: 결과 파일이 생기지 않고 보던 결과가 남는다
        s = api.state(); s0 = s.result; at = press_at(api, '측위', @() api.press()); api.run(); a = at(); s = api.state(); j = api.job();
        check(isempty(s.err) && ~isempty(a) && a.dt < 2 && a.n > 0 && contains(a.text, 'epoch') && ~j.on && isequaln(s.result, s0) && isempty(dir(fullfile(root, 'results', 'gui_rtk*'))), ...
            'RTK 중지 (%s): 누른 뒤 %.1f초 안에 멈춤, 결과 파일 없음 %s', a.text, a.dt, s.err);
    end
    api.run(); api.tab(3); s = api.state();
    ax = findall(api.fig, 'Type', 'axes'); yl = arrayfun(@(q) q.YLabel.String, ax, 'UniformOutput', false);
    n = numel(dir(fullfile(root, 'results', 'gui_rtk*')));
    check(isempty(s.err) && n >= 3 && all(ismember({'코드 잔차 [m]', '위상 잔차 [mm]'}, yl)), ...
        '%s: 실행, 파일 %d개 저장, 그래프 (코드·위상 잔차 따로) %s', upper(c.mode), n, s.err);
    tb = findall(api.fig, 'Type', 'uitabgroup'); tb = tb(arrayfun(@(q) strcmp(q.Children(1).Title, '시계열'), tb)); tt = {tb.Children.Title}; q = api.cmp();
    if k == 1                                          % 고정해·실수해의 구분: 요약, 미지정수 탭, 시계열과 산점도
        r = s.result; fx = r.sol.q == 1; a = r.meta.summary.ar; e = error_stats(enu_errors(r.sol, r.meta.reference.xyz_m)); ef = enu_errors(r.sol, r.meta.reference.xyz_m); ef = error_stats(ef(fx, :));

        check(a.n_fix == sum(fx) && a.n_fix + a.n_float == sum(r.sol.valid) && abs(a.fix_pct - 100 * mean(fx)) < 1e-9 && any(contains(q.lines{1}, sprintf('고정해 %d epoch', sum(fx)))) && contains(q.names{1}, sprintf('고정해 %.1f%%', a.fix_pct)) ...
            && size(q.part{1}, 1) == 10 && strcmp(q.part{1}{5, 4}, sprintf('%.4f', e.D3.rms)) && strcmp(q.part{1}{10, 4}, sprintf('%.4f', ef.D3.rms)) && ef.D3.rms < e.D3.rms, 'RTK 요약: 고정해 %.1f%%, 3D RMS 전체 %.3f m, 고정해만 %.3f m', a.fix_pct, e.D3.rms, ef.D3.rms);
        check(isequal(tt(6:8), {'미지정수', '사이클 슬립', '요약'}) && q.drawn(7) && q.drawn(6) && isfield(r.meta, 'base') && ~contains(r.meta.summary.signal.label, 'IF'), 'RTK 결과면 미지정수 탭과 사이클 슬립 탭이 요약 앞에 나옴');
        api.range('02:00:00', '05:59:30'); s = api.state(); z = api.cmp(); u = day_seconds(r.sol); u = u >= 7200 & u <= 21570; api.range_all(); q1 = api.cmp();
        check(isempty(s.err) && any(contains(z.lines{1}, sprintf('고정해 %d epoch (%.1f%%)', sum(fx & u), 100 * mean(fx(u))))) && strcmp(z.data{1, end}, sprintf('%.1f', 100 * mean(fx(u)))) && isequal(q1.data, q.data) && isequal(q1.lines, q.lines), 'RTK 분석 구간: 고정률도 그 구간의 값 (전체 %.1f → %.1f %%) %s', 100 * mean(fx), 100 * mean(fx(u)), s.err);
        for m = [6 7 8 1 2], api.tab(m); s = api.state(); e1 = [s.err '']; if ~isempty(e1), break; end, end
        f2 = figure('Visible', 'off'); o = plot_opts(); in = struct('w0', r.sol.week(1), 'tow0', floor(r.sol.tow(1) / 86400) * 86400, 'xlabel', 't'); b = r.sol; b.q(b.q == 1 & mod((1:numel(b.q))', 2) == 0) = 2;
        w = struct('name', {'A', 'B'}, 'sol', {r.sol, b}, 'color', {[0 0 1], [1 0 0]}, 'info', in, 'thres', {3, 2.5}); draw_ambiguity(f2, w, o); ax = findobj(f2, 'Type', 'axes', '-function', @(q) strcmp(q.YLabel.String, 'ratio'));
        n1 = numel(findobj(ax, 'Type', 'constantline')); clf(f2);
        z = struct('name', {'A', 'B'}, 'sol', {r.sol, b}, 'ref', r.meta.reference.xyz_m, 'ref_source', 'input'); z = compare_results(z(1), z(2)); for m = {'time', 'overlay', 'side', 'diff'}, clf(f2); draw_compare(f2, z, m{1}, o); end, clf(f2); draw_track(f2, z, [0 0 1; 1 0 0], o); close(f2);
        check(isempty(e1) && n1 == 2 && abs(z.R(1).fix_pct - a.fix_pct) < 1e-9 && z.R(2).fix_pct < 0.6 * a.fix_pct && isequal(z.R(1).stat.D3, z.R(2).stat.D3) && z.R(2).stat_fix.n == sum(b.q == 1), 'RTK 두 결과 비교: 고정률과 고정해만의 통계를 따로 계산하고 모든 그림이 그려짐 %s', e1);
    else
        check(isequal(tt(6:8), {'PPP 추정값', '사이클 슬립', '요약'}) && q.drawn(7) && q.drawn(8) && ~any(strcmp(tt, '미지정수')) && ~any(contains(q.part{1}(:, 1), '고정')), 'RTK 가 아닌 결과면 미지정수 탭과 고정해 통계가 없음');
    end
    % 저장한 결과 불러오기 = 방금 측위한 결과 (CSV 자릿수 안에서), 자기 자신과 비교하면 설정 차이 없음
    s = api.state(); r = s.result; q0 = api.cmp(); api.load('results/gui_rtk_sol.csv'); s = api.state(); e1 = s.err; z = s.result; q = api.cmp(); d = @(a, b) max(abs(double(a(:)) - double(b(:))), [], 'omitnan');
    ok = isempty(e1) && d(z.sol.x, r.sol.x) < 1e-4 && isequal(z.sol.q, r.sol.q) && isequal(z.res.type(:), r.res.type(:)) && isequal(z.res.freq(:), r.res.freq(:)) && isequal(z.res.sat(:), r.res.sat(:)) && d(z.res.v, r.res.v) < 1e-5 ...
        && max(abs(str2double(q.part{1}(:, 2:6)) - str2double(q0.part{1}(:, 2:6))), [], 'all') < 2.01e-4;
    ok = ok && size(q0.data, 1) == 1 && size(q0.data, 2) == 10 + (k == 1); if k == 1, ok = ok && strcmp(q0.data{1, 11}, sprintf('%.1f', 100 * mean(r.sol.q == 1))); end      % 결과 하나의 요약 표: 고정해 비율
    if k == 1, ok = ok && isequal(isnan(z.sol.ratio), isnan(r.sol.ratio)) && d(z.sol.ratio, r.sol.ratio) < 1e-4 && isequal(z.sol.nfix, r.sol.nfix) && isequal(z.sol.nb, r.sol.nb) && isequal(z.sol.n_reset, r.sol.n_reset) && q.drawn(6); end
    api.load_b('results/gui_rtk_meta.json'); q = api.cmp(); s = api.state(); e1 = [e1 s.err]; for m = 1:numel(tt), api.tab(m); s = api.state(); e1 = [e1 s.err]; end %#ok<AGROW>
    check(ok && isempty(e1) && all(abs(str2double(q.data(3, 2:end))) < 1e-3) && startsWith(q.diff{1, 1}, '없음'), '%s 결과 불러오기: 해·잔차·통계가 같고, 같은 결과끼리 비교하면 차이와 설정 차이가 없음 %s', upper(c.mode), e1);
    % 위성별 SNR: CNJU 파일에는 SNR 이 없고(k = 1), SUWN 에는 두 주파수가 있다(k = 2)
    a = r.res.obs_tab; b = s.resB.res.obs_tab; api.tab(4); x = findall(api.fig, 'Type', 'text'); x = arrayfun(@(o) strjoin(cellstr(o.String), ' '), x, 'UniformOutput', false);
    if k == 1
        api.view('rcv', 'base'); s = api.state(); e1 = s.err; w = findall(api.fig, 'Type', 'axes'); w = arrayfun(@(o) o.YLabel.String, w, 'UniformOutput', false);
        check(isempty(e1) && isempty(getfield(snr_table(r.res, 1), 'snr')) && any(contains(x, '이동국 관측 파일에 이 주파수의 SNR 이 없습니다')) && any(strcmp(w, 'SNR [dBHz]')), 'RTK SNR 탭: 이동국 파일에 SNR 이 없으면 그 이유를 안내하고, 기준국 SNR 은 그림 %s', e1);
    else
        api.view('freq', 2); s = api.state(); ax = findall(api.fig, 'Type', 'axes'); yl = arrayfun(@(o) o.YLabel.String, ax, 'UniformOutput', false);
        check(isempty(s.err) && any(strcmp(yl, 'SNR [dBHz]')) && isequal(unique(a.freq), [1; 2]) && isequal(a.sat, b.sat) && isequal(a.epoch, b.epoch) && isequal(a.freq, b.freq) && d(a.snr, b.snr) < 1e-3 && d(a.el, b.el) < 1e-5 && isequal(a.slip, b.slip) && all(a.rcv == 1), 'PPP SNR: 두 주파수를 저장하고 불러와 그림 %s', s.err);
    end
    % 슬립 세로선 켜고 끄기 (두 탭이 같은 선택): 위성 하나 + 시간축에서만 누를 수 있다
    if strcmp(c.mode, 'rtk')
        a = api.sky(); k = a.sk; j = r.sol.valid; [~, m] = min(k.r, [], 2); m = k.rf(sub2ind(size(k.rf), (1:numel(m))', m));      % r = 90° − 고도각
        check(isequal(s.resB.res.ref, r.res.ref) && all(sum(k.rf(j, :), 2) == 1) && mean(m(j)) > 0.95, 'RTK 스카이플롯: 유효 epoch 마다 기준 위성 하나, 가장 높은 위성인 비율 %.1f%%', 100 * mean(m(j)));
    end
    if strcmp(c.mode, 'rtk')
        a = r.res; b = s.resB.res; m = isfinite(a.v_fix);
        ok = isequal(m, isfinite(b.v_fix)) && d(a.v_fix, b.v_fix) < 1e-5 && isequal(unique(a.epoch(m)), find(r.sol.q == 1)) && ~any(m & a.excluded) && max(abs(a.v_fix(m)) ./ a.sigma(m)) < r.cfg.rtk.fix_res_thres + 0.1;
        api.tab(3); e1 = ''; w = {}; for o = {'float', 'fix'}, for lay = {'side', 'overlay'}, api.view('over', lay{1}); api.view('amb', o{1}); s = api.state(); e1 = [e1 s.err]; x = findall(api.fig, 'Type', 'tiledlayout'); w{end + 1} = strjoin(arrayfun(@(p) strjoin(cellstr(p.Title.String), ' '), x, 'UniformOutput', false)); end, end %#ok<AGROW>
        api.view('amb', 'float'); x = a.type == 1 & m;
        check(ok && isempty(e1) && all(contains(w(1:2), '이중차분, 실수해')) && all(contains(w(3:4), '고정한 epoch 만')), 'RTK 고정해 잔차: 고정한 epoch 에만 있고 저장·불러오기가 같음, 위상 RMS 실수해 %.1f → 고정해 %.1f mm %s', 1e3 * sqrt(mean(a.v(x) .^ 2)), 1e3 * sqrt(mean(a.v_fix(x) .^ 2)), e1);
    end
    api.clear_b(); a = r.res.obs_tab; v = mode(a.sat(ismember(a.slip, [1 2 4]) & a.rcv == 1)); m = [0 0 0 0]; cb = @() findall(api.fig, 'Type', 'uicheckbox', 'Text', '슬립');
    api.tab(3); w = any([cb().Enable]); api.view('sat', char(sat_str(v))); api.view('by', 'time'); w = [w all([cb().Enable])]; nl = @() numel(findall(api.fig, 'Type', 'constantline', 'Alpha', 0.45));
    m(1) = nl(); api.view('mark', false); m(2) = nl(); api.tab(4); m(3) = nl(); api.view('mark', true); api.tab(3); m(4) = nl(); s = api.state(); api.view('sat', '전체'); api.view('by', 'el');
    check(isempty(s.err) && isequal(w, [false true]) && m(1) > 0 && m(2) == 0 && m(3) == 0 && m(4) >= m(1), '%s 슬립 세로선 켜기·끄기: 켬 %d개, 끔 %d개 %s', upper(c.mode), m(1), m(2), s.err);
    delete(fullfile(root, 'results', 'gui_rtk_obs.csv')); api.load('results/gui_rtk_meta.json'); s = api.state(); check(isempty(s.err) && ~isfield(s.result.res, 'obs_tab'), '%s: _obs.csv 가 없어도 불러옴 %s', upper(c.mode), s.err);
    api.clear_b(); g = fullfile(root, 'results', 'gui_rtk_res.csv'); t = regexprep(fileread(g), sprintf('(,[^,\\n]*){%d}(\\r?\\n)', 2 + 2 * strcmp(c.mode, 'rtk')), '$2');      % type 부터 끝까지의 열을 지운다
     fid = fopen(g, 'w'); fwrite(fid, t); fclose(fid);
    api.load('results/gui_rtk_sol.csv'); s = api.state(); check(contains(s.err, '예전 버전') && contains(s.err, '다시 실행'), '코드·위상 구분이 없는 예전 %s 파일은 다시 실행하라고 안내', upper(c.mode));
    delete(fullfile(root, 'results', 'gui_rtk*'));
end

% RTK 의 SNR (이동국 SEJN, 기준국 CNJU): 같은 관측의 SPP 와 값이 같고, 잔차에 없는 기준 위성도 들어 있다
c = load_config('config/sejn_cnju_rtk.json', root); m = c.data; c.data.obs = m.base_obs; c.data.base_obs = m.obs; c.data.ref_xyz = m.base_xyz; c.data.base_xyz = m.ref_xyz;
if isfile(fullfile(root, char(m.obs))) && isfile(fullfile(root, char(m.base_obs)))
    [z, r, x] = run_positioning(c); c.mode = 'spp'; c.estimator = 'lsq'; c.freq_mode = 'single'; c.signals.G = 'C1C'; [~, p] = run_positioning(c);
    a = snr_table(r, 1); b = snr_table(r, 2); id = @(z) z.epoch(:) * 1000 + z.sat(:); [t, i] = ismember(id(p), id(a)); w = t & isfinite(p.snr);
    check(sum(w) > 20000 && max(abs(a.snr(i(w)) - p.snr(w))) == 0 && max(abs(a.el(i(w)) - p.el(w))) < 1e-5 && numel(b.snr) > 20000 && sum(~ismember(id(a), id(r))) > 2000 && ~isempty(getfield(snr_table(p, 2), 'note')), ...
        'RTK SNR: 같은 관측의 SPP 와 %d개가 모두 같고, 잔차에 없는 위성(기준 위성 등) %d개도 저장', sum(w), sum(~ismember(id(a), id(r))));
    p.sat = p.sat(:); p2 = snr_table(r, 1, 2, 'rtk'); check(isempty(p2.snr) && contains(p2.note, '기준국 관측 파일') && contains(getfield(snr_table(p, 1, 2, 'spp'), 'note'), '쓰지 않습니다'), '값이 없는 이유를 수신기와 방식에 맞게 적음');
    % 슬립: 30 s 자료에서는 LLI 가 켜진 관측이 모두 슬립이고(slip_lli_gap_s), 원인이 LLI 인 것에는 어느 주파수엔가 LLI 가 켜져 있다
    q = r.obs_tab; q = structfun(@(o) o(q.rcv == 1), q, 'UniformOutput', false); key = @(e, s, f) e(:) * 1e4 + s(:) * 10 + f(:); o = x.obs; w = zeros(0, 1);
    for f = 1:2, l = o.lli(:, 3 * f); L = o.val(:, 3 * f); m = isfinite(l) & L ~= 0 & isfinite(L); m(m) = bitand(uint8(l(m)), 3) ~= 0; w = [w; key(o.epoch_idx(m), o.sat(m), f)]; end %#ok<AGROW>
    k = ismember(key(q.epoch, q.sat, q.freq), w); n = q.slip == 1; g = ismember(floor(key(q.epoch, q.sat, q.freq) / 10), floor(w / 10));
    check(sum(k) > 50 && all(q.slip(k) > 0) && all(g(n)) && sum(n) <= 2 * x.nslip.rover(1) && any(q.slip == 0), '슬립 위치: 관측 파일의 LLI 표시 %d개가 모두 슬립으로 남고, 원인이 LLI 인 %d개에는 모두 표시가 있음', sum(k), sum(n));
    f2 = figure('Visible', 'off'); in = struct('w0', z.week(1), 'tow0', floor(z.tow(1) / 86400) * 86400, 'xlabel', 't', 'opt', plot_opts()); draw_slips(f2, r.obs_tab, z, in, 'all');
    ax = findobj(f2, 'Type', 'axes'); y = findobj(ax, 'Type', 'line', 'Marker', '.', 'MarkerSize', 9); y = sum(arrayfun(@(o) numel(o.XData), y)); a = r.obs_tab; m = a.slip > 0 & ~(a.slip == 3 & a.epoch == min(a.epoch));
    check(y == size(unique([a.rcv(m), a.epoch(m), a.sat(m)], 'rows'), 1) && numel(ax.YTick) == numel(unique(a.sat)), '슬립 그림의 점 %d개 = 기록한 슬립 (수신기·위성·epoch)', y);
    clf(f2); v = mode(a.sat(ismember(a.slip, [1 2 4]) & a.rcv == 1)); draw_residual_sat(f2, r, v, 'time', z, in); n = numel(findall(f2, 'Type', 'constantline', 'LineStyle', '-', 'Alpha', 0.45));
    check(n == 3 * numel(unique(a.epoch(a.sat == v & a.rcv == 1 & ismember(a.slip, [1 2 4])))), '위성 하나의 시계열 세 칸에 이동국 슬립마다 세로선'); close(f2);
else, fprintf('  [skip] RTK SNR 입력 파일 없음\n');
end

% 설정 차이: 바꾼 것만, 영향이 없는 것은 빼고, JSON 을 거친 설정과 견줘도 같음
d = load_config('', root); a = load_config('config/sejn_cnju_rtk.json', root); b = a;
b.rtk.slip_method = 'gf_mw'; b.rtk.reset_on_reject = false; b.rtk.slip_lli_gf_m = 0.03; b.output.name = 'x'; b.plot.u = [-1 1]; b.data.ref_xyz = [1 2 3]; b.ppp.tide = ~b.ppp.tide; b.signals.E = {'C1X', 'C5X'};
T = cfg_diff(a, jsondecode(jsonencode(b)), d, F);
check(isequal(sort(T(:, 1)), sort({'슬립 검출 알고리즘'; '거부된 위상 재시작'; 'rtk.slip_lli_gf_m'})) && isequal(T(strcmp(T(:, 1), '거부된 위상 재시작'), 2:3), {'사용', '사용 안 함'}) && isempty(cfg_diff(a, jsondecode(jsonencode(a)), d, F)), ...
    '설정 차이: 바꾼 옵션 3개만 화면 이름으로 (출력, 그래프, 쓰지 않는 묶음은 빼고)');
o = a; o.rtk = rmfield(o.rtk, {'slip_method', 'ar_ratio'}); b = a; b.rtk.ar_ratio = 2; T = cfg_diff(o, b, d, F); u = load_config('config/sejn_spp_lsq.json', root); V = cfg_diff(u, a, d, F);
check(isequal(T, {'ratio 임계값', '기록 없음', '2'}) && strcmp(V{1, 1}, '측위 방식') && ~any(startsWith(V(:, 1), {'rtk.', 'ekf.', 'lsq.'})), '예전 결과에 없는 설정은 기본값과 다를 때만 표시, 방식이 다르면 함께 쓰는 항목만 비교');
end


function at = press_at(api, stage, fn)
% 실행 중 그 단계의 40 % 를 넘으면 fn 을 한 번 부르는 타이머. at() = 누른 순간의 상태와 그 뒤 지난 시간 (부르면 타이머를 지움)
R = containers.Map('KeyType', 'char', 'ValueType', 'any');
tm = timer('ExecutionMode', 'fixedSpacing', 'Period', 0.05, 'TimerFcn', @fire); start(tm);
at = @get;
    function fire(~, ~)
        if ~isvalid(api.fig) || isKey(R, 'a'), return; end
        a = api.job();
        if ~a.on || ~strcmp(a.stage, stage) || ~(a.i > 0.4 * a.n), return; end
        R('a') = a; R('t') = tic;
        fn();
        if ~isvalid(tm), return; end
        stop(tm); delete(tm);
    end
    function a = get()
        a = []; if isKey(R, 'a'), a = R('a'); a.dt = toc(R('t')); end
        if isvalid(tm), stop(tm); delete(tm); end
    end
end

function tf = fails(f)
tf = false;
try, f(); catch, tf = true; end %#ok<NOCOM>
end

function cleanup(api, tmp)
if isvalid(api.fig), close(api.fig); end          % 본 창을 닫으면 설정 창도 닫힌다
if isfile(tmp), delete(tmp); end
end
