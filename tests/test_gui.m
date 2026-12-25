function test_gui()
% TEST_GUI  GUI: (1) 화면 값 ↔ 설정 변환, (2) 숨긴 창에서 열기·바꾸기·저장, (3) 실행 결과 = main_run 결과

fprintf('test_gui\n');
root = fileparts(fileparts(mfilename('fullpath')));
F = gui_fields();
d = load_config('', root);
miss = {F(cellfun(@(k) isempty(cfg_get(d, k)) && ~startsWith(k, {'data.', 'output.'}), {F.key})).key};
check(isempty(miss), '화면 항목 %d개의 키가 모두 default.json 에 있음', numel(F));

% (1) 변환
check(isequal(gui_from_text('codes', 'c1c, c2w', ''), {'C1C', 'C2W'}) && strcmp(gui_from_text('codes', 'C1C', ''), 'C1C') && ...
    isequal(gui_from_text('file', 'a\b.26o; c.26o', ''), {'a/b.26o', 'c.26o'}) && isempty(gui_from_text('xyz', '', '')), ...
    '글자 → 설정 값: 코드, 파일 목록, 빈 좌표');
check(fails(@() gui_from_text('xyz', '1, 2', '')) && fails(@() gui_from_text('xyz', '36.5, 127.3, 178', '')) && ...
    fails(@() gui_from_text('codes', ' ', '')), '숫자 부족, 위도·경도 입력, 빈 코드는 오류');

% (2) 숨긴 창
tmp = [tempname '.json'];
api = gnss_gui('config/sejn_spp_lsq.json', 'off');
done = onCleanup(@() cleanup(api, tmp));
all_cfg = dir(fullfile(root, 'config', '*.json'));
bad = {};
for k = 1:numel(all_cfg)
    api.open(['config/' all_cfg(k).name]);
    s = api.state();
    if ~isempty(s.err), bad{end + 1} = all_cfg(k).name; continue; end %#ok<AGROW>
    api.save(tmp);
    if ~isequaln(load_config(tmp, root), load_config(['config/' all_cfg(k).name], root)), bad{end + 1} = all_cfg(k).name; end %#ok<AGROW>
end
check(isempty(bad), '설정 파일 %d개를 열어 그대로 저장해도 설정이 같음 %s', numel(all_cfg), strjoin(bad, ' '));

api.open('config/sejn_spp_lsq.json');
u0 = jsondecode(fileread(fullfile(root, 'config', 'sejn_spp_lsq.json'), 'Encoding', 'UTF-8'));
api.set('elev_mask_deg', 10); api.set('systems', 'GE');
api.set('data.ref_xyz', '-3110081.5, 4082094.1, 3775023.6');
api.save(tmp);
u = jsondecode(fileread(tmp, 'Encoding', 'UTF-8'));
check(u.elev_mask_deg == 10 && isequal(u.systems(:), {'G'; 'E'}) && isempty(u.data.ref_label) && ...
    isequal(u.weight, u0.weight) && isequal(fieldnames(u), fieldnames(u0)), ...
    '바꾼 항목만 저장됨, 이동국 기준 좌표를 바꾸면 옛 출처 표시는 지워짐');
% 설정 창: 취소하면 되돌리고, 확인하면 남는다. 지원하지 않는 조합은 고를 수 없다
val = @(q) subsref(api.read(), substruct('.', 'val', '{}', {find(strcmp({F.key}, q))}));
api.open('config/sejn_spp_lsq.json');
api.options(); api.set('elev_mask_deg', 20); api.set('systems', 'GE'); api.open('config/suwn_ppp_static.json'); api.cancel();
s = api.state();
check(val('elev_mask_deg') == 15 && strcmp(getfield(api.read(), 'systems'), 'G') && strcmp(s.file, 'config/sejn_spp_lsq.json'), ...
    '설정 창 취소: 바꾼 값과 불러온 파일을 모두 되돌림');
api.options(); api.set('elev_mask_deg', 20); api.accept(); s = api.state();
check(isempty(s.err) && val('elev_mask_deg') == 20, '설정 창 확인: 바꾼 값이 남음');
api.options(); api.set('signals.G', 'L1C'); api.accept(); s = api.state();
check(~isempty(s.err), '설정 창 확인: 잘못된 신호 코드면 적용하지 않고 안내'); api.cancel();
api.set('systems', 'GR'); api.set('mode', 'ppp');
check(strcmp(val('freq_mode'), 'dual') && strcmp(getfield(api.read(), 'systems'), 'G'), 'PPP 를 고르면 이중 주파수, GLONASS 해제');
api.set('mode', 'spp');
check(strcmp(val('freq_mode'), 'single'), 'SPP 를 고르면 단일 주파수');
% 이동국 기준 좌표: XYZ ↔ 경위도
api.open('config/sejn_spp_lsq.json'); K = 'data.ref_xyz'; t0 = val(K);
for k = 1:6, api.flip(K); end
check(strcmp(val(K), t0), '변환 버튼을 여러 번 눌러도 저장되는 좌표가 그대로');
api.flip(K); x = api.xyz(K); p = {x.ed.Value};
api.type_xyz(K, p); s = api.state();
dx = norm(str2double(strsplit(val(K), ',')) - str2double(strsplit(t0, ',')));
check(isempty(s.err) && strcmp(x.form, 'llh') && strcmp(x.lab(1).Text, '위도 [DD]') && dx < 5e-4, '경위도·타원체고 %s, %s, %s 로 다시 넣은 좌표 차 %.2f mm', p{:}, 1e3 * dx);
api.type_xyz(K, {'95', '127', '100'}); s = api.state(); e1 = s.err; api.flip(K); s = api.state();
check(contains(e1, '위도') && ~isempty(s.err), '위도 95° 는 오류, 잘못된 좌표는 변환하지 않음');
api.type_xyz(K, {'', '', ''}); check(isempty(val(K)), '세 칸을 모두 비우면 이동국 기준 좌표 없음'); api.flip(K);
api.type_xyz(K, {'-3110081.5330, 4082094.0980, 3775023.5950', '', ''});
check(strcmp(val(K), t0), '첫 칸에 X, Y, Z 를 한꺼번에 붙여 넣으면 세 칸으로 나뉨');
% 도 ↔ 도분초
a = [36.522213381, -0.5, 127 + 59 / 60 + 59.999999 / 3600, -122.4194155];
b = arrayfun(@(q) gui_angle_parse(gui_angle_text('dms', q)), a);
check(max(abs(a - b)) < 0.51e-5 / 3600 && strcmp(gui_angle_text('dms', a(3)), '128° 00'' 00.00000"') && strcmp(gui_angle_text('dms', -0.5), '-0° 30'' 00.00000"'), ...
    '도 → 도분초 → 도: 차이 0.000005초 이하, 초 올림과 음수 처리');
check(all(abs(cellfun(@gui_angle_parse, {'36 31 19.968', '36:31:19.968', '36° 31'' 19.968"', '36도 31분 19.968초'}) - (36 + 31 / 60 + 19.968 / 3600)) < 1e-12) && ...
    fails(@() gui_angle_parse('36 60 0')) && fails(@() gui_angle_parse('36.5 31 0')) && fails(@() gui_angle_parse('36 31 19 1')) && fails(@() gui_angle_parse('abc')), ...
    '도분초 표기 네 가지를 읽고, 60분 등 잘못된 각도는 오류');
x = api.xyz(K); e0 = logical(x.dms.Enable); api.flip(K); e1 = logical(x.dms.Enable);
check(~e0 && e1, '도분초 버튼은 경위도일 때만 켜짐');
api.dms(K); x = api.xyz(K); p = {x.ed.Value}; v1 = val(K);
api.type_xyz(K, p); dx = norm(str2double(strsplit(val(K), ',')) - str2double(strsplit(t0, ',')));
check(strcmp(v1, t0) && strcmp(x.form, 'dms') && dx < 5e-4, '도분초 %s, %s 로 다시 넣은 좌표 차 %.2f mm', p{1:2}, 1e3 * dx);
api.type_xyz(K, {'36 31 19.96817', '127.303189872', '181.1957'}); s = api.state();
dx = norm(str2double(strsplit(val(K), ',')) - str2double(strsplit(t0, ',')));
check(isempty(s.err) && dx < 5e-4 && contains(x.ed(2).Value, '127° 18'''), '도분초와 도를 섞어 넣어도 읽고 도분초로 맞춤');
api.dms(K); api.flip(K); api.type_xyz(K, strtrim(strsplit(t0, ',')));

% 저장할 파일 고르기
api.set('output.name', 'abc'); api.set('output.res_csv', false); api.save(tmp);
u = jsondecode(fileread(tmp, 'Encoding', 'UTF-8')); ce = load_config(tmp, root);
c1 = findall(api.fig, 'Type', 'uicheckbox', 'Text', 'abc_res.csv'); c2 = findall(api.fig, 'Type', 'uicheckbox', 'Text', 'abc_sol.csv');
check(~u.output.res_csv && ~ce.output.res_csv && ce.output.sol_csv && ~isequal(c1.FontColor, c2.FontColor), '고르지 않은 파일은 설정에 저장되고 회색으로 보임');
api.open('config/sejn_spp_lsq.json');
en = @(q) api.enabled(q);
check(~en('ekf.dynamics') && ~en('freq_mode'), 'LSQ 면 EKF 이동 모델이, SPP 면 주파수가 잠김');
api.set('estimator', 'ekf'); check(en('ekf.dynamics'), 'EKF 를 고르면 EKF 이동 모델이 풀림');
api.set('signals.G', 'C1C, C2W');
check(strcmp(val('signals.G'), 'C1C') && ~any(contains(api.items('signals.G'), ',')), '단일 주파수: 코드 하나짜리만 고를 수 있음');
api.set('motion', 'kinematic'); check(~en('ekf.dynamics') && strcmp(val('ekf.dynamics'), 'pv') && ~en('data.ref_xyz'), '이동 측위면 EKF 는 이동 모델로 고정, 이동국 기준 좌표 칸이 잠김'); api.set('motion', 'static');
api.type_xyz('data.ref_xyz', {'1', '', ''}); api.save(tmp); s = api.state(); e1 = s.err; api.set('data.ref_type', 'mean'); api.save(tmp); s = api.state();
check(~isempty(e1) && isempty(s.err), '쓰다 만 이동국 기준 좌표: 직접 입력이면 오류, 평균 좌표를 고르면 무시 %s', s.err); api.open('config/sejn_spp_lsq.json');
api.set('mode', 'dgnss'); api.set('freq_mode', 'dual');
check(strcmp(val('signals.G'), 'C1C, C2W') && all(contains(api.items('signals.G'), ',')), '이중 주파수: 코드 두 개짜리 조합만 고를 수 있음');
api.open('config/suwn_ppp_static.json'); api.set('systems', 'GE'); api.save(tmp); s = api.state();
ce = load_config(tmp, root);
check(isempty(s.err) && isequal(ce.signals.E(:), {'C1X'; 'C5X'}), 'PPP 에서 Galileo 를 켜면 화면에 보이는 조합이 저장됨 %s', s.err);
api.open('config/sejn_spp_lsq.json');
api.save('config/default.json'); s = api.state();
check(~isempty(s.err), 'default.json 덮어쓰기 거부');
api.set('systems', ''); api.run(); s = api.state();
check(contains(s.err, '시스템') && isempty(s.result), '시스템을 고르지 않으면 실행하지 않고 안내');
api.open('config/sejn_spp_lsq.json');
api.set('data.obs', 'data/none.26o'); api.run(); s = api.state();
check(contains(s.err, 'data/none.26o') && isempty(s.result), '없는 관측 파일이면 실행하지 않고 안내');

% (3) 실행: 화면에서 돌린 해 = 저장한 설정을 main_run 으로 돌린 해
if ~isfile(fullfile(root, u0.data.obs)) || ~isfile(fullfile(root, u0.data.nav))
    fprintf('  [skip] SEJN 관측 파일 없음\n'); return;
end
api.open('config/sejn_spp_lsq.json');
api.set('output.name', 'gui_test');
api.save(tmp);
rm = onCleanup(@() delete(fullfile(root, 'results', 'gui_test*')));
api.run(); s = api.state();
check(isempty(s.err) && ~isempty(s.result), '숨긴 창에서 SPP 실행 %s', s.err);
[~, sol] = evalc('main_run(tmp)');
check(isequaln(s.result.sol, sol) && sum(sol.valid) > 2800, 'GUI 해 = main_run 해 (모든 값 동일, 유효 %d epoch)', sum(sol.valid));
% 비교: 저장한 결과 두 개의 통계표와 그림 (같은 결과끼리면 차이 0)
n0 = numel(findall(api.fig, 'Type', 'uitab')); a0 = s.result.meta.summary.enu_error_m.E.rms;
api.load_b('results/gui_test_meta.json'); q = api.cmp(); s = api.state();
check(isempty(s.err) && n0 == 6 && q.drawn(1) && q.drawn(2) && strcmp(q.data{1, 2}, sprintf('%.4f', a0)) && all(abs(str2double(q.data(3, 2:end))) < 1e-3), ...
    '비교: B 를 불러오면 본 탭에서 바로 비교, 같은 결과면 차이 0 %s', s.err);
e1 = ''; api.view('time', 'diff'); s = api.state(); e1 = [e1 s.err];
yl = arrayfun(@(q) q.YLabel.String, findall(api.fig, 'Type', 'axes'), 'UniformOutput', false); ok = any(strcmp(yl, '\DeltaE [m]'));
api.view('time', 'time'); api.seek(12); a = api.sky(); s = api.state(); e1 = [e1 s.err]; ok = ok && a.n == 2 && numel(findall(api.fig, 'Type', 'polaraxes')) == 2;
u = numel(unique(s.result.res.sat)); api.tab(3); b = findall(api.fig, 'Type', 'bar'); g5 = s.result.res.sat == min(s.result.res.sat) & ~s.result.res.excluded;
ok = ok && numel(b) == 2 && all(arrayfun(@(q) numel(q.YData) == u && abs(q.YData(1) - sqrt(mean(s.result.res.v(g5) .^ 2))) < 1e-3, b));
for q = {'el', 'time'}
    for v = {'전체', 'G05'}, for k = 3:4, api.tab(k); api.view('sat', v{1}); api.view('by', q{1}); s = api.state(); e1 = [e1 s.err]; end, end %#ok<AGROW>
end
check(isempty(e1) && ok, '비교: 위치 차이, 스카이플롯 두 개, 잔차·SNR 겹치기 (위성마다 막대 두 개) %s', e1); api.view('over', 'side');
for q = {'el', 'time'}
    for v = {'전체', 'G05'}, for k = 3:4, api.tab(k); api.view('sat', v{1}); api.view('by', q{1}); s = api.state(); e1 = [e1 s.err]; end, end %#ok<AGROW>
end
ax = findall(api.fig, 'Type', 'axes'); yl = arrayfun(@(q) q.YLabel.String, ax, 'UniformOutput', false); y4 = vertcat(ax(strcmp(yl, 'SNR [dBHz]')).YLim);
check(isempty(e1) && ok && isequal(y4, [20 60; 20 60]), '비교: 잔차·SNR 나란히 (SNR 세로축은 둘 다 20~60) %s', e1);
b = findall(api.fig, 'Type', 'uicheckbox', 'Text', 'VDOP'); b.Value = true; b.ValueChangedFcn(b, []); s = api.state(); e1 = s.err;
ok = strcmp(s.dopc, 'PV') && strcmp(s.plot.dop_lines, 'PHV') && numel(findall(api.fig, 'Type', 'line', 'DisplayName', 'VDOP', '-function', @(q) numel(q.XData) > 1)) == 2;
api.view('scatter', 'side'); api.view('scatter', 'overlay'); s = api.state(); p = findall(api.fig, 'Type', 'axes', '-function', @(q) strcmp(q.YLabel.String, 'N [m]') && strcmp(q.XLabel.String, 'E [m]'));
check(isempty([e1 s.err]) && ok && isscalar(p) && numel(findobj(p, 'Type', 'scatter')) == 2, '비교: 본 화면에서 DOP 고르기, 산점도는 한 그래프에 겹침 %s', [e1 s.err]);
api.view('over', 'overlay'); api.tab(3); api.view('by', 'el'); s = api.state(); r = s.result.res;
l = findall(api.fig, 'Type', 'line', 'DisplayName', 'B GPS 전체'); p = findall(api.fig, 'Type', 'scatter', 'SizeData', 6); e5 = r.el * 180 / pi; q = e5 >= 30 & e5 < 35 & ~r.excluded;
check(abs(l.YData(7) - sqrt(mean(r.v(q) .^ 2))) < 1e-3 && max(arrayfun(@(x) size(unique(x.CData, 'rows'), 1), p)) == 2, '비교, 위성 하나: 시스템 전체의 선 = 직접 계산한 값, 겹치면 색 두 가지 (A·B, 뜨는 중·지는 중은 나누지 않음)');
api.clear_b(); api.swap(); q = api.cmp(); s = api.state(); ok = q.drawn(1) && isempty(q.C) && isempty(s.result) && ~isempty(s.resB) && strcmp(q.names{1}, '(없음)') && isempty(q.part{1}) && ~isempty(q.part{2}); api.set('elev_mask_deg', 30); api.run(); q = api.cmp(); s = api.state();
check(ok && isempty(s.err) && str2double(q.data{1, 9}) < str2double(q.data{2, 9}) && s.result.cfg.elev_mask_deg == 30 && s.resB.cfg.elev_mask_deg == 15, ...
    '비교: A ↔ B 로 결과를 B 로 옮기면 A 는 비고, 마스크를 30° 로 바꿔 실행하면 바로 비교 (N_sat %s < %s) %s', q.data{1, 9}, q.data{2, 9}, s.err);
api.swap(); p = api.cmp(); s = api.state();
check(isempty(s.err) && s.result.cfg.elev_mask_deg == 15 && s.resB.cfg.elev_mask_deg == 30 && isequal(p.data(1, 2:end), q.data(2, 2:end)) && isequal(p.part([2 1]), q.part) && strcmp(p.part{2}{4, 4}, p.data{2, 5}), ...
    'A ↔ B: 두 결과와 성분별 통계가 서로 바뀜 %s', s.err); api.swap();
api.clear_b(); q = api.cmp(); check(isempty(q.data) && isempty(q.C) && q.drawn(1), '비교 끝내기: A 만 다시 보임');
b = findall(api.fig, 'Type', 'uicheckbox', 'Text', 'HDOP'); b.Value = false; b.ValueChangedFcn(b, []); s = api.state();
check(isempty(s.err) && strcmp(s.plot.dop_lines, 'PV') && isempty(findall(api.fig, 'Type', 'line', 'DisplayName', 'HDOP')), '결과 하나: 본 화면의 DOP 선택 = 그래프 설정 %s', s.err); b.Value = true; b.ValueChangedFcn(b, []);
api.view('sat', '전체'); api.view('by', 'el'); api.tab(1); api.set('elev_mask_deg', 15); api.run(); s = api.state();

api.clear(); q = api.cmp(); s = api.state(); e1 = s.err; for k = [1:6 1], api.tab(k); s = api.state(); e1 = [e1 s.err]; end %#ok<AGROW>
api.view('sat', '전체'); api.view('by', 'time'); api.view('by', 'el'); s = api.state(); check(isempty([e1 s.err]) && ~any(q.drawn) && all(strcmp(q.names, '(없음)')), '모두 비우기: 결과와 그림이 없어지고 탭을 눌러도 오류 없음 %s', [e1 s.err]);
api.clear_files(); e1 = [val('data.obs') val('data.nav')]; api.run(); s = api.state(); check(isempty(e1) && ~isempty(s.err) && ~isempty(val('data.ref_xyz')), '파일 모두 비우기: 입력 파일 칸만 비고, 실행하면 안내 (%s)', s.err);
api.open('config/sejn_spp_lsq.json'); api.set('output.name', 'gui_test'); api.run(); s = api.state();
% 진행 표시와 중지. 타이머가 그 단계의 40 % 에서 버튼을 누른다 (사용자가 누르는 것과 같은 경로)
s0 = s.result; f0 = dir(fullfile(root, 'results', 'gui_test*')); api.set('elev_mask_deg', 30);
for q = {'이동국 관측 파일 읽기', '측위'}
    at = press_at(api, q{1}, @() api.press()); api.run(); a = at(); s = api.state(); j = api.job(); f1 = dir(fullfile(root, 'results', 'gui_test*'));
    check(isempty(s.err) && ~isempty(a) && a.dt < 2 && strcmp(a.button, '중지') && ~j.on && strcmp(j.button, '실행') && isequaln(s.result, s0) && isequal([f1.datenum], [f0.datenum]), ...
        '중지 (%s): 누른 뒤 %.1f초 안에 멈춤, 보던 결과와 결과 파일은 그대로 %s', a.text, a.dt, s.err);
end
at = press_at(api, '측위', @() cellfun(@(q) q(), {@() api.tab(3), @() api.view('sat', 'G05'), @() api.swap(), @() api.set('elev_mask_deg', 50)})); api.run(); a = at(); s = api.state();
check(isempty(s.err) && ~isempty(a) && s.result.cfg.elev_mask_deg == 30 && isequaln(s.resB, s0), '측위 중에 탭, 위성, A ↔ B, 설정을 바꿔도 누른 시점의 설정으로 끝나 A 에 들어감 %s', s.err);
api.clear_b(); api.view('sat', '전체'); api.set('elev_mask_deg', 15); api.run(); s = api.state(); check(isequaln(s.result.sol, s0.sol) && isequaln(s.result.res, s0.res), '중지한 뒤 다시 실행하면 처음과 완전히 같은 해');
a2 = gnss_gui('config/sejn_spp_lsq.json', 'off'); a2.set('output.name', 'gui_test_c'); press_at(a2, '측위', @() close(a2.fig)); a2.run();
check(~isvalid(a2.fig) && isempty(dir(fullfile(root, 'results', 'gui_test_c*'))) && isempty(timerfindall), '측위 중에 창을 닫으면 멈추고 닫힘');
% 저장한 결과 불러오기 = 방금 측위한 결과 (CSV 자릿수 안에서)
s0 = s.result; t0 = tic; api.load('results/gui_test_sol.csv'); s = api.state(); t0 = toc(t0);
rr = @(f) max(abs(s.result.res.(f) - s0.res.(f)));
check(isempty(s.err) && max(abs(s.result.sol.x(:) - s0.sol.x(:))) < 1e-4 && isequal(s.result.sol.ns, s0.sol.ns) && ...
    isequal(s.result.res.sat(:), s0.res.sat(:)) && isequal(s.result.res.epoch(:), s0.res.epoch(:)) && rr('v') < 1e-4 && rr('az') < 1e-5 && rr('snr') < 1e-3 && ...
    ~isempty(findall(api.fig, 'Type', 'polaraxes')), '저장한 결과 불러오기: 해·잔차가 같고 그래프까지 %.1f초 %s', t0, s.err);
f = fullfile(root, 'results', 'gui_test_res.csv'); q = regexp(fileread(f), '\n', 'split');
fid = fopen(f, 'w'); fprintf(fid, '%s\n', q{1:end - 101}); fclose(fid);
api.load('results/gui_test_meta.json'); s = api.state(); e1 = s.err; delete(f); api.load('results/gui_test_meta.json'); s = api.state();
check(contains(e1, '다른 실행') && contains(s.err, 'gui_test_res.csv'), '섞인 파일과 빠진 파일은 오류로 안내');
delete(fullfile(root, 'results', 'gui_test*'));
api.set('output.sol_csv', false); api.set('output.res_csv', false); api.set('output.meta_json', false); api.set('output.rtklib_pos', true);
api.run(); s = api.state(); f = dir(fullfile(root, 'results', 'gui_test*'));
check(isempty(s.err) && isequal({f.name}, {'gui_test.pos'}), '고른 파일(.pos)만 만들어짐 %s', s.err);
api.set('output.rtklib_pos', false); delete(fullfile(root, 'results', 'gui_test*'));
api.run(); s = api.state();
check(isempty(s.err) && isempty(dir(fullfile(root, 'results', 'gui_test*'))), '파일을 하나도 고르지 않아도 화면 결과는 나옴 %s', s.err);
api.tab(3); ax = findall(api.fig, 'Type', 'axes');
yl = arrayfun(@(q) q.YLabel.String, ax, 'UniformOutput', false);
xl = findobj(ax(strcmp(yl, 'DOP')), 'Type', 'line', 'DisplayName', 'PDOP');
check(all(ismember({'E [m]', 'N [m]', 'U [m]', 'N_{sat}', 'DOP'}, yl)) && isequaln(xl.YData(:), s.result.sol.dop(:, 2)) && ...
    all(strcmp({ax.Box}, 'on')), '시계열 그림: E, N, U, N_sat, DOP 다섯 칸, PDOP 선 = 계산한 PDOP');
r = s.result.res; b = findall(ax(strcmp(yl, '코드 RMS [m]')), 'Type', 'bar'); g5 = r.sat == min(r.sat);
check(numel(findall(api.fig, 'Type', 'polaraxes')) == 1 && any(strcmp(yl, '코드 잔차 [m]')) && ...
    abs(b(end).YData(1) - sqrt(mean(r.v(g5 & ~r.excluded) .^ 2))) < 1e-12, '산점도·잔차·스카이플롯이 그려짐, 위성별 RMS = 직접 계산한 값');

% 위성 하나의 잔차, 스카이플롯의 시각 이동과 재생
g5 = r.sat == sat_id('G', 5) & ~r.excluded; pick = @(t) findobj(findall(api.fig, 'Type', 'axes'), 'flat', '-function', @(q) strcmp(q.YLabel.String, t));
api.view('sat', 'G05'); s2 = api.state(); l = findobj(pick('코드 잔차 [m]'), 'Type', 'line', 'Marker', '.');
xy = sortrows([[l.XData]', [l.YData]']); up = l(strcmp({l.DisplayName}, '뜨는 중'));
[~, top] = max(r.el(g5)); e5 = r.el(g5) * 180 / pi;
check(isempty(s2.err) && max(abs(xy - sortrows([e5, r.v(g5)])), [], 'all') < 1e-9 && abs(numel(up.XData) - top) <= 1, ...
    'G05 를 고르면 G05 의 잔차 %d개만, 가로축은 고도각, 뜨는 중 %d개 = 최고 고도각까지', sum(g5), numel(up.XData));
b = findobj(pick('코드 RMS [m]'), 'Type', 'bar'); q = e5 >= 30 & e5 < 35; v5 = r.v(g5);
check(abs(b.YData(7) - sqrt(mean(v5(q) .^ 2))) < 1e-12, '고도각 30~35° 구간 RMS = 직접 계산한 값');
tt = (s.result.sol.tow - s.result.sol.tow(1)) / 3600;
api.view('by', 'time'); s2 = api.state(); l = findobj(pick('코드 잔차 [m]'), 'Type', 'line', 'Marker', '.');
check(isempty(s2.err) && isequal(l.YData(:), r.v(g5)) && max(abs(l.XData(:) - tt(r.epoch(g5)))) < 1e-9 && isscalar(pick('고도각 [°]')), '가로축을 시간으로 바꾸면 시계열과 고도각');
api.tab(4); l = findobj(pick('SNR [dBHz]'), 'Type', 'line', 'Marker', '.'); k5 = r.sat == sat_id('G', 5);
check(isequal(l.YData(:), r.snr(k5)) && all(r.snr > 15 & r.snr < 65), 'SNR 탭도 같은 위성·가로축, SNR %.0f~%.0f dBHz', min(r.snr), max(r.snr)); api.tab(3);
api.view('sat', '전체'); s2 = api.state(); l = findobj(pick('코드 잔차 [m]'), 'Type', 'scatter');
check(isempty(s2.err) && max(abs(l.XData(:) - tt(r.epoch(~r.excluded)))) < 1e-9, '전체도 가로축을 시간으로 볼 수 있음'); api.view('by', 'el');
% 그리는 중에 다른 버튼이 눌려도 오류가 없다 (잠금이 없으면 MATLAB 이 꺼진 적이 있음)
b = findall(api.fig, 'Type', 'uibutton', 'Tooltip', '다음 위성'); b = b(1); er = {};
tm = timer('ExecutionMode', 'fixedSpacing', 'Period', 0.05, 'TimerFcn', @(~, ~) b.ButtonPushedFcn(b, [])); start(tm);
for k = 1:12, b.ButtonPushedFcn(b, []); q = api.state(); er{end + 1} = q.err; drawnow; end %#ok<SAGROW>
stop(tm); delete(tm); check(all(cellfun(@isempty, er)), '다음 위성을 겹쳐 눌러도 오류 없음 %s', strjoin(unique(er), ' '));
api.view('sat', '전체');
api.seek(12); a = api.sky(); i0 = find(s.result.sol.tow - s.result.sol.tow(1) == 12 * 3600);
on = a.sk.sat(strcmp(arrayfun(@(q) char(q.Visible), a.sk.txt, 'UniformOutput', false), 'on'));
check(a.i == i0 && isequal(sort(on), sort(r.sat(r.epoch == i0))), '스카이플롯 12시: 표시한 위성 %d개 = 그 epoch 의 위성', numel(on));
api.view('trail', 'recent'); s2 = api.state(); a = api.sky(); check(isempty(s2.err) && a.i == i0 && numel(a.sk.trail(1).RData) == 121, '자취 1시간 = 30초 간격 121점'); api.view('trail', 'all');
api.play(); pause(2); a = api.sky(); api.play(); b = api.sky(); pause(0.5); d = api.sky();
check(a.playing && a.i > i0 + 40 && ~b.playing && d.i == b.i && isempty(timerfindall), '재생: 2초에 %d epoch (30분/초면 약 120), 정지하면 멈춤', a.i - i0);

% 그래프 설정: 측위를 다시 하지 않고 그림만 바뀌며 설정 파일에 저장된다
api.view('sat', 'G05'); api.view('by', 'el'); api.tab(3); lim = @(n) get(findall(api.fig, 'Type', 'axes', '-function', @(q) strcmp(q.YLabel.String, n)), 'YLim');
a = [lim('코드 잔차 [m]') lim('코드 RMS [m]')]; api.tab(4); a = [a lim('SNR [dBHz]') lim('평균 SNR [dBHz]')];
check(isequal(a, [-3 3 0 1.5 20 60 20 60]), '잔차·SNR 의 기본 세로축은 위성과 관계없이 고정');
api.tab(3); api.plot_set('res_code', {'-0.1', '0.1'}); v5 = r.v(g5); q = findall(api.fig, 'Type', 'text', '-function', @(q) any(contains(string(q.String), '세로축 범위 밖')));
check(any(contains(string({q.String}), sprintf('%d개', sum(abs(v5) > 0.1)))), '범위 밖 잔차의 개수를 그림에 적음');
api.plot_set('res_code', {'', ''}); a = lim('코드 잔차 [m]'); check(max(abs(a)) < 3, '빈 칸이면 자동 범위'); api.plot_set('res_code', {'-3', '3'}); api.view('sat', '전체');
api.plot_open(); lim = @(n) get(findall(api.fig, 'Type', 'axes', '-function', @(q) strcmp(q.YLabel.String, n)), 'YLim');
api.plot_set('nsat', {'4', '14'}); api.plot_set('dop', {'', '5'}); s2 = api.state();
check(isempty(s2.err) && isequal(lim('N_{sat}'), [4 14]) && isequal(lim('DOP'), [0 5]) && isequaln(s2.result.sol, s.result.sol), ...
    '그래프 설정: N_sat 4~14, DOP 최대만 5 (최소는 자동), 해는 그대로 %s', s2.err);
api.plot_set('nsat', {'9', '3'}); s2 = api.state(); e1 = s2.err; api.plot_set('nsat', {'a', ''}); s2 = api.state();
check(~isempty(e1) && ~isempty(s2.err) && isequal(lim('N_{sat}'), [4 14]), '최소 > 최대, 숫자가 아닌 값은 오류로 안내하고 그림을 유지');
api.plot_set('nsat', {'4', '14'}); api.save(tmp); s2 = api.state();
api.open('config/sejn_spp_lsq.json'); s3 = api.state(); api.open(tmp); s4 = api.state();
check(isempty(s2.err) && isempty(s3.plot.nsat) && isequal(s4.plot.nsat, [4 14]) && isequaln(s4.plot.dop, [NaN 5]), '그래프 설정이 설정 파일에 저장되고 다시 열림 %s', s2.err);

% DGNSS: 기준국 칸, 옵션, 해 = main_run, 입력 실수 안내
api.open('config/sejn_spp_lsq.json'); vis = @(t) any(arrayfun(@(q) strcmp(q.Text, t) && logical(q.Visible), findall([api.fig api.dlg], 'Type', 'uilabel')));
a = [vis('기준국 관측 파일') vis('기준국 좌표') vis('기준국 시간차 [s]') vis('이동국 관측 파일') vis('이동국 기준 좌표')]; i1 = api.items('signals.G');
api.set('mode', 'dgnss'); b = [vis('기준국 관측 파일') vis('기준국 좌표') vis('기준국 시간차 [s]') vis('이동국 관측 파일')]; i2 = api.items('signals.G');
check(isequal(a, [false false false true true]) && all(b) && isequal(i1(:)', {'C1C'}) && all(ismember({'C1C', 'C2W', 'C2X', 'C5X'}, i2)), '기준국 칸과 옵션은 DGNSS 에서만 보이고, L2·L5 단일 코드도 DGNSS 에서만 고를 수 있음');
api.run(); s = api.state(); e1 = s.err; api.set('signals.G', 'C5X'); api.set('mode', 'spp');
check(contains(e1, '기준국 관측 파일') && strcmp(val('signals.G'), 'C1C'), '기준국을 넣지 않으면 실행하지 않고 안내, SPP 로 돌아오면 L1 코드로 바뀜');
api.type_xyz('data.base_xyz', {'-3110081', '', ''}); api.save(tmp); s = api.state(); e1 = s.err; api.set('mode', 'dgnss'); api.save(tmp); s = api.state();
check(isempty(e1) && contains(s.err, '기준국 좌표'), '쓰다 만 기준국 좌표: SPP 에서는 무시, DGNSS 에서는 오류로 안내');
f = 'config/sejn_cnju_dgnss_lsq.json'; c = load_config(f, root);
if all(cellfun(@(q) isfile(fullfile(root, q)), {c.data.obs, c.data.base_obs, c.data.nav}))
    api.open(f); a = [en('dgnss.iono') en('dgnss.iono_auto_km')]; api.set('dgnss.iono', 'none'); b = [en('dgnss.iono') en('dgnss.iono_auto_km')]; api.set('freq_mode', 'dual');
    check(isequal([a b en('dgnss.iono')], [true true true false false]), 'DGNSS 전리층: 자동일 때만 기준 거리가, 이중 주파수면 둘 다 잠김');
    i1 = api.items('dgnss.iono'); v1 = val('dgnss.iono'); api.set('freq_mode', 'single'); i2 = api.items('dgnss.iono');
    check(all(strcmp(i1, '무전리층 조합으로 소거')) && strcmp(v1, 'none') && strcmp(val('dgnss.iono'), 'none') && isequal(i2(:)', F(strcmp({F.key}, 'dgnss.iono')).items), '이중 주파수면 잠긴 전리층 칸에 이유를 적고, 고른 값과 원래 목록은 그대로');
    % 기준국 파일·좌표를 넣는 즉시 (실행 전) 헤더의 근사 좌표와 견준다: 본 창 요약과 설정 창
    api.open(f); t = findall(api.fig, 'Type', 'uihtml'); w = @() contains(t.HTMLSource, '근사 좌표와'); lb = @(p) any(contains(string(get(findall(api.dlg, 'Type', 'uilabel'), 'Text')), p));
    a = [w() lb('[알림]') lb('기준국 좌표 확인')]; api.type_xyz('data.base_xyz', compose('%.4f', c.data.ref_xyz(:)')); b = [w() lb('[알림]') contains(t.HTMLSource, '18.3 km')];
    api.type_xyz('data.base_xyz', {'-3110081', '', ''}); z = w(); s = api.state();
    check(isequal(a, [false false true]) && all(b) && ~z, '기준국 좌표를 잘못 넣으면 바로 알리고, 쓰다 만 좌표에서는 알리지 않음');
    api.open(f); api.set('data.base_obs', strjoin(cellstr(c.data.obs), '; ')); a = w(); api.set('mode', 'spp'); b = w(); api.set('mode', 'dgnss'); api.set('data.base_obs', 'no_such_file.rnx'); z = w();
    check(a && ~b && ~z, '기준국 파일을 잘못 고르면 바로 알리고, SPP 이거나 파일이 없으면 알리지 않음');
    if isfile(fullfile(root, 'data/raw/daily/PUSN00KOR_R_20263350000_01D_30S_MO.rnx'))
        api.open(f); api.set('data.base_obs', [strjoin(cellstr(c.data.base_obs), '; ') '; data/raw/daily/PUSN00KOR_R_20263350000_01D_30S_MO.rnx']); check(w(), '여러 파일 중 하나만 다른 관측소여도 알림');
    end
    x = tempname; q = fopen(x, 'w'); fprintf(q, '%-60s%s\n%-60s%s\n', '     3.04           OBSERVATION DATA    M', 'RINEX VERSION / TYPE', '', 'END OF HEADER'); fclose(q);
    api.open(f); api.set('data.base_obs', x); check(~w() && lb('근사 좌표가 없어'), '헤더에 근사 좌표가 없으면 확인할 수 없다고 적음'); delete(x);
    api.open(f); api.set('output.name', 'gui_test'); api.save(tmp); [~, sol] = evalc('main_run(tmp)'); api.run(); s = api.state(); R = s.result;
    check(isempty(s.err) && isequaln(R.sol, sol) && sum(sol.valid) > 2800 && all(sol.q(sol.valid) == 4), 'DGNSS: GUI 해 = main_run 해 (수평 RMS %.3f m) %s', R.meta.summary.enu_error_m.H.rms, s.err);
    B = R.meta.base; d = norm(c.data.ref_xyz - c.data.base_xyz); api.load('results/gui_test_meta.json'); s = api.state();
    check(abs(B.baseline_m - d) < 1 && isempty(B.note) && any(contains(s.result.lines, sprintf('기선 %.1f km', d / 1e3))) && isequal(s.result.sol.ns, sol.ns), '요약에 기선 %.1f km, 저장한 DGNSS 결과를 불러와도 같음 %s', d / 1e3, s.err);
    % 기준국 좌표를 이동국 좌표로 잘못 넣음 → 출처 표시가 지워지고 안내가 나온다. 시각이 겹치지 않는 기준국 → 해 없음과 안내
    api.set('data.base_xyz', strjoin(compose('%.4f', c.data.ref_xyz(:)'), ', ')); api.save(tmp); u = jsondecode(fileread(tmp, 'Encoding', 'UTF-8')); api.run(); s = api.state();
    check(isempty(s.err) && isempty(u.data.base_label) && contains(s.result.meta.base.note, '18.3 km') && any(contains(s.result.lines, '근사 좌표와')), '기준국 좌표가 파일 헤더와 다르면 안내 %s', s.err);
    f = 'data/raw/daily/DAE200KOR_R_20263360000_01D_30S_MO.rnx';
    if isfile(fullfile(root, f))
        w0 = warning('off', 'run_positioning:signal'); api.open('config/sejn_cnju_dgnss_lsq.json'); api.set('output.name', 'gui_test'); api.set('data.base_obs', f); api.run(); s = api.state(); warning(w0);
        check(isempty(s.err) && ~any(s.result.sol.valid) && contains(s.result.meta.base.note, '날짜'), '날짜가 다른 기준국 파일: 해 없음, 이유를 안내 %s', s.err);
    end
    % 오차의 기준 = 왼쪽에 입력한 좌표 (불러온 결과도). CNJU 결과를 SEJN 좌표로 보면 18.3 km, 좌표를 고치면 바로 다시 계산
    api.clear(); api.open('config/sejn_cnju_dgnss_lsq.json'); api.set('output.name', 'gui_test'); api.run(); s = api.state(); q = api.cmp(); e0 = str2double(q.part{1}{4, 4}); x0 = s.result.sol.x;
    api.open('config/sejn_spp_lsq.json'); api.clear(); api.load('results/gui_test_meta.json'); api.load_b('results/gui_test_meta.json'); s = api.state(); q = api.cmp();
    e = vecnorm((x0(s.result.sol.valid, :) - [-3110081.5330 4082094.0980 3775023.5950]), 2, 2);
    check(isempty(s.err) && abs(str2double(q.data{1, 6}) - sqrt(mean(e .^ 2))) < 0.1 && contains(q.far, '18.3 km') && contains(q.names{1}, 'SEJN → CNJU') && any(contains(q.lines{1}, '-3110081.533')), ...
        '불러온 결과도 입력한 이동국 기준 좌표에서 뺀 오차: 3D RMS %s m, 안내 "%s" %s', q.data{1, 6}, q.far, s.err);
    api.type_xyz('data.ref_xyz', compose('%.4f', c.data.ref_xyz(:)')); s = api.state(); q = api.cmp(); b = str2double(q.part{1}{4, 4}); u0 = str2double(q.part{1}{3, 4});
    check(isempty(s.err) && abs(b - e0) < 2e-4 && ~contains(q.far, '확인해'), '이동국 기준 좌표를 고치면 바로 다시 계산해 %.4f m, 확인 안내도 사라짐 %s', b, s.err);
    api.type_xyz('data.ref_xyz', {'', '', ''}); s = api.state(); q = api.cmp();
    v = s.result.sol.valid; e = enu_errors(s.result.sol, mean(x0(v, :), 1)); e = sprintf('%.4f', sqrt(mean(e(v, 3) .^ 2)));      % 높이로 확인한다: 이 자료는 수평 치우침이 작아 수평 RMS 로는 두 기준을 구분할 수 없다
    check(isempty(s.err) && strcmp(q.part{1}{3, 4}, e) && abs(str2double(e) - u0) > 5e-3 && contains(q.far, '입력한 이동국 기준 좌표가 없어'), '이동국 기준 좌표를 비우면 측위해의 평균 좌표를 쓰고 알림 (높이 RMS %.4f → %s m) %s', u0, e, s.err);
    % 평균 좌표: 설정 창에서 확인을 눌러야 적용된다. 두 결과면 A 의 평균을 둘 다에 쓴다. 실행한 결과 파일의 통계도 화면과 같다
    api.type_xyz('data.ref_xyz', compose('%.4f', c.data.ref_xyz(:)')); api.options(); api.set('data.ref_type', 'mean'); q = api.cmp(); a = str2double(q.part{1}{3, 4}); lk = en('data.ref_xyz'); api.accept(); q = api.cmp(); s = api.state();
    check(isempty(s.err) && abs(a - u0) < 2e-4 && ~lk && strcmp(q.part{1}{3, 4}, e) && strcmp(q.part{2}{3, 4}, e) && contains(q.far, 'A 의 측위해의 평균'), '평균 좌표를 고르면 좌표 칸이 잠기고, 확인을 누른 뒤에 바뀜 %s', s.err);
    api.load_b('results/sejn_spp_lsq_meta.json'); q = api.cmp(); s = api.state();
    if isempty(s.err), check(contains(q.far, 'A 0.000 m, B 18.3 km') && contains(q.far, '확인해'), '평균 좌표로 비교: 다른 관측소의 결과 B 는 멀리 떨어진 것으로 보임'); end
    api.clear(); api.open('config/sejn_cnju_dgnss_lsq.json'); api.set('output.name', 'gui_test'); api.set('data.ref_type', 'mean'); api.run(); s = api.state();
    check(isempty(s.err) && strcmp(s.result.meta.reference.source, 'solution_mean') && strcmp(sprintf('%.4f', s.result.meta.summary.enu_error_m.U.rms), e), '평균 좌표로 실행: 저장한 통계 = 화면의 통계 %s', s.err);
    % 이동 측위: 이동국 기준 좌표 칸이 잠기고 정확도 대신 궤적과 위치 변화만 보인다. 해는 LSQ 라 그대로다
    api.set('motion', 'kinematic'); a = [en('data.ref_type') en('data.ref_xyz') en('data.base_xyz') en('ekf.dynamics')]; api.run(); s = api.state(); q = api.cmp(); m = s.result.meta;
    ax = findall(api.fig, 'Type', 'axes', '-function', @(z) strcmp(z.XLabel.String, 'E [m]') && strcmp(z.YLabel.String, 'N [m]')); z = findall(ax, 'Type', 'scatter', '-function', @(z) numel(z.XData) > 1);
    check(isempty(s.err) && isequal(a, [false false true false]) && isequaln(s.result.sol.x, x0) && isnan(m.summary.enu_error_m.H.rms) && strcmp(m.reference.source, 'first_position') && ...
        strcmp(q.part{1}{4, 4}, '–') && ~contains(q.names{1}, 'RMS') && any(contains(q.lines{1}, '정확도를 계산하지 않음')) && isscalar(z), '이동 측위: 이동국 기준 좌표가 잠기고 정확도 칸은 비며 궤적을 그림 %s', s.err);
    api.load_b('results/gui_test_meta.json'); api.view('time', 'diff'); s = api.state(); a = s.err; api.view('time', 'time'); q = api.cmp(); s = api.state();
    check(isempty([a s.err]) && strcmp(q.data{1, 5}, '–') && strcmp(q.data{1, 8}, '100.0'), '이동 측위 결과를 불러와 비교: 정확도 칸은 비고 유효 해, 위성 수, DOP 는 그대로 %s', [a s.err]);
    api.clear(); delete(fullfile(root, 'results', 'gui_test*'));
else
    fprintf('  [skip] SEJN-CNJU 관측 파일 없음\n');
end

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
    api.open(f{k}); api.set('output.name', 'gui_test');
    if k == 1                                          % RTK 측위 중지: 결과 파일이 생기지 않고 보던 결과가 남는다
        s = api.state(); s0 = s.result; at = press_at(api, '측위', @() api.press()); api.run(); a = at(); s = api.state(); j = api.job();
        check(isempty(s.err) && ~isempty(a) && a.dt < 2 && a.n > 0 && contains(a.text, 'epoch') && ~j.on && isequaln(s.result, s0) && isempty(dir(fullfile(root, 'results', 'gui_test*'))), ...
            'RTK 중지 (%s): 누른 뒤 %.1f초 안에 멈춤, 결과 파일 없음 %s', a.text, a.dt, s.err);
    end
    api.run(); api.tab(3); s = api.state();
    ax = findall(api.fig, 'Type', 'axes'); yl = arrayfun(@(q) q.YLabel.String, ax, 'UniformOutput', false);
    n = numel(dir(fullfile(root, 'results', 'gui_test*')));
    check(isempty(s.err) && n >= 3 && all(ismember({'코드 잔차 [m]', '위상 잔차 [mm]'}, yl)), ...
        '%s: 실행, 파일 %d개 저장, 그래프 (코드·위상 잔차 따로) %s', upper(c.mode), n, s.err);
    delete(fullfile(root, 'results', 'gui_test*'));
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
