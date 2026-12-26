function test_gui_ppp()
% TEST_GUI_PPP  GUI 의 PPP: 입력 파일 칸, 설정 항목과 잠금, 저장, 코드 편향 자동, 측위 중지, 편향 파일 없는 측위
%   (해의 정확도와 RTKLIB 비교는 test_ppp 에서 본다)
fprintf('test_gui_ppp\n');
root = fileparts(fileparts(mfilename('fullpath')));
f = 'config/suwn_ppp_static.json';
api = gnss_gui(f, 'off'); done = onCleanup(@() delete([api.dlg, api.pdlg, api.fig]));
tmp = [tempname '.json']; d1 = onCleanup(@() delete_if(tmp));
lab = {'기준국 관측 파일', '정밀궤도 SP3', '정밀시계 CLK', '코드 편향 BIA', '안테나 모델'};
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

% 코드 편향: 자동이면 파일이 있을 때만 보정. 예전 설정의 참/거짓도 읽는다
api.open(f); a = html(); api.set('data.bia', ''); b = html(); api.save(tmp); s = api.state(); e1 = s.err; api.set('ppp.osb', 'on'); api.save(tmp); s = api.state();
w = jsondecode(fileread(fullfile(root, f), 'Encoding', 'UTF-8')); o = cell(1, 2);
for k = 1:2, w.ppp.osb = k == 1; write_text(tmp, jsonencode(w)); q = load_config(tmp, root); o{k} = q.ppp.osb; end
check(contains(a, '자동 → 보정<') && contains(b, '파일 없음') && isempty(e1) && contains(s.err, '코드 편향') && isequal(o, {'on', 'off'}), ...
    '코드 편향 자동: 파일이 없어도 설정이 유효, 사용으로 고르면 파일이 없을 때 안내');
q = load_config(f, root); q.data.antex = 'no.atx'; q.data.bia = 'no.BIA'; a = fails(@() check_inputs(q)); q.ppp.osb = 'off'; q.ppp.sat_ant = false; q.ppp.ant_corr = 'none';
b = isfile(fullfile(root, q.data.obs)) && fails(@() check_inputs(q)); q.data.clk = {'a.CLK', 'b.CLK'}; c = fails(@() check_inputs(q));
check(a && ~b && c, '끈 보정의 파일은 확인하지 않음, 정밀시계는 파일 하나만');

% 설정 차이: 함께 쓰는 사이클 슬립 항목은 PPP 끼리도 비교하고, 정밀 제품은 PPP 끼리만
F = gui_fields(); d0 = load_config('', root); p = load_config(f, root); q = p; q.rtk.slip_method = 'lli'; q.data.bia = ''; q.rtk.ar_ratio = 2;
T = cfg_diff(p, q, d0, F); V = cfg_diff(load_config('config/sejn_spp_lsq.json', root), p, d0, F);
check(isequal(sort(T(:, 1)), sort({'슬립 검출 알고리즘'; '코드 편향 BIA'})) && ~any(ismember(V(:, 1), lab(2:4))), '설정 차이: 슬립 검출과 코드 편향 파일만');

% 실행: 중지, 코드 편향 파일 없는 측위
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
check(isempty(s.err) && mean(r.sol.valid) > 0.99 && norm(e) < 0.02 && numel(r.meta.notes) == 1 && contains(r.meta.notes{1}, '코드 편향') && any(contains(z, '코드 편향 파일이 없어')), ...
    '코드 편향 파일 없이 측위: 24시간 뒤 3D 오차 %.1f mm, 알림이 결과와 화면에 남음 %s', 1e3 * norm(e), s.err);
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
