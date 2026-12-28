function test_analysis()
% TEST_ANALYSIS  분석 모듈 검증 + SEJN 분석 그림 생성.
%
%   1) error_ellipse: 경계점이 eᵀP⁻¹e = χ²(0.95,2) 를 만족, 몬테카를로로 95% 포함 확인
%   2) compare_rtklib: 내 LSQ 해에서 일부 epoch 를 뺀 "가짜 RTKLIB" 파일로 짝짓기·누락 집계 검증
%      (RTKLIB 이 실제로 설치되기 전, 비교 코드 경로를 미리 시험)
%   3) run_analysis: LSQ / EKF(pv, white) / EKF(static, allan) 그림과 통계표 생성

fprintf('test_analysis\n');

% 시스템을 보이는 순서 G, E, J, C, R: 글자와 위성 번호 (번호 자체는 G, R, E, C, J 순)
[s, k] = sys_order({'R', 'C', 'G', 'E'}); [u, iu] = sat_order([165 40 5 100 61 5 3]);
check(strcmp(s, 'GECR') && isequal(k, [3 4 2 1]) && strcmp(sys_order('CG'), 'GC') && isequal(u', [3 5 61 165 100 40]) && isequal(u(iu)', [165 40 5 100 61 5 3]), '시스템 순서 G, E, J, C, R');
root = fileparts(fileparts(mfilename('fullpath')));

% ---- 1) 오차타원
P = [4 1.5; 1.5 1];
xy = error_ellipse(P, 0.95, 50);
d2 = sum((xy / P) .* xy, 2);
rng(5);
e = (chol(P)' * randn(2, 1e5))';
frac = mean(sum((e / P) .* e, 2) <= chi2_inv(0.95, 2));
fprintf('  타원 경계 eᵀP⁻¹e = %.4f (χ²(0.95,2) = %.4f), 표본 10만 개 중 안쪽 %.2f%%\n', mean(d2), chi2_inv(0.95, 2), 100 * frac);
check(max(abs(d2 - chi2_inv(0.95, 2))) < 1e-10 && abs(frac - 0.95) < 0.003, '95%% 오차타원 경계·포함확률');

if ~isfile(fullfile(root, 'data', 'raw', 'daily', 'SEJN00KOR_R_20263350000_01D_30S_MO.crx'))
    fprintf('  [skip] 데이터 없음\n'); return;
end

% ---- 2) compare_rtklib (가짜 RTKLIB)
cfg = load_config('config/sejn_spp_lsq.json', root);
f_sol = fullfile(root, 'results', 'sejn_spp_lsq_sol.csv');
if ~isfile(f_sol), main_run('config/sejn_spp_lsq.json'); end
sol = read_sol_csv(f_sol);
meta = jsondecode(fileread(fullfile(root, 'results', 'sejn_spp_lsq_meta.json')));
fake = sol;
drop = 1001:1010;                              % RTKLIB 이 chi2/GDOP 로 뺐다고 가정
fake.valid(drop) = false; fake.q(drop) = 0;
fake.x(:, 3) = fake.x(:, 3) + 0.01;            % 1 cm 차이를 심어 둠 (ECEF z)
tmp = fullfile(tempdir, 'gnss_test_analysis'); if ~isfolder(tmp), mkdir(tmp); end
f_fake = fullfile(tmp, 'fake_rtklib.pos');
write_pos(f_fake, fake, cfg, []);
mine = sol;
mine.valid(5) = false; mine.stat{5} = 'chi2';  % 내 쪽만 무효인 epoch 1개
rt = read_rtklib_pos(f_fake);
C = compare_rtklib(mine, rt, meta.reference.xyz_m');
fprintf('  가짜 RTKLIB 비교: 내 %d, RTKLIB %d, 공통 %d, RTKLIB 누락 %d, 내 누락 %d\n', ...
    C.n_mine, C.n_rtk, C.n_common, C.n_rtk_missing, C.n_mine_missing);
fprintf('  차이 3D RMS %.4f m (심어 둔 값 0.0100 m), 최대 %.4f m\n', C.stats.D3.rms, C.stats.D3.max);
check(C.n_common == 2869 && C.n_rtk_missing == 10 && C.n_mine_missing == 1, ...
    '시각 기준 짝짓기: 공통 2869, RTKLIB 누락 10, 내 누락 1');
check(abs(C.stats.D3.rms - 0.01) < 1e-3, '차이 크기 복원 (1 cm ± 1 mm, .pos 반올림 포함)');
s5 = struct('name', 'LSQ', 'sol', mine, 'color', [0 0 1], 'kind', 'lsq');
info = struct('w0', sol.week(1), 'tow0', floor(sol.tow(1) / 86400) * 86400, 'title', 'test', ...
    'ref_note', 'test', 'xlabel', 'h');
plot_rtklib_diff(C, s5, info, fullfile(tmp, 'rtklib_diff_test.png'));
check(isfile(fullfile(tmp, 'rtklib_diff_test.png')), 'RTKLIB 차이 그림 경로 동작');

% ---- 3) SEJN 분석
cfgs = {'config/sejn_spp_lsq.json', 'config/sejn_spp_ekf.json', 'config/sejn_spp_ekf_static.json'};
out = run_analysis(cfgs);
fprintf('  %-26s %5s %7s %7s %7s %7s %7s\n', '방식', '성분', '평균', '표준편차', 'RMS', '95%', '최대');
for i = 1:size(out.stats, 1)
    if any(strcmp(out.stats{i, 2}, {'E', 'N', 'U', 'H'}))
        fprintf('  %-26s %5s %7.2f %7.2f %7.2f %7.2f %7.2f\n', out.stats{i, [1 2 4 5 6 7 8]});
    end
end
fprintf('  수평 95%% 오차타원 (장/단반경) 과 예측 타원 안 비율:\n');
for s = 1:numel(out.ellipse)
    r = out.ellipse(s);
    fprintf('    %-24s 예측 %.2f/%.2f m, 실제 %.2f/%.2f m, 안 %.1f%%\n', r.name, r.pred_axes, r.emp_axes, 100 * r.inside);
end
fprintf('  일관성:\n');
for s = 1:numel(out.consistency)
    r = out.consistency(s);
    fprintf('    %-24s NEES 평균 %7.2f (경계 안 %5.1f%%) | %s 평균 %.3f (경계 안 %5.1f%%)\n', ...
        r.name, r.nees_mean, 100 * r.nees_in, strtok(r.nis_label), r.nis_mean, 100 * r.nis_in);
end
for k = 1:numel(out.files)
    fprintf('  → %s\n', out.files{k});
end
check(all(cellfun(@isfile, out.files)), '그림 %d개 + 통계표 생성', numel(out.files) - 1);
end
