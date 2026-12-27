function test_ppp_days()
% TEST_PPP_DAYS  여러 날의 PPP: 정밀시계·코드 Bias 파일 여러 개, 제품이 관측 기간을 다 담지 못할 때의 알림, 자정을 넘는 이틀 PPP.
%   실제 제품(CODE 2026-335)을 시간대별로 자르거나 날짜를 옮긴 임시 파일을 쓴다. 이틀 PPP 는 DAE2 (SP3 의 5분 시계).
fprintf('test_ppp_days\n');
root = fileparts(fileparts(mfilename('fullpath')));
cfg = load_config('config/suwn_ppp_static.json', root); fp = @(p) fullfile(root, p);
if ~all(cellfun(@(p) isfile(fp(p)), [cfg.data.sp3(:)', {cfg.data.clk, cfg.data.bia, cfg.data.antex, cfg.data.obs}])), fprintf('  [skip] 제품 또는 관측 파일 없음\n'); return; end
td = tempname; mkdir(td); rm = onCleanup(@() rmdir(td, 's'));

% 1) 정밀시계: 0~2시를 한 시간씩 자른 두 파일 = 한 파일 (순서 무관). 사이가 비면 보간하지 않는다
L = regexp(fileread(fp(cfg.data.clk)), '\r?\n', 'split'); ih = find(contains(L, 'END OF HEADER'), 1); B = L(ih + 1:end); B = B(startsWith(B, 'AS G')); hr = cellfun(@(q) str2double(q(25:26)), B);
f = @(n) fullfile(td, n); w = @(n, q) put(f(n), [L(1:ih), B(ismember(hr, q))]); w('a', 0); w('b', 1); w('ab', 0:1); w('d', 3);
p = read_rinex_clk(f('ab')); q = read_rinex_clk({f('b'), f('a')}); g = read_rinex_clk({f('a'), f('d')});
check(isequaln(p.clk, q.clk) && isequal(p.ts, q.ts) && isequal([p.week p.tow], [q.week q.tow]) && q.dt == 30 && strcmp(p.ac, q.ac), '정밀시계 두 파일을 이은 값 = 한 파일로 읽은 값 (%d epoch)', numel(q.ts));
pe = struct('sp3', read_sp3(cellfun(fp, cfg.data.sp3, 'UniformOutput', false)), 'nint', 10, 'clk', g); t0 = g.tow(1); [~, ~, ok] = peph_posclk(pe, ones(4, 1), g.week(1), t0 + [3565; 3585; 7200; 3 * 3600 + 15]);
check(isequal(ok', [true false false true]), '정밀시계 파일 사이의 빈 시간은 보간하지 않음');

% 2) 코드 Bias: 날짜를 하루 옮기고 값을 1 ns 더한 파일 → 그날의 값
L = regexp(fileread(fp(cfg.data.bia)), '\r?\n', 'split'); k = find(startsWith(L, ' OSB ') & cellfun(@numel, L) >= 91);
for i = k, s = L{i}; s = strrep(strrep(s, '2026:336:', '2026:337:'), '2026:335:', '2026:336:'); s(70:91) = sprintf('%22.4f', str2double(s(70:91)) + 1); L{i} = s; end
put(f('n.BIA'), L); sp = signal_plan(cfg); hd = read_rinex_obs(fp(cfg.data.obs), struct('systems', 'G', 'codes', {reshape([sp.codes; sp.snr; sp.phase], 1, [])})); hd = hd.header;
[w0, t1] = cal2gpst(2026, 12, 1, 0, 0, 0); c = cfg; c.data.clk = {f('a'), f('b')}; c.data.bia = {f('n.BIA'), cfg.data.bia}; span = [w0 t1; w0 t1 + 7200]; pp = ppp_products(c, hd, sp, span);
c.data.bia = cfg.data.bia; p1 = ppp_products(c, hd, sp, span); a = osb_at(pp, w0, t1 + 86399); b = osb_at(pp, w0, t1 + 86400); e = b(1:32, :) - a(1:32, :) - 1e-9 * gnss_const().c;
check(isequaln(a, p1.osb) && isequaln(osb_at(pp, w0, t1 - 60), a) && max(abs(e(:))) < 1e-6 && isempty(pp.note), '코드 Bias 두 파일: 그날 파일의 값을 씀, 제품이 기간을 다 담으면 알림 없음');

% 3) 제품이 관측 기간을 다 담지 못하면 알린다
c.data.sp3 = cfg.data.sp3(1:2); p2 = ppp_products(c, hd, sp, [w0 t1; w0 t1 + 2 * 86400 - 30]);
check(numel(p2.note) == 2 && contains(p2.note{1}, 'SP3') && contains(p2.note{2}, 'CLK') && contains(p2.note{2}, '2026-12-01 01:59'), '제품이 모자라면 알림: %s', p2.note{end});

% 4) 이틀 정지 PPP (GPS, SP3 시계): 첫날은 하루만 처리한 것과 같고, 자정에 필터와 미지정수가 이어진다
ob = {'data/raw/daily/DAE200KOR_R_20263350000_01D_30S_MO.rnx', 'data/raw/daily/DAE200KOR_R_20263360000_01D_30S_MO.rnx'};
if ~all(cellfun(@(q) isfile(fp(q)), ob)), fprintf('  [skip] DAE2 이틀치 파일 없음\n'); return; end
c = cfg; c.data.clk = ''; c.data.ref_xyz = []; c.data.obs = ob; c.output.name = ''; s = run_positioning(c); c.data.obs = ob{1}; u = run_positioning(c);
n = 2880; e = max(vecnorm(s.x(1:n, :) - u.x, 2, 2)); [R, ~] = local_enu(s.x(end, :)); d = 1e3 * (s.x - s.x(end, :)) * R'; h = [max(abs(d(n + 1:n + 120, :) - d(n, :))); d(n, :)];
fprintf('  DAE2 이틀: 해 %d / %d, 자정 뒤 1시간의 위치 변화 최대 E %.1f N %.1f U %.1f mm, 첫날 끝 − 이틀 끝 E %+.1f N %+.1f U %+.1f mm, 초기화 %d 회\n', sum(s.valid), numel(s.tow), h', sum(s.reinit));
check(numel(s.tow) == 2 * n && e < 1e-6 && sum(s.reinit) == 1 && mean(s.valid) > 0.99, '이틀 PPP: 첫날의 해 = 하루만 처리한 해 (최대 차이 %.1e m), 필터는 한 번만 시작', e);
check(max(abs(h(1, :))) < 20 && norm(h(2, :)) < 30 && max(s.n_init(n + (-1:3))) <= 2, '자정에 위치가 튀지 않고 (1시간 안에 2 cm 이내) 미지정수가 이어짐');
end

function put(f, L)
fid = fopen(f, 'w', 'n', 'ISO-8859-1'); fwrite(fid, strjoin(L, newline), 'char'); fclose(fid);
end

function [R, l] = local_enu(x)
l = ecef2llh(x); R = rot_ecef2enu(l(1), l(2));
end
