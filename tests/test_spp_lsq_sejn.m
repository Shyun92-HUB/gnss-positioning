function test_spp_lsq_sejn()
% TEST_SPP_LSQ_SEJN  SEJN 하루(2026-12-01) 실데이터로 GPS L1 SPP (LSQ) 를 돌려 결과를 점검한다.
%
% 기준 좌표: 아직 SINEX/국토지리원 성과가 없으므로 RINEX 헤더의 APPROX POSITION 을 임시로 쓴다.
%   → 오차 통계는 "헤더 좌표 대비" 이며, 정밀 좌표를 받으면 다시 계산한다.
% 기대(전형적인 GPS 단일주파수 SPP): 수평 RMS 1~3 m, 수직 RMS 2~5 m.

fprintf('test_spp_lsq_sejn\n');
root = fileparts(fileparts(mfilename('fullpath')));
if ~isfile(fullfile(root, 'data', 'raw', 'daily', 'SEJN00KOR_R_20263350000_01D_30S_MO.crx'))
    fprintf('  [skip] 데이터 없음\n'); return;
end
cfg = load_config('config/sejn_spp_lsq.json', root);
tic;
[sol, res, aux] = run_positioning(cfg);
fprintf('  처리 시간 %.1f s (%d epoch)\n', toc, numel(sol.tow));

ref = cfg.data.ref_xyz(:)';
if isempty(ref)
    ref = aux.obs.header.approx_xyz;
    fprintf('  기준 좌표: RINEX 헤더 근사좌표 [%.4f %.4f %.4f] (임시)\n', ref);
end

ne = numel(sol.tow);
st = sol.stat;
fprintf('  해 상태: ok %d, chi2 거부 %d, gdop 거부 %d, 위성부족 %d, 미수렴 %d\n', ...
    sum(strcmp(st, 'ok')), sum(strcmp(st, 'chi2')), sum(strcmp(st, 'gdop')), ...
    sum(strcmp(st, 'lack')), sum(strcmp(st, 'diverge')));
v = sol.valid;
fprintf('  사용 위성 수: 평균 %.1f (최소 %d, 최대 %d), 반복 평균 %.1f회\n', ...
    mean(sol.ns(v)), min(sol.ns(v)), max(sol.ns(v)), mean(sol.iter(v)));
fprintf('  DOP 평균: GDOP %.2f, PDOP %.2f, HDOP %.2f, VDOP %.2f\n', mean(sol.dop(v, :)));

enu = ecef2enu(sol.x(v, :), ref);
hz = sqrt(sum(enu(:, 1:2).^2, 2));
d3 = sqrt(sum(enu.^2, 2));
fprintf('     성분      평균     표준편차    RMS     95%%(|e|)   최대\n');
lab = {'E', 'N', 'U'};
for k = 1:3
    e = enu(:, k);
    fprintf('     %-7s %7.2f   %7.2f   %7.2f   %7.2f   %7.2f  m\n', lab{k}, mean(e), std(e), ...
        sqrt(mean(e.^2)), pctl(abs(e), 95), max(abs(e)));
end
fprintf('     %-7s %7s   %7s   %7.2f   %7.2f   %7.2f  m\n', '수평', '', '', sqrt(mean(hz.^2)), pctl(hz, 95), max(hz));
fprintf('     %-7s %7s   %7s   %7.2f   %7.2f   %7.2f  m\n', '3D', '', '', sqrt(mean(d3.^2)), pctl(d3, 95), max(d3));

% 추정 공분산과 실제 오차 비교 (NEES 미리보기)
llh = ecef2llh(ref);
Rn = rot_ecef2enu(llh(1), llh(2));
idx = find(v);
nees = zeros(numel(idx), 1); sig = zeros(numel(idx), 3);
for j = 1:numel(idx)
    Pp = squeeze(sol.Pxyz(idx(j), :, :));
    Pe = Rn * Pp * Rn';
    sig(j, :) = sqrt(diag(Pe))';
    nees(j) = enu(j, :) / Pe * enu(j, :)';
end
fprintf('  추정 σ 평균 [E N U] = [%.2f %.2f %.2f] m, 위치 NEES 평균 %.2f (자유도 3)\n', mean(sig), mean(nees));
fprintf('  vᵀWv/dof 평균 %.2f, 사후 잔차 RMS %.2f m (n=%d)\n', ...
    mean(sol.ssr(v) ./ sol.dof(v)), sqrt(mean(res.v.^2)), numel(res.v));

clk = sol.clk(v);
fprintf('  수신기 시계 c·dtr: 평균 %.2f m, 표준편차 %.2f m, 범위 %.2f ~ %.2f m, epoch 간 최대 |Δ| %.2f m\n', ...
    mean(clk), std(clk), min(clk), max(clk), max(abs(diff(clk))));

check(sum(v) >= 0.99 * ne, '해 가용률 %.1f%% (≥ 99%%)', 100 * sum(v) / ne);
check(sqrt(mean(hz.^2)) < 3 && sqrt(mean(enu(:, 3).^2)) < 6, ...
    '헤더 좌표 대비 수평 RMS < 3 m, 수직 RMS < 6 m (전형적 SPP 수준)');
end
