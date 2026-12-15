function test_rinex_obs()
% TEST_RINEX_OBS  Hatanaka 해제(crx2rnx) + RINEX 3.04 / 2.11 관측 파일 읽기 검증
%
% 데이터: SEJN(세종, NGII) 2026-12-01 하루, 30 s, RINEX 3.04 Hatanaka 압축.
% 검증 방법:
%   1) 첫 두 epoch 의 값을 CRX 원문에서 손으로 계산한 값과 비교 (초기화 + 1차 차분 복원)
%   2) 하루 전체 무결성: 복원 오류가 있으면 큰 점프가 생기는 두 지표를 본다
%      - C1C - C2W (서로 독립적으로 압축된 두 필드, 차이는 전리층+DCB 로 수 m)
%      - 코드-반송파(CMC = C1C - λ·L1C) 의 epoch 간 변화 (정상이면 cm~dm)
%   3) 2.11 파서: 3.04 데이터를 2.11 형식으로 다시 써서 읽고 값이 완전히 같은지 확인

fprintf('test_rinex_obs\n');
root = fileparts(fileparts(mfilename('fullpath')));
crx = fullfile(root, 'data', 'raw', 'daily', 'SEJN00KOR_R_20263350000_01D_30S_MO.crx');
if ~isfile(crx)
    fprintf('  [skip] data/raw/daily 에 관측 파일이 없습니다.\n');
    return;
end

% ---- Hatanaka 해제 (매번 새로 해서 시간 측정)
rnx = fullfile(root, 'data', 'raw', 'daily', 'SEJN00KOR_R_20263350000_01D_30S_MO.rnx');
tic; crx2rnx(crx, rnx); tc = toc;
d = dir(rnx); dc0 = dir(crx);
fprintf('  crx2rnx: %.1f MB -> %.1f MB, %.1f s\n', dc0.bytes / 1e6, d.bytes / 1e6, tc);

codes = {'C1C', 'L1C', 'S1C', 'C2W', 'L2W', 'S2W', 'C2P', 'L2P', 'S2P'};
tic; o3 = read_rinex_obs(crx, struct('systems', 'GR', 'codes', {codes})); tr = toc;
h = o3.header;
fprintf('  RINEX %.2f, 관측소 %s, 수신기 %s, 안테나 %s, 간격 %g s (읽기 %.1f s)\n', ...
    h.version, h.marker, h.rec_type, h.ant_type, h.interval, tr);
fprintf('  GPS 관측 종류: %s\n', strjoin(h.obs_types.G, ' '));
ne = numel(o3.ep_tow);
fprintf('  epoch %d개: (%d, %g) ~ (%d, %g), 행 %d개\n', ne, o3.ep_week(1), o3.ep_tow(1), ...
    o3.ep_week(end), o3.ep_tow(end), numel(o3.prn));
check(ne == 2880 && o3.ep_week(1) == 2447 && o3.ep_tow(1) == 172800 && ...
      o3.ep_tow(end) == 172800 + 86400 - 30 && all(diff(o3.ep_tow) == 30), ...
    '2880 epoch, 30 s 간격, 2026-12-01 00:00:00 ~ 23:59:30');

% 1) 손계산 값 비교: G23 첫 epoch 초기화값과 둘째 epoch (1차 차분 누적)
q = @(c) find(strcmp(o3.codes, c));
r1 = find(o3.epoch_idx == 1 & o3.sys == 'G' & o3.prn == 23);
r2 = find(o3.epoch_idx == 2 & o3.sys == 'G' & o3.prn == 23);
v1 = o3.val(r1, [q('C1C') q('L1C') q('S1C')]);
v2 = o3.val(r2, [q('C1C') q('L1C') q('S1C')]);
fprintf('  G23 epoch1: C1C=%.3f L1C=%.3f S1C=%.3f\n', v1);
fprintf('  G23 epoch2: C1C=%.3f L1C=%.3f S1C=%.3f\n', v2);
check(isequal(round(v1 * 1000), [20912805008 109897525997 46000]), ...
    'epoch1 = CRX 초기화값 (3&20912805008, 3&109897525997, 3&46000)');
check(isequal(round(v2 * 1000), [20912805008 + 14286344, 109897525997 + 75074997, 46000]), ...
    'epoch2 = 초기화값 + 1차 차분 (14286344, 75074997, 0)');
check(o3.lli(r1, q('C1C')) == 0 && o3.ssi(r1, q('C1C')) == 7, ...
    'G23 C1C 플래그 LLI=0, SSI=7 (CRX 플래그 "07")');

% 2) 하루 전체 무결성
g = o3.sys == 'G';
nsat = accumarray(o3.epoch_idx(g), 1, [ne 1]);
fprintf('  GPS 위성 수/epoch: 최소 %d, 평균 %.1f, 최대 %d\n', min(nsat), mean(nsat), max(nsat));
C1 = o3.val(g, q('C1C'));
fprintf('  GPS C1C 범위: %.0f ~ %.0f km\n', min(C1) / 1e3, max(C1) / 1e3);
check(all(C1(~isnan(C1)) > 1.9e7 & C1(~isnan(C1)) < 2.7e7), 'C1C 가 GPS 거리 범위(19,000~27,000 km)');

dP = o3.val(g, q('C2W')) - C1;
dP = dP(~isnan(dP));
fprintf('  C2W - C1C: 중앙값 %.2f m, 99%% |값| %.2f m (n=%d)\n', median(dP), prctile_(abs(dP), 99), numel(dP));
check(prctile_(abs(dP), 99) < 50, '독립 압축 필드 C1C·C2W 차이가 전리층 수준(<50 m)');

lam1 = 299792458 / 1575.42e6;
sat = o3.sat;
cmc = o3.val(:, q('C1C')) - lam1 * o3.val(:, q('L1C'));
[~, ord] = sortrows([sat, o3.epoch_idx]);
s_ = sat(ord); e_ = o3.epoch_idx(ord); c_ = cmc(ord); gg = o3.sys(ord) == 'G';
same = s_(2:end) == s_(1:end-1) & e_(2:end) == e_(1:end-1) + 1 & gg(2:end);
dc = diff(c_);
dc = dc(same & ~isnan(dc));
fprintf('  GPS CMC epoch 간 변화: 중앙값 |.| %.3f m, 99.9%% %.3f m, 최대 %.1f m (n=%d)\n', ...
    median(abs(dc)), prctile_(abs(dc), 99.9), max(abs(dc)), numel(dc));
check(median(abs(dc)) < 0.5 && prctile_(abs(dc), 99.9) < 10, ...
    '코드-반송파 변화가 연속적 (복원 오류 없음, 큰 값은 사이클 슬립)');

% 3) RINEX 2.11 왕복: 처음 20 epoch 를 2.11 로 써서 다시 읽기
types_v2 = {'C1', 'L1', 'S1', 'P2', 'L2', 'S2'};
map.G = {'C1C', 'L1C', 'S1C', 'C2W', 'L2W', 'S2W'};
map.R = {'C1C', 'L1C', 'S1C', 'C2P', 'L2P', 'S2P'};
f211 = [tempname '.26o'];
write_rinex2_obs(f211, o3, types_v2, map, 1:20);
o2 = read_rinex_obs(f211, struct('systems', 'GR', 'codes', {codes}));
fprintf('  RINEX %.2f 시험 파일: epoch %d개, 행 %d개, 위성/epoch 최대 %d개 (12개 초과 → 연속 줄)\n', ...
    o2.header.version, numel(o2.ep_tow), numel(o2.prn), max(accumarray(o2.epoch_idx, 1)));
fprintf('  2.11 코드 대응: G = %s / R = %s\n', strjoin(o2.header.obs_types.G, ' '), ...
    strjoin(o2.header.obs_types.R, ' '));
sel = o3.epoch_idx <= 20;
A = o3.val(sel, :); Bv = o2.val;
used = any(~isnan(Bv), 1);                    % 2.11 에 쓴 코드 열
same_nan = isequal(isnan(A(:, used)), isnan(Bv(:, used)));
dmax = max(abs(A(:, used) - Bv(:, used)), [], 'all', 'omitnan');
check(isequal(o3.sat(sel), o2.sat) && isequal(o3.ep_tow(1:20), o2.ep_tow), ...
    '2.11 왕복: 위성·시각 순서 동일');
check(same_nan && dmax == 0 && isequaln(o3.lli(sel, used), o2.lli(:, used)) && ...
      isequaln(o3.ssi(sel, used), o2.ssi(:, used)), ...
    '2.11 왕복: 관측값·LLI·SSI 완전 일치 (최대차 %g)', dmax);
delete(f211);
end

function p = prctile_(x, pct)
% 백분위수 (Statistics Toolbox 의 prctile 대신, 선형보간)
x = sort(x(:));
n = numel(x);
if n == 0, p = NaN; return; end
pos = 1 + (n - 1) * pct / 100;
lo = floor(pos); hi = ceil(pos);
p = x(lo) + (x(hi) - x(lo)) * (pos - lo);
end
