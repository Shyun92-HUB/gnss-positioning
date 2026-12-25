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
        check(isequal(tt(6:7), {'미지정수', '요약'}) && q.drawn(6) && isfield(r.meta, 'base') && ~contains(r.meta.summary.signal.label, 'IF'), 'RTK 결과면 미지정수 탭이 요약 앞에 나옴');
        for m = [6 7 1 2], api.tab(m); s = api.state(); e1 = [s.err '']; if ~isempty(e1), break; end, end
        f2 = figure('Visible', 'off'); o = plot_opts(); in = struct('w0', r.sol.week(1), 'tow0', floor(r.sol.tow(1) / 86400) * 86400, 'xlabel', 't'); b = r.sol; b.q(b.q == 1 & mod((1:numel(b.q))', 2) == 0) = 2;
        w = struct('name', {'A', 'B'}, 'sol', {r.sol, b}, 'color', {[0 0 1], [1 0 0]}, 'info', in, 'thres', {3, 2.5}); draw_ambiguity(f2, w, o); ax = findobj(f2, 'Type', 'axes', '-function', @(q) strcmp(q.YLabel.String, 'ratio'));
        n1 = numel(findobj(ax, 'Type', 'constantline')); clf(f2);
        z = struct('name', {'A', 'B'}, 'sol', {r.sol, b}, 'ref', r.meta.reference.xyz_m, 'ref_source', 'input'); z = compare_results(z(1), z(2)); for m = {'time', 'overlay', 'side', 'diff'}, clf(f2); draw_compare(f2, z, m{1}, o); end, clf(f2); draw_track(f2, z, [0 0 1; 1 0 0], o); close(f2);
        check(isempty(e1) && n1 == 2 && abs(z.R(1).fix_pct - a.fix_pct) < 1e-9 && z.R(2).fix_pct < 0.6 * a.fix_pct && isequal(z.R(1).stat.D3, z.R(2).stat.D3) && z.R(2).stat_fix.n == sum(b.q == 1), 'RTK 두 결과 비교: 고정률과 고정해만의 통계를 따로 계산하고 모든 그림이 그려짐 %s', e1);
    else
        check(isequal(tt{end}, '요약') && ~any(strcmp(tt, '미지정수')) && size(q.part{1}, 1) == 5, 'RTK 가 아닌 결과면 미지정수 탭과 고정해 통계가 없음');
    end
    delete(fullfile(root, 'results', 'gui_rtk*'));
end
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
