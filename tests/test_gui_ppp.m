function test_gui_ppp()
% TEST_GUI_PPP  GUI 의 PPP: 입력 파일 칸, 설정 항목과 잠금, 저장, 코드 Bias 자동, 측위 중지, Bias 파일 없는 측위, 수렴 시간과 PPP 추정값 탭
%   (해의 정확도와 RTKLIB 비교는 test_ppp 에서 본다)
fprintf('test_gui_ppp\n');
root = fileparts(fileparts(mfilename('fullpath')));
f = 'config/suwn_ppp_static.json';
api = gnss_gui(f, 'off'); done = onCleanup(@() delete([api.dlg, api.pdlg, api.fig]));
tmp = [tempname '.json']; d1 = onCleanup(@() delete_if(tmp));
lab = {'기준국 관측 파일', '정밀궤도 SP3', '정밀시계 CLK', '코드 Bias BIA', '안테나 모델'};
vis = @() cellfun(@(t) logical(get(findall(api.fig, 'Type', 'uilabel', 'Text', t), 'Visible')), lab);
html = @() get(findall(api.fig, 'Type', 'uihtml'), 'HTMLSource');

% 입력 파일 칸: 방식과 보정에 따라 쓰는 것만
a = vis(); api.set('ppp.osb', 'off'); b = vis(); api.set('ppp.sat_ant', 'off'); c = vis(); api.set('ppp.ant_corr', 'none'); d = vis();
api.open('config/sejn_cnju_rtk.json'); e = vis(); api.open('config/sejn_spp_lsq.json'); g = vis();
check(isequal(a, logical([0 1 1 1 1])) && isequal(b, logical([0 1 1 0 1])) && isequal(c, b) && isequal(d, logical([0 1 1 0 0])) && isequal(e, logical([1 0 0 0 0])) && ~any(g), ...
    '입력 파일 칸: PPP 면 SP3, CLK, BIA, 안테나 모델. 끈 보정의 파일 칸은 숨김');

% 설정 탭과 잠금
api.open(f); en = @(k) cellfun(@(q) api.enabled(q), k); K = {'ppp.q_pos_static', 'ppp.std_pos_kin', 'ppp.std_isb0', 'ppp.prn_isb'};
t = api.tabs(); a = en(K); api.set('ppp.dynamics', 'kinematic'); api.set('systems', 'GE'); b = en(K);
api.set('motion', 'kinematic'); c = en({'ppp.dynamics'}); api.set('motion', 'static'); api.save(tmp); u = load_config(tmp, root);
check(isequal(t, {'측위 방식', '위성과 신호', '보정과 검사', '사이클 슬립', '필터'}) && isequal(a, logical([1 0 0 0])) && isequal(b, logical([0 1 1 1])) && ~c && strcmp(u.ppp.dynamics, 'static'), ...
    '설정 탭 다섯 개, 이동 모델과 시스템 수에 따라 쓰지 않는 칸은 잠기고, 정지 측위로 되돌리면 이동 모델도 정지');

% 저장
api.open(f); n0 = count(html(), '>변경<'); api.set('ppp.tide', 'off'); api.set('ppp.prn_trop', 2e-4); api.set('rtk.slip_method', 'gf'); api.set('ekf.gate_sigma', 6); h = html(); api.save(tmp); s = api.state(); u = load_config(tmp, root); v = load_config(f, root);
v.ppp.tide = false; v.ppp.prn_trop = 2e-4; v.rtk.slip_method = 'gf'; v.ekf.gate_sigma = 6;
check(isempty(s.err) && isequaln(u, v) && count(h, '>변경<') == n0 + 4, '바꾼 PPP 옵션 4개만 저장되고 요약에 표시됨 %s', s.err);

% 코드 Bias: 자동이면 파일이 있을 때만 보정. 예전 설정의 참/거짓도 읽는다
api.open(f); a = html(); api.set('data.bia', ''); b = html(); api.save(tmp); s = api.state(); e1 = s.err; api.set('ppp.osb', 'on'); api.save(tmp); s = api.state();
w = jsondecode(fileread(fullfile(root, f), 'Encoding', 'UTF-8')); o = cell(1, 2);
for k = 1:2, w.ppp.osb = k == 1; write_text(tmp, jsonencode(w)); q = load_config(tmp, root); o{k} = q.ppp.osb; end
check(contains(a, '자동 → 보정<') && contains(b, '파일 없음') && isempty(e1) && contains(s.err, '코드 Bias') && isequal(o, {'on', 'off'}), ...
    '코드 Bias 자동: 파일이 없어도 설정이 유효, 사용으로 고르면 파일이 없을 때 안내');
q = load_config(f, root); q.data.antex = 'no.atx'; q.data.bia = 'no.BIA'; a = fails(@() check_inputs(q)); q.ppp.osb = 'off'; q.ppp.sat_ant = false; q.ppp.ant_corr = 'none';
b = isfile(fullfile(root, q.data.obs)) && fails(@() check_inputs(q)); q.ppp.sat_ant = true; q.data.antex = {'a.atx', 'b.atx'}; c = fails(@() check_inputs(q));
check(a && ~b && c, '끈 보정의 파일은 확인하지 않음, 안테나 모델은 파일 하나만');

% 설정 차이: 함께 쓰는 사이클 슬립 항목은 PPP 끼리도 비교하고, 정밀 제품은 PPP 끼리만
F = gui_fields(); d0 = load_config('', root); p = load_config(f, root); q = p; q.rtk.slip_method = 'lli'; q.data.bia = ''; q.rtk.ar_ratio = 2;
T = cfg_diff(p, q, d0, F); V = cfg_diff(load_config('config/sejn_spp_lsq.json', root), p, d0, F);
check(isequal(sort(T(:, 1)), sort({'슬립 검출 알고리즘'; '코드 Bias BIA'})) && ~any(ismember(V(:, 1), lab(2:4))), '설정 차이: 슬립 검출과 코드 Bias 파일만');

% 수렴 시간: 정의대로 만든 오차 (0~2시간 20 cm, 2~3시간 7 cm, 그 뒤 1 cm, 중간에 잠깐 2 cm 로 내려감)
x0 = [-3062024 4055448 3841819]; n = 720; t = (0:n - 1)' / 120; d = 0.2 * ones(n, 1); d(t >= 2) = 0.07; d(t >= 3) = 0.01; d(50:60) = 0.02;
z = struct('week', 2447 * ones(n, 1), 'tow', 172800 + 3600 * t, 'x', x0 + d .* [1 0 0], 'valid', true(n, 1)); z.valid(400) = false; z.x(400, :) = NaN;
a = converge_time(z, x0); y = z; y.x(end - 60, 1) = x0(1) + 0.2; b = converge_time(y, x0); [e, tx] = converge_time(z, x0 + [1 0 0]);
check(max(abs(a - [2 3])) < 1e-9 && all(isnan(b)) && all(isnan(e)) && contains(tx, '이동국 기준 좌표'), '수렴 시간: 잠깐 내려간 것은 세지 않고, 끝까지 1시간 넘게 머물러야 수렴');

% 실행: 중지, 코드 Bias 파일 없는 측위
c = load_config(f, root); need = [reshape(cellstr(c.data.sp3), 1, []), {c.data.obs, c.data.nav, c.data.clk, c.data.antex}];
if ~all(cellfun(@(q) isfile(fullfile(root, q)), need)), fprintf('  [skip] PPP 입력 파일 없음\n'); return; end
rm = onCleanup(@() delete(fullfile(root, 'results', 'gui_ppp*')));
q = c; q.data.clk = ''; sp = signal_plan(q); ob = read_rinex_obs(fullfile(root, q.data.obs), struct('systems', 'G', 'codes', {reshape([sp.codes; sp.snr; sp.phase], 1, [])}));
a = ppp_products(q, ob.header, sp); q.ppp.dynamics = 'kinematic'; b = ppp_products(q, ob.header, sp);
check(numel(a.note) == 1 && numel(b.note) == 1 && contains(a.note{1}, 'SP3 의 시계') && ~contains(a.note{1}, '이동 측위') && contains(b.note{1}, '이동 측위') && contains(b.note{1}, 'CLK 파일을 넣는'), ...
    '정밀시계 파일이 없으면 알림: 이동 모델일 때만 CLK 파일을 권함');
api.open(f); api.set('output.name', 'gui_ppp'); api.set('data.bia', '');
R = containers.Map({'t'}, {''}); tm = timer('ExecutionMode', 'fixedSpacing', 'Period', 0.05, 'TimerFcn', @(~, ~) stop_at(api, R)); start(tm);
api.run(); stop(tm); delete(tm); s = api.state(); j = api.job();
check(isempty(s.err) && ~j.on && contains(R('t'), 'epoch') && isempty(s.result) && isempty(dir(fullfile(root, 'results', 'gui_ppp*'))), 'PPP 측위 단계에서 중지 (%s): 결과 파일 없음 %s', R('t'), s.err);
api.run(); s = api.state(); r = s.result;
e = enu_errors(r.sol, c.data.ref_xyz(:)'); e = e(find(r.sol.valid, 1, 'last'), :); z = findall(api.fig, 'Type', 'uitextarea'); z = vertcat(z.Value);
check(isempty(s.err) && mean(r.sol.valid) > 0.99 && norm(e) < 0.02 && numel(r.meta.notes) == 1 && contains(r.meta.notes{1}, '코드 Bias') && any(contains(z, '코드 Bias 파일이 없어')), ...
    '코드 Bias 파일 없이 측위: 24시간 뒤 3D 오차 %.1f mm, 알림이 결과와 화면에 남음 %s', 1e3 * norm(e), s.err);

% PPP 추정값 탭: 수렴 시간, 저장하고 불러오기, 기준에 따른 표시
yl = @() arrayfun(@(o) string(o.YLabel.String), findall(api.fig, 'Type', 'axes')); lines = @() subsref(api.cmp(), substruct('.', 'lines', '{}', {1}));
[h, tx] = converge_time(r.sol, c.data.ref_xyz); q = api.cmp(); a = yl(); m = r.meta.summary.ppp;
check(q.drawn(8) && all(ismember(["3D 오차 [m]", "대류권 지연 [m]", "수신기 시계 [ns]"], a)) && ~any(a == "Bias 변화 [m]") && any(strcmp(lines(), tx)) && isequal([m.conv_10cm_h m.conv_5cm_h], h) && all(h < 2), 'PPP 추정값 탭과 요약: %s', tx);
e1 = ppp_est_lines(r.sol, r.meta.config, 'G'); g = r.sol; g.isb_sys = 'E'; g.isb = 2 * ones(numel(g.tow), 1); q = r.meta.config; q.data.bia = 'x'; e2 = ppp_est_lines(g, q, 'GE');
check(all(ismember(e1, lines())) && ~any(contains(e1, '시스템 간')) && any(contains(e1, '위성 코드 Bias: 보정 안 함')) && strcmp(e1{2}, e2{2}) && any(contains(e2, '(Galileo − GPS) 2.000 ± 0.000 m')) && any(contains(e2, 'product 로 보정')), '요약: 추정한 상태의 평균과 표준편차, 위성 코드 Bias 는 보정 여부만');
E1 = getfield(api.cmp(), 'est'); m = ppp_est(r.sol); k0 = m.clk / getfield(gnss_const(), 'c') * 1e9;
check(contains(getfield(api.cmp(), 'est_note'), '전체 시간') && size(E1, 1) == 2 && size(E1, 2) == 6 && isequal(E1(2, 2:6), {sprintf('%.2f', h(1)), sprintf('%.2f', h(2)), sprintf('%.3f ± %.3f', m.ztd), sprintf('%.3f ± %.3f', m.zwd), sprintf('%.2f ± %.2f', k0)}), '요약 표: 수렴 시간, 대류권 지연, 습윤지연, 수신기 시계 = 직접 계산한 값, GPS 단독이면 Bias 열 없음');
e = enu_errors(r.sol, c.data.ref_xyz(:)'); k = after_1h(r.sol);
% 분석 구간: 표·글·그림이 모두 그 구간의 값이고, 수렴 시간과 원래 결과는 그대로
q0 = api.cmp(); api.range('01:00:00', '20:30:30'); s = api.state(); q = api.cmp(); u = day_seconds(r.sol); k2 = u >= 3600 & u <= 73830; m = error_stats(e(k2, :)); g = r.sol; for o = {'ztd', 'zwd', 'clk', 'valid', 'isb'}, g.(o{1}) = g.(o{1})(k2, :); end, g = ppp_est(g);
a = findall(api.fig, 'Type', 'axes'); a = a(arrayfun(@(o) strcmp(o.YLabel.String, 'E [m]'), a)); a = a(1).XLim; tt = arrayfun(@(o) strjoin(string(o.Title.String)), findall(api.fig, 'Type', 'tiledlayout'));
check(isempty(s.err) && size(q.part{1}, 1) == 5 && strcmp(q.part{1}{5, 4}, sprintf('%.4f', m.D3.rms)) && strcmp(q.data{1, 6}, q.part{1}{5, 4}) && isequal(q.est(2, 2:3), q0.est(2, 2:3)) && strcmp(q.est{2, 4}, sprintf('%.3f ± %.3f', g.ztd)) && ~strcmp(q.est{2, 6}, q0.est{2, 6}) ...
    && isequaln(s.result, r) && max(abs(a - [1 73830 / 3600])) < 1e-6 && m.D3.rms < 0.7 * r.meta.summary.enu_error_m.D3.rms, '분석 구간 01:00:00 ~ 20:30:30: 3D RMS 전체 %.1f → %.1f mm, 추정값 평균과 시간축도 그 구간, 수렴 시간은 그대로 %s', 1e3 * r.meta.summary.enu_error_m.D3.rms, 1e3 * m.D3.rms, s.err);
check(contains(q.range_note, sprintf('%d/%d', sum(k2), numel(u))) && any(startsWith(q.lines{1}, '분석 구간 2026-12-01 01:00:00 ~ 20:30:30 GPST')) && any(contains(q.lines{1}, sprintf('epoch %d, 유효 %d', sum(k2), sum(r.sol.valid(k2))))) && contains(q.est_note, '분석 구간') && sum(contains(tt, '분석 구간 2026-12-01 01:00:00 ~ 20:30:30')) >= 4, '일부 구간임을 구간 줄, 요약 글, 그래프 제목에 적음');
for o = 1:8, api.tab(o); end, api.seek(12); s = api.state(); er = s.err; api.range('1시', '02:00:00'); s = api.state(); e2 = s.err; api.range('03:00:00', '02:00:00'); s = api.state(); e3 = s.err; api.range('30:00:00', '31:00:00'); s = api.state(); e5 = s.err; api.range('01:00:00', '02:00:00', '2026-12-02', '2026-12-02'); s = api.state(); e4 = s.err; api.range('01:00:00', '02:00:00', '2026-02-30', '2026-12-02'); s = api.state(); e6 = s.err; q = api.cmp();
check(isempty(er) && contains(e2, '시:분:초') && contains(e3, '빨라야') && contains(e4, '유효한 해가 없습니다') && contains(e5, '24:00:00') && contains(e6, '년-월-일') && any(startsWith(q.lines{1}, '분석 구간 2026-12-01 01:00:00')), '잘못 넣은 구간은 이유를 알리고 보던 구간을 지킴 %s', er);
api.range_all(); q = api.cmp(); check(isequal(q.part, q0.part) && isequal(q.est, q0.est) && isequal(q.lines, q0.lines) && strcmp(q.range_note, '전체 시간의 결과') && isequal(q.range, {'00:00:00', '23:59:30'}), '전체 시간으로 되돌리면 처음과 같음');
% 자정을 넘긴 자료: 둘째 날만 잘라도 시간축의 원점은 첫날 0시. 토요일에서 일요일이면 주가 바뀐다
y = struct('week', [2447; 2447; 2448; 2448], 'tow', [604740; 604770; 0; 30]); u = day_seconds(y); check(isequal(u', [86340 86370 86400 86430]) && hms_parse('24:00:30') == 86430 && strcmp(hms_text(86430), '24:00:30') && all(isnan([hms_parse('1'), hms_parse('01:60:00'), hms_parse('a:b:c')])) && hms_parse('01:30') == 5400, '시각: 자정과 주가 바뀌어도 이어지고, 시:분:초 를 읽고 씀');
f = figure('Visible', 'off'); draw_enu_timeseries(f, struct('name', 'a', 'sol', r.sol, 'color', [0 0 1]), c.data.ref_xyz(:)', struct('w0', r.sol.week(1), 'tow0', r.sol.tow(1), 'xlabel', 't')); a = findobj(f, 'Type', 'axes', '-function', @(q) strcmp(q.YLabel.String, 'E [m]')); y = ylim(a); close(f);
check(y(2) < max(abs(e(:, 1))) && y(2) >= pctl(abs(e(k, 1)), 99.5), '시계열의 세로축은 처음 1시간을 뺀 오차에 맞춤: E ±%.3f m (전체 최대 %.3f m)', y(2), max(abs(e(:, 1))));
api.load('results/gui_ppp_sol.csv'); s = api.state(); u = s.result.sol; w = @(p, q) max(abs(p - q), [], 'omitnan');
check(isempty(s.err) && w(u.ztd, r.sol.ztd) < 1e-4 && w(u.zwd, r.sol.zwd) < 1e-4 && isequal(isnan(u.ztd), isnan(r.sol.ztd)) && isequal(u.n_init, r.sol.n_init) && isempty(u.isb_sys) && any(strcmp(lines(), tx)) && all(ismember(e1, lines())) && isequal(getfield(api.cmp(), 'est'), E1), '저장한 PPP 결과를 불러와도 추정값과 수렴 시간이 같음 %s', s.err);
api.set('data.ref_type', 'mean'); q = getfield(api.cmp(), 'est'); a = any(contains(lines(), '수렴 시간')) || ~isequal(q(2, 2:3), {'–', '–'}) || ~isequal(q(2, 4:6), E1(2, 4:6)); api.set('motion', 'kinematic'); s = api.state(); b = yl();
check(~a && isempty(s.err) && any(b == "3D σ [m]") && ~any(contains(lines(), '수렴 시간')), '평균 좌표나 이동 측위면 수렴 시간을 계산하지 않고, 이동 측위는 오차 대신 3D σ 를 그림 %s', s.err);

% 시스템 간 Bias: 저장 형식과 그림 (추정값은 test_ppp 에서 본다)
y = r.sol; y.isb_sys = 'EC'; y.isb = [2 + 0.01 * randn(numel(y.tow), 1), 8 * ones(numel(y.tow), 1)]; f1 = [tempname '.csv']; d2 = onCleanup(@() delete_if(f1)); write_sol_csv(f1, y); u = read_sol_csv(f1);
f2 = figure('Visible', 'off'); in = struct('w0', y.week(1), 'tow0', floor(y.tow(1) / 86400) * 86400, 'xlabel', 't'); old = rmfield(r.sol, {'ztd', 'isb', 'isb_sys'});
v = struct('name', {'A: x', 'B: y'}, 'sol', {y, old}, 'color', {[0 0 1], [1 0 0]}, 'info', in, 'ref', c.data.ref_xyz(:)', 'conv', '', 'sys0', 'G'); draw_ppp(f2, v, plot_opts());
lg = findobj(f2, 'Type', 'legend'); lg = [lg.String]; a = numel(findobj(f2, 'Type', 'axes')); b = any(contains(arrayfun(@(o) string(strjoin(cellstr(o.String))), findall(f2, 'Type', 'text')), '예전 결과')); close(f2);
check(strcmp(u.isb_sys, 'EC') && w(u.isb(:), y.isb(:)) < 1e-4 && a == 4 && any(contains(lg, 'BeiDou − GPS (평균 8.000 m)')) && b, '시스템 간 Bias: 시스템 이름과 함께 저장되고 넷째 칸에 그려짐, 값이 없는 예전 결과는 안내');
end

function stop_at(api, R)
j = api.job();
if j.on && strcmp(j.stage, '측위') && j.i > 0.1 * j.n && isempty(R('t')), R('t') = j.text; api.press(); end
end

function write_text(file, t)
fid = fopen(file, 'w'); fwrite(fid, unicode2native(t, 'UTF-8')); fclose(fid);
end

function tf = fails(fn)
tf = false;
try, fn(); catch, tf = true; end
end

function delete_if(f)
if isfile(f), delete(f); end
end
