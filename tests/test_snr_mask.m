function test_snr_mask()
% TEST_SNR_MASK  SNR 마스크 (snr_mask, snr_drop): 판정 규칙, 네 측위 방식에 적용, 슬립과의 관계
fprintf('test_snr_mask\n');
root = fileparts(fileparts(mfilename('fullpath')));

% ---- 1) 판정 규칙 (손으로 만든 관측: 열 = P1 S1 L1 P2 S2 L2)
c = load_config('', root); c.mode = 'rtk'; c.freq_mode = 'dual'; c.signals.G = {'C1C', 'C2W'};
sp = signal_plan(c);
o.sat = (1:6)';
o.val = [2e7 40 1e8 2e7 30 8e7;         % 둘 다 충분
         2e7 34 1e8 2e7 30 8e7;         % 첫 주파수만 약함
         2e7 40 1e8 2e7 19 8e7;         % 둘째 주파수만 약함
         2e7 40 1e8 NaN NaN NaN;        % 둘째 주파수의 관측이 없음: 약하다고 보지 않는다
         2e7 35 1e8 2e7 20 8e7;         % 기준과 같음: 쓴다
         2e7 0  1e8 2e7 30 8e7];        % SNR 기록 없음 (다른 위성에는 있음): 뺀다
[b, l, n] = snr_mask(o, sp, c, '이동국');
check(~any(b) && isempty(l) && isempty(n), '기본값(0)은 끔: 빼는 위성과 문구 없음');
c.snr_mask_dbhz = 35; c.snr_mask2_dbhz = 20; [b, l, n] = snr_mask(o, sp, c, '이동국');
check(isequal(b', logical([0 1 1 0 0 1])) && isempty(n) && contains(l{1}, '50.0%'), '한 주파수만 약해도 위성을 빼고, 기준과 같으면 씀');
c.snr_mask_dbhz = 0; b = snr_mask(o, sp, c, '이동국');
check(isequal(b', logical([0 0 1 0 0 0])), '주파수마다 따로 켬 (둘째만)');
q = o; q.val(:, 5) = NaN; c.snr_mask_dbhz = 35; [b, ~, n] = snr_mask(q, sp, c, '기준국');
check(isequal(b', logical([0 1 0 0 0 1])) && isscalar(n) && contains(n{1}, '기준국') && contains(n{1}, 'C2W'), 'SNR 이 하나도 없는 신호는 가리지 않고 알림');
ep = struct('P', o.val(:, 1), 'Pf', o.val(:, [1 4]), 'Lf', o.val(:, [3 6])); o.snr_bad = logical([0 1 1 0 0 1]');
e = snr_drop(ep, o, (1:6)');
check(all(isnan(e.P(o.snr_bad))) && all(isnan(e.Pf(o.snr_bad, :)), 'all') && all(isnan(e.Lf(o.snr_bad, :)), 'all') && isequal(e.P(~o.snr_bad), ep.P(~o.snr_bad)), '걸린 위성의 의사거리와 위상만 지움');
bad = 0; for v = {-1, [30 20], 'a'}, try, load_with(root, v{1}); catch, bad = bad + 1; end, end
check(bad == 3, '잘못된 기준값은 설정을 읽을 때 오류');

% ---- 2) 가려진 동안 생긴 슬립: 보이지 않는 위성의 미지정수도 재시작해야 한다 (다시 보일 때 틀린 값을 쓰지 않게)
sm = state_map('rtk', c.rtk, 2, sp.sys); x = zeros(sm.n, 1); P = zeros(sm.n); C = gnss_const(); no = false(C.max_sat, 2);
ep = struct('sat', (1:3)', 'Pf', 2e7 * ones(3, 2), 'Lf', 1e8 * ones(3, 2), 'sp', sp); ep.base = ep; k = struct('snr_bad', [false; true; false]);
[x, P, as] = rtk_amb(x, P, sm, ep, no, 0, 0, c.rtk, []);
h = snr_drop(ep, k, (1:3)'); sl = no; sl(2, 1) = true;
[~, ~, a1] = rtk_amb(x, P, sm, h, no, 30, 30, c.rtk, as); [~, ~, a2] = rtk_amb(x, P, sm, h, sl, 30, 30, c.rtk, as);
check(all(as.act(1:3, :), 'all') && all(a1.act(1:3, :), 'all') && ~a2.act(2, 1) && a2.act(1, 1), '잠깐 가려지면 미지정수를 유지하고, 가려진 동안 슬립이 있으면 재시작');

% ---- 3) 실제 자료
d = @(f) fullfile(root, 'data', 'raw', 'daily', f);
if ~isfile(d('SUWN3350.26o')) || ~isfile(d('SEJN00KOR_R_20263350000_01D_30S_MO.crx')) || ~isfile(d('CNJU3350.26o')), fprintf('  [skip] 데이터 없음\n'); return; end
c = load_config('config/sejn_suwn_dgnss_lsq.json', root); c.snr_mask_dbhz = 38; [s, r, a] = run_positioning(c);
u = ~r.excluded; o = r.obs_tab; w = o.snr(:) < 38;
check(mean(s.valid) > 0.99 && min(r.snr(u)) >= 38 && sum(w) > 500 && ~any(ismember(r.epoch(u) * 1e3 + r.sat(u), o.epoch(w) * 1e3 + o.sat(w))) && isempty(a.avail.note), ...
    'DGNSS: 이동국과 기준국 모두 38 dBHz 이상인 위성만 씀 (기준국에서 가린 관측 %d개)', sum(w));
c = load_config('config/suwn_spp_lsq.json', root); c.snr_mask_dbhz = 38; [~, r] = run_positioning(c);
check(min(r.snr) >= 38, 'SPP: 38 dBHz 이상인 위성만 씀 (최소 %.1f)', min(r.snr));
c.data.obs = 'data/raw/daily/CNJU3350.26o'; [s, ~, a] = run_positioning(c);
check(mean(s.valid) > 0.99 && isscalar(a.avail.note) && any(contains(a.avail.lines, '[알림] 이동국 관측 파일에 G C1C 의 SNR 이 없어')), 'SNR 이 없는 파일(CNJU): 위성을 모두 빼지 않고 마스크 없이 측위, 알림');

c = load_config('config/sejn_suwn_dgnss_lsq.json', root); c.mode = 'rtk'; c.estimator = 'ekf'; c.freq_mode = 'dual'; c.signals.G = {'C1C', 'C2W'}; sp = signal_plan(c);
nav = read_rinex_nav(fullfile(root, c.data.nav), struct('systems', 'G')); cd6 = struct('systems', 'G', 'codes', {{'C1C', 'S1C', 'L1C', 'C2W', 'S2W', 'L2W'}});
ob = cut(read_rinex_obs(d('SUWN3350.26o'), cd6), 360); bo = cut(read_rinex_obs(d('SEJN00KOR_R_20263350000_01D_30S_MO.crx'), cd6), 360);
c.snr_mask_dbhz = 1; c.snr_mask2_dbhz = 1; s0 = run_rtk(c, ob, bo, nav, sp);
o1 = ob; b1 = bo; o1.snr_bad = snr_mask(ob, sp, c, ''); b1.snr_bad = snr_mask(bo, sp, c, ''); s1 = run_rtk(c, o1, b1, nav, sp);
c.snr_mask_dbhz = 35; c.snr_mask2_dbhz = 25; o1.snr_bad = snr_mask(ob, sp, c, ''); b1.snr_bad = snr_mask(bo, sp, c, ''); [s2, r] = run_rtk(c, o1, b1, nav, sp);
o = r.obs_tab; th = [35; 25]; w = o.snr(:) < th(o.freq(:)); u = ~r.excluded;
check(isequaln(s0, s1) && mean(s2.valid) > 0.95 && sum(w) > 200 && ~any(ismember(r.epoch(u) * 1e3 + r.sat(u), o.epoch(w) * 1e3 + o.sat(w))), ...
    'RTK (3시간): 가린 위성이 없으면 결과가 같고, 켜면 두 곳의 두 주파수가 모두 기준 이상인 위성만 씀 (가린 관측 %d개)', sum(w));
end

function load_with(root, v)
f = [tempname '.json']; g = fopen(f, 'w'); fwrite(g, jsonencode(struct('snr_mask_dbhz', v))); fclose(g); z = onCleanup(@() delete(f));
load_config(f, root);
end

function o = cut(o, n)      % 앞 n epoch
k = o.epoch_idx <= n; o.epoch_idx = o.epoch_idx(k); o.sat = o.sat(k); o.val = o.val(k, :); o.lli = o.lli(k, :);
o.ep_week = o.ep_week(1:n); o.ep_tow = o.ep_tow(1:n);
end

function check(ok, varargin)
if ~ok, error('test_snr_mask:fail', varargin{:}); end
fprintf(['  ok  ' varargin{1} '\n'], varargin{2:end});
end
