function test_rtklib_sejn()
% TEST_RTKLIB_SEJN  같은 관측·항법 파일, 같은 모델·가중치로 돌린 RTKLIB 2.4.3 b34 단독측위와 비교.
%
% RTKLIB 결과 만들기 (PowerShell, data/rtklib/):
%   write_rtklib_conf('data/rtklib/sejn_spp_rtklib.conf', load_config('config/sejn_spp_lsq.json'))
%   rnx2rtkp -k data/rtklib/sejn_spp_rtklib.conf -o data/rtklib/sejn_spp.pos <obs .rnx> <nav .rnx>
% 비교 항목
%   1) epoch 짝짓기: 공통 / RTKLIB 누락(valsol 거부 등) / 내 누락
%   2) 위치 차이 (내 LSQ − RTKLIB): 같은 모델이면 mm 수준이어야 한다
%   3) 공분산 비교: RTKLIB 의 sdx.. 로 복원한 위치 σ 와 내 (HᵀWH)⁻¹ σ 의 비율 → 가중 모델 일치 확인
%   4) 차이가 가장 큰 epoch 와 그때 위성 수 (원인 추적의 출발점)

fprintf('test_rtklib_sejn\n');
root = fileparts(fileparts(mfilename('fullpath')));
f_rt = fullfile(root, 'data', 'rtklib', 'sejn_spp.pos');
if ~isfile(f_rt)
    fprintf('  [skip] RTKLIB 결과 없음 (%s)\n', f_rt); return;
end
f_sol = fullfile(root, 'results', 'sejn_spp_lsq_sol.csv');
if ~isfile(f_sol), main_run('config/sejn_spp_lsq.json'); end
sol = read_sol_csv(f_sol);
meta = jsondecode(fileread(fullfile(root, 'results', 'sejn_spp_lsq_meta.json')));
ref = meta.reference.xyz_m';
rt = read_rtklib_pos(f_rt);
fprintf('  RTKLIB: %d epoch (형식 %s, %s)\n', numel(rt.tow), rt.posfmt, rt.timesys);

C = compare_rtklib(sol, rt, ref);
fprintf('  짝짓기: 내 유효 %d, RTKLIB %d, 공통 %d, RTKLIB 누락 %d, 내 누락 %d\n', ...
    C.n_mine, C.n_rtk, C.n_common, C.n_rtk_missing, C.n_mine_missing);
fprintf('  내 해 − RTKLIB [m]   평균      표준편차    RMS       최대\n');
lab = {'E', 'N', 'U', 'H', 'D3'};
for k = 1:numel(lab)
    q = C.stats.(lab{k});
    fprintf('    %-3s           %+9.5f  %9.5f  %9.5f  %9.5f\n', lab{k}, q.mean, q.std, q.rms, q.max);
end
d3 = sqrt(sum(C.d_enu.^2, 2));
fprintf('  3D 차이 분포: 50%% %.4f m, 99%% %.4f m, > 1 cm 인 epoch %d, > 1 m 인 epoch %d\n', ...
    pctl(d3, 50), pctl(d3, 99), sum(d3 > 0.01), sum(d3 > 1));
[~, ord] = sort(d3, 'descend');
fprintf('  차이 상위 epoch:\n');
for j = 1:min(5, numel(ord))
    i = C.i_mine(ord(j)); r = C.i_rtk(ord(j));
    t = gpst_str(sol.week(i), sol.tow(i), 'iso');
    fprintf('    %s  3D %.4f m, 위성 수 내 %d / RTKLIB %d\n', t{1}, d3(ord(j)), sol.ns(i), rt.ns(r));
end

% 공분산 비교 (위치 σ 의 trace 기준 비)
ratio = zeros(C.n_common, 1);
for j = 1:C.n_common
    Pm = reshape(sol.Pxyz(C.i_mine(j), :, :), 3, 3);
    Pr = reshape(rt.Pxyz(C.i_rtk(j), :, :), 3, 3);
    ratio(j) = sqrt(trace(Pm) / trace(Pr));
end
nsd = rt.ns(C.i_rtk) - sol.ns(C.i_mine);
fprintf('  위치 σ 비 (내 / RTKLIB): 중앙값 %.5f, 범위 %.4f ~ %.4f\n', median(ratio), min(ratio), max(ratio));
fprintf('  위성 수 차이(RTKLIB − 내): 0 인 epoch %.2f%%, 범위 %d ~ %d\n', 100 * mean(nsd == 0), min(nsd), max(nsd));

check(C.n_rtk_missing == 0 && C.n_mine_missing == 0 && C.n_common == numel(sol.tow), ...
    '두 프로그램 모두 2880 epoch 전부 해를 냄 (거부 epoch 없음)');
check(mean(nsd == 0) > 0.99, '사용 위성 수가 epoch 의 99%% 이상에서 같음');
check(C.stats.D3.max < 1e-3, '위치 차이 3D 최대 < 1 mm (RTKLIB .pos 출력 반올림 0.1 mm 수준, 구현 일치)');
check(abs(median(ratio) - 1) < 0.01, '위치 공분산 σ 가 1%% 이내로 일치 (RTKLIB varerr 가중 재현)');
end
