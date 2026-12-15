function test_obs_concat()
% TEST_OBS_CONCAT  시간별 관측 파일 이어 읽기 (read_rinex_obs 에 파일 목록 → obs_concat) 검증.
%   1) SEJN 1 s 시간별 파일 3개 → 10,800 epoch, 1 s 간격, 행 수 = 파일별 행 수 합
%   2) 순서가 섞여도, 같은 파일이 두 번 들어가도 결과가 같음 (겹친 epoch 는 버림)
%   3) 다른 관측소를 섞으면 오류
%   4) 1 s 파일과 30 s 일간 파일이 같은 시각에서 같은 관측값 (같은 수신기 기록인지 확인)
root = fileparts(fileparts(mfilename('fullpath')));
hd = fullfile(root, 'data', 'raw', 'hourly');
fa = fullfile(hd, {'SEJN335a.26O', 'SEJN335b.26O', 'SEJN335c.26O'});
if ~all(cellfun(@isfile, fa))
    fprintf('  [skip] data/raw/hourly 에 SEJN 1 s 파일이 없습니다.\n'); return;
end
opt = struct('systems', 'G', 'codes', {{'C1C', 'L1C', 'C2W', 'L2W'}});

% ---- 1) 3개 이어 읽기
parts = cellfun(@(f) read_rinex_obs(f, opt), fa, 'UniformOutput', false);
o = read_rinex_obs(fa, opt);
ne = numel(o.ep_tow);
dt = diff((o.ep_week - o.ep_week(1)) * 604800 + o.ep_tow);
fprintf('  SEJN 1 s: 파일별 epoch %d / %d / %d → 이은 뒤 %d epoch, 간격 %.1f~%.1f s, 행 %d\n', ...
    numel(parts{1}.ep_tow), numel(parts{2}.ep_tow), numel(parts{3}.ep_tow), ne, min(dt), max(dt), numel(o.sat));
check(ne == sum(cellfun(@(p) numel(p.ep_tow), parts)) && o.n_dup == 0, 'epoch 수 = 파일별 합, 겹침 없음');
check(all(abs(dt - 1) < 1e-6), '모든 epoch 간격 1 s (파일 경계 포함)');
check(numel(o.sat) == sum(cellfun(@(p) numel(p.sat), parts)), '행 수 = 파일별 행 수 합');
check(isequal(o.tow, o.ep_tow(o.epoch_idx)) && all(diff(o.epoch_idx) >= 0), 'epoch_idx 가 이은 epoch 목록을 가리킴');
k2 = find(o.ep_tow == parts{2}.ep_tow(1));
r1 = o.epoch_idx == k2; r2 = parts{2}.epoch_idx == 1;
check(isequaln(o.val(r1, :), parts{2}.val(r2, :)) && isequal(o.sat(r1), parts{2}.sat(r2)), ...
    '두 번째 파일 첫 epoch 의 값이 그대로 옮겨짐');

% ---- 2) 순서·중복
o2 = read_rinex_obs(fa([3 1 2]), opt);
check(isequaln(o2.val, o.val) && isequal(o2.ep_tow, o.ep_tow), '파일 순서를 섞어도 같은 결과 (시각 순 정렬)');
o3 = read_rinex_obs([fa, fa(2)], opt);
fprintf('  같은 파일을 두 번 넣음 → 버린 epoch %d\n', o3.n_dup);
check(o3.n_dup == numel(parts{2}.ep_tow) && isequaln(o3.val, o.val), '중복 epoch 는 버림');

% ---- 3) 다른 관측소
fs = fullfile(hd, 'SUWN335b.26O');
if isfile(fs)
    try
        read_rinex_obs({fa{1}, fs}, opt); msg = '';
    catch e
        msg = e.identifier;
    end
    check(strcmp(msg, 'obs_concat:mismatch'), '다른 관측소(SEJN + SUWN)를 섞으면 오류');
end

% ---- 4) 30 s 일간 파일과 비교
fdy = fullfile(root, 'data', 'raw', 'daily', 'SEJN00KOR_R_20263350000_01D_30S_MO.crx');
if isfile(fdy)
    od = read_rinex_obs(fdy, opt);
    t0 = o.ep_tow(1); t1 = o.ep_tow(end);
    kd = find(od.ep_tow >= t0 & od.ep_tow <= t1 & od.ep_week == o.ep_week(1));
    nd = 0; nmatch = 0; dmax = zeros(1, 4);
    for k = kd'
        kh = find(o.ep_tow == od.ep_tow(k), 1);
        rd = od.epoch_idx == k; rh = o.epoch_idx == kh;
        [cs, id, ih] = intersect(od.sat(rd), o.sat(rh));
        vd = od.val(rd, :); vh = o.val(rh, :);
        d = abs(vd(id, :) - vh(ih, :));
        dmax = max(dmax, max(d, [], 1, 'omitnan'));
        nd = nd + numel(cs); nmatch = nmatch + sum(all(d < 1e-3 | (isnan(vd(id, :)) & isnan(vh(ih, :))), 2));
    end
    fprintf('  30 s 일간(RINEX 3) vs 1 s 시간별(RINEX 2): 같은 시각 %d epoch, 위성 %d 개, 값이 같은 위성 %d\n', ...
        numel(kd), nd, nmatch);
    fprintf('    최대 차 C1C %.4f m, L1C %.4f cycle, C2W %.4f m, L2W %.4f cycle\n', dmax);
    check(numel(kd) == 360 && nmatch / nd > 0.99, '같은 시각 관측값이 일치 (1 s 데이터가 같은 수신기 기록)');
end
end

function check(ok, varargin)
if ok
    fprintf('  [ok] %s\n', sprintf(varargin{:}));
else
    error('test_obs_concat:fail', 'FAIL: %s', sprintf(varargin{:}));
end
end
