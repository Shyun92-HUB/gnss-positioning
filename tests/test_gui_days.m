function test_gui_days()
% TEST_GUI_DAYS  여러 날의 결과: 방송궤도력 여러 개, 시간축의 원점과 날짜, 분석 구간의 날짜, 날짜가 다른 A·B 비교
root = setup_paths();
% 날짜 읽기와 원점 맞추기
[w, t] = date_parse('2026-12-06'); [w2, t2] = date_parse('2026-12-05'); bad = cellfun(@date_parse, {'2026-02-30', '2026-13-01', '12-01', ''});
check(t == 0 && w == w2 + 1 && t2 == 518400 && all(isnan(bad)) && strcmp(date_text([w2 t2], 90000), '2026-12-06'), '날짜: 주가 바뀌는 날과 없는 날짜');
z = @(d, a, b) struct('week', w2 * ones(2, 1), 'tow', 86400 * d + [a; b]);      % d 일째 a~b 초
[D, c1] = align_days({z(1, 0, 200000), z(2, 0, 86370)}); [E, c2] = align_days({z(3, 0, 86370), z(1, 100, 5000)}); [~, c3] = align_days({z(1, 0, 100), z(1, 5000, 9000)}); [H, c4] = align_days({[], z(2, 0, 9)});
check(c1 && isequal(D, [w2 86400]) && ~c2 && isequal(E, [w2 86400]) && ~c3 && c4 && isequal(H, [w2 172800]), '원점은 이른 쪽의 첫날, 시간대가 겹치는지 (같은 날이라도 오전과 오후면 겹치지 않음)');
% 눈금: 그날의 시각, 자정에 날짜. 하루 안이면 손대지 않는다
f = figure('Visible', 'off'); d1 = onCleanup(@() close(f)); a = axes(f); in = struct('xlabel', 't', 'tlim', [22 25.5], 'days', {{'12-01', '12-02', '12-03'}}); time_axis(a, in); L = findall(a, 'Type', 'constantline');
ok = isequal(a.XTickLabel', {'22', '23', '12-02', '1'}) && isscalar(L) && L.Value == 24; cla(a, 'reset'); in.tlim = [1 5]; time_axis(a, in); ok = ok && isempty(findall(a, 'Type', 'constantline'));
cla(a, 'reset'); in.tlim = [0 24 * 9]; in.days = compose('12-%02d', 1:10); time_axis(a, in); check(ok && strcmp(a.XTickLabel{2}, '12-03') && numel(a.XTick) < 9, '가로축: 자정을 넘으면 그날의 시각, 자정에는 날짜, 여러 날이면 날짜만');

p = 'data/raw/daily/'; ob = {[p 'DAE200KOR_R_20263350000_01D_30S_MO.rnx'], [p 'DAE200KOR_R_20263360000_01D_30S_MO.rnx']}; nv = {[p 'BRDC00IGS_R_20263350000_01D_MN.rnx'], [p 'BRDC00IGS_R_20263360000_01D_MN.rnx']};
if ~all(cellfun(@(q) isfile(fullfile(root, q)), [ob nv])), fprintf('  [skip] DAE2 이틀치 파일 없음\n'); return; end
% 방송궤도력 두 개: 하루씩 읽은 레코드를 모두 담고, Klobuchar 계수는 그날의 것
o = struct('systems', 'GER'); P = cellfun(@(q) read_rinex_nav(fullfile(root, q), o), nv, 'UniformOutput', false); N = read_rinex_nav(fullfile(root, nv), o);
k = @(e) [e.sat e.week e.toe e.iode e.src e.toc_week e.toc_tow]; u = unique([k(P{1}.eph); k(P{2}.eph)], 'rows');
M = N; M.ion_tab(2, :) = 1:8; [a1, b1] = iono_coef(M, struct('week', N.ion_day(1, 1), 'tow', N.ion_day(1, 2) + 86399)); [a2, b2] = iono_coef(M, struct('week', N.ion_day(2, 1), 'tow', N.ion_day(2, 2)));
check(size(N.eph.sat, 1) == size(u, 1) && isequal(unique(k(N.eph), 'rows'), u) && numel(N.geph.sat) >= max(numel(P{1}.geph.sat), numel(P{2}.geph.sat)) && isequal([a1 b1], N.ion_tab(1, :)) && isequal([a2 b2], 1:8) && diff(N.ion_day * [604800; 1]) == 86400, ...
    '방송궤도력 두 파일: 궤도력 %d 개, 전리층 계수는 그날 파일의 값', size(u, 1));

% 이틀 측위와 하루씩 측위
rm = onCleanup(@() delete(fullfile(root, 'results', 'gui_days*'))); base = jsondecode(fileread(fullfile(root, 'config', 'suwn_spp_lsq.json'), 'Encoding', 'UTF-8'));
base.data = struct('obs', '', 'nav', ''); nm = {'gui_days12', 'gui_days1', 'gui_days2'}; io = {1:2, 1, 2}; R = cell(1, 3);
for j = 1:3
    c = base; c.data.obs = ob(io{j}); c.data.nav = nv(io{j}); if j > 1, c.data.obs = ob{io{j}}; c.data.nav = nv{io{j}}; end, c.output.name = nm{j};
    g = [tempname '.json']; fid = fopen(g, 'w'); fwrite(fid, unicode2native(jsonencode(c), 'UTF-8')); fclose(fid); d2 = onCleanup(@() delete(g)); R{j} = main_run(g); clear d2;
end
api = gnss_gui('config/default.json', 'off'); d3 = onCleanup(@() delete([api.dlg api.pdlg api.fig])); f1 = @(j) ['results/' nm{j} '_meta.json'];
api.load(f1(1)); s = api.state(); r = s.result.sol; n1 = sum(day_seconds(r) < 86400); q = api.cmp(); u = read_sol_csv(fullfile(root, 'results', 'gui_days1_sol.csv')); x = r.x(1:n1, :); e = max(vecnorm(x(20:end, :) - u.x(20:end, :), 2, 2));
check(isempty(s.err) && numel(r.tow) == 5760 && n1 == 2880 && isequal(q.range_day, {'2026-12-01', '2026-12-02'}) && isequal(q.range, {'00:00:00', '23:59:30'}) && e < 1e-3, '이틀 자료: 5760 epoch, 첫날의 해는 하루만 처리한 것과 같음 (최대 차이 %.1e m) %s', e, s.err);
ax = @() e_axis(api); a = ax(); check(isequal(a.XLim, [0 5759 / 120]) && isequal(tk(api), {'12-01', '6', '12', '18', '12-02', '6', '12', '18'}) && strcmp(xl(api), 'GPST 시각 [h] (2026-12-01 ~ 12-02)') && isequal(lab(a), 24) && isequal(a.XTick, 0:6:42), '이틀의 가로축: %s', xl(api));
% 둘째 날만, 자정을 걸친 구간
api.range('01:00:00', '05:00:00', '2026-12-02', '2026-12-02'); s = api.state(); a = ax(); q = api.cmp(); e1 = s.err;
check(isempty(e1) && isequal(a.XLim, [1 5]) && strcmp(xl(api), 'GPST 시각 [h] (2026-12-02)') && isempty(lab(a)) && any(startsWith(q.lines{1}, '분석 구간 2026-12-02 01:00:00 ~ 05:00:00 GPST: 전체 5760 epoch 가운데 481')) && isequal(q.range_day, {'2026-12-02', '2026-12-02'}), '둘째 날만: 가로축은 1~5시 %s', e1);
api.range('22:00:00', '01:30:00', '2026-12-01', '2026-12-02'); s = api.state(); a = ax(); e1 = s.err; for o = 1:6, api.tab(o); end, api.view('by', 'time'); api.tab(3); s = api.state();
check(isempty([e1 s.err]) && isequal(a.XLim, [22 25.5]) && isequal(lab(a), 24) && strcmp(xl(api), 'GPST 시각 [h] (2026-12-01 ~ 12-02)'), '자정을 걸친 구간 %s', [e1 s.err]);
% 날짜가 겹치는 비교: 같은 순간끼리
api.range_all(); api.load_b(f1(3)); s = api.state(); q = api.cmp(); a = ax(); check(isempty(s.err) && a.XLim(2) > 47 && contains(q.note, '둘 다 유효한') && ~contains(q.note, '겹치지'), '이틀과 둘째 날 비교: 실제 날짜로 맞춤 %s', s.err);
% 시간대가 겹치지 않으면 A 만 그리고 이유를 알린다. B 는 자리에 남는다
api.load(f1(2)); api.range('01:00:00', '05:00:00', '2026-12-01', '2026-12-01'); s = api.state(); q = api.cmp(); a = ax();
check(isempty(s.err) && ~isempty(s.resB) && isequal(a.XLim, [1 5]) && strcmp(xl(api), 'GPST 시각 [h] (2026-12-01)') && contains(q.far, '겹치지 않아') && contains(q.far, 'A 2026-12-01, B 2026-12-02') && contains(q.names{2}, '비교하지 않음') && strcmp(q.range_note, '일부 구간의 결과 (481/2880)') && size(q.data, 1) == 1, ...
    '시간대가 다른 A 와 B: A 만 그림 %s', s.err);
api.swap(); s = api.state(); q = api.cmp(); check(isempty(s.err) && isequal(q.range_day, {'2026-12-02', '2026-12-02'}) && isequal(q.range, {'01:00:00', '05:00:00'}) && contains(q.far, 'A 2026-12-02, B 2026-12-01'), 'A 와 B 를 바꾸면 다른 쪽이 보이고 같은 시각의 구간을 지킴 %s', s.err);
api.load(f1(1)); s = api.state(); q = api.cmp(); check(isempty(s.err) && ~contains(q.far, '겹치지 않아') && size(q.data, 1) > 1, 'A 를 시간대가 겹치는 결과로 바꾸면 바로 비교함 %s', s.err);
end

function a = e_axis(api)
a = findall(api.fig, 'Type', 'axes'); a = a(arrayfun(@(o) strcmp(o.YLabel.String, 'E [m]') && isempty(o.XLabel.String), a)); a = a(1);
end

function t = xl(api)      % 시계열 맨 아래 칸의 가로축 이름
a = findall(api.fig, 'Type', 'axes'); t = arrayfun(@(o) string(o.XLabel.String), a); k = startsWith(t, "GPST 시각") & arrayfun(@(o) contains(string(o.YLabel.String), 'DOP'), a); t = char(t(find(k, 1)));
end

function t = lab(a)       % 자정 선의 위치 [h]
L = findall(a, 'Type', 'constantline'); L = L(strcmp({L.InterceptAxis}, 'x')); t = [L.Value];
end

function t = tk(api)      % 시계열 맨 아래 칸의 눈금
a = findall(api.fig, 'Type', 'axes'); a = a(arrayfun(@(o) contains(string(o.YLabel.String), 'DOP'), a)); t = a(1).XTickLabel';
end
