function test_dgnss_basic()
% TEST_DGNSS_BASIC  DGNSS 측정 모델·엔진의 기본 검증.
%   1) NMF 매핑함수: 천정에서 정확히 1, 낮은 고도각에서 1/sin el 보다 작음 (지구 곡률)
%   2) 제로 기선: 기준국 = 이동국 = SEJN (같은 파일). 단일차분이 정확히 0 이므로
%      해 = 기준국 좌표, 상대 시계 = 0 이어야 한다 → 부호·기하·위성 짝짓기 오류를 잡는다.
%   3) 짧은 기선 SEJN → CNJU (약 18 km): SPP 대비 정확도 개선 확인 (기준: CNJU NGII 성과)

fprintf('test_dgnss_basic\n');
root = fileparts(fileparts(mfilename('fullpath')));

% ---- 1) NMF
llh = [36.5 * pi / 180, 127.3 * pi / 180, 100];
[w, t] = cal2gpst(2026, 12, 1, 0, 0, 0);
el = [90 30 15 5]' * pi / 180;
[mh, mw] = trop_nmf(w, t, llh, el);
fprintf('  NMF 건조 매핑 (90/30/15/5°): %.5f %.4f %.4f %.4f   (1/sin el: 1 %.4f %.4f %.4f)\n', mh, 1 ./ sin(el(2:4)));
fprintf('  NMF 습윤 매핑 (90/30/15/5°): %.5f %.4f %.4f %.4f\n', mw);
check(abs(mh(1) - 1) < 1e-12 && abs(mw(1) - 1) < 1e-12, 'NMF: 천정에서 매핑 = 1');
check(all(mh(2:4) < 1 ./ sin(el(2:4))) && mh(4) > 9 && mh(4) < 11, 'NMF: 낮은 고도각에서 1/sin el 보다 작음 (5° 에서 9~11)');

% ---- 2) 제로 기선
if ~isfile(fullfile(root, 'data', 'raw', 'daily', 'SEJN00KOR_R_20263350000_01D_30S_MO.crx'))
    fprintf('  [skip] 데이터 없음\n'); return;
end
cfg = load_config('config/sejn_cnju_dgnss_lsq.json', root);
cfg.data.obs = cfg.data.base_obs;
cfg.data.ref_xyz = cfg.data.base_xyz;
cfg.output.name = '';
[sol, ~, aux] = run_positioning(cfg);
v = sol.valid;
d = sol.x(v, :) - cfg.data.base_xyz(:)';
fprintf('  제로 기선 (SEJN-SEJN): 유효 %d / %d epoch, 위치 차 최대 %.2e m, 상대 시계 최대 %.2e m\n', ...
    sum(v), numel(v), max(sqrt(sum(d.^2, 2))), max(abs(sol.clk(v))));
check(sum(v) == numel(v) && max(sqrt(sum(d.^2, 2))) < 1e-4 && max(abs(sol.clk(v))) < 1e-4, ...
    '제로 기선: 해 = 기준국 좌표, 상대 시계 = 0 (< 0.1 mm)');
check(all(sol.q(v) == 4), 'DGNSS 해의 품질 코드 = 4 (RTKLIB DGPS)');

% ---- 3) 짧은 기선 SEJN → CNJU
cfg = load_config('config/sejn_cnju_dgnss_lsq.json', root);
cfg.output.name = '';
[sol, res, aux] = run_positioning(cfg);
ref = cfg.data.ref_xyz(:)';
enu = enu_errors(sol, ref);
S = error_stats(enu(sol.valid, :));
bl = norm(ref - cfg.data.base_xyz(:)');
cs = load_config('config/sejn_spp_lsq.json', root);
cs.data.obs = cfg.data.obs; cs.data.ref_xyz = ref; cs.output.name = '';
sp = run_positioning(cs);
Sp = error_stats(enu_errors(sp, ref));
fprintf('  SEJN → CNJU 기선 %.1f km, 유효 %d / %d epoch, 평균 위성 %.1f\n', bl / 1e3, sum(sol.valid), numel(sol.valid), mean(sol.ns(sol.valid)));
fprintf('              E평균  N평균  U평균   E_RMS  N_RMS  U_RMS  H_RMS  H_95\n');
fprintf('  CNJU SPP   %+6.2f %+6.2f %+6.2f  %5.2f  %5.2f  %5.2f  %5.2f  %5.2f\n', Sp.E.mean, Sp.N.mean, Sp.U.mean, ...
    Sp.E.rms, Sp.N.rms, Sp.U.rms, Sp.H.rms, Sp.H.p95);
fprintf('  CNJU DGNSS %+6.2f %+6.2f %+6.2f  %5.2f  %5.2f  %5.2f  %5.2f  %5.2f\n', S.E.mean, S.N.mean, S.U.mean, ...
    S.E.rms, S.N.rms, S.U.rms, S.H.rms, S.H.p95);
fprintf('  단일차분 잔차 RMS %.3f m (예측 σ 평균 %.3f m), vᵀWv/(m-4) 평균 %.3f\n', ...
    sqrt(mean(res.v.^2)), mean(res.sigma), sum(sol.ssr(sol.valid)) / sum(sol.dof(sol.valid)));
ue = enu_errors(sp, ref); ud = enu(sol.valid, 3);
fprintf('  |U| 중앙값: SPP %.2f m → DGNSS %.2f m,  |U| > 5 m epoch: SPP %d, DGNSS %d (최대 %.1f m)\n', ...
    pctl(abs(ue(sp.valid, 3)), 50), pctl(abs(ud), 50), sum(abs(ue(sp.valid, 3)) > 5), sum(abs(ud) > 5), max(abs(ud)));
% RMS 는 소수의 이상치 epoch(CNJU 저고도 위성 다중경로)에 좌우되므로 판정은 평균·중앙값으로 한다
check(abs(S.U.mean) < 0.5 && pctl(abs(ud), 50) < pctl(abs(ue(sp.valid, 3)), 50) / 2, ...
    'DGNSS: 높이 편향 |평균| < 0.5 m, |U| 중앙값이 SPP 의 절반 미만');
check(S.H.rms < Sp.H.rms, 'DGNSS: 수평 RMS 가 SPP 보다 작음');

% ---- 4) χ² 검사 (lsq.validate = true, DGNSS 설정 기본값)
%   해를 구한 뒤 vᵀWv > χ²(1−α, m−4) 이면 그 epoch 는 무효 (stat 'chi2'), GDOP > max_gdop 이면 'gdop'.
%   RTKLIB pntpos valsol 과 같은 검사를 DGNSS 해 자체에 적용 (RTKLIB DGPS 는 DGPS 해를 검사하지 않음).
nchi = sum(strcmp(sol.stat, 'chi2')); ngd = sum(strcmp(sol.stat, 'gdop'));
% (무효 epoch 는 위치를 저장하지 않으므로 오차는 유효 epoch 만 본다)
%   위성 단위 FDE(cfg.fde, 기본 wtest)가 먼저 이상 위성을 빼므로, χ² 로 무효가 되는 epoch 는 거의 없다 (7.8).
fprintf('  χ² 검사: validate=%d, 무효 chi2 %d / gdop %d epoch (%.1f%%), 유효 epoch |U| 최대 %.1f m, FDE(%s) 제외 위성 %d\n', ...
    cfg.lsq.validate, nchi, ngd, 100 * (nchi + ngd) / numel(sol.valid), max(abs(ud)), cfg.fde.method, sum(sol.n_excl));
check(cfg.lsq.validate && (nchi + ngd) / numel(sol.valid) < 0.05 && max(abs(ud)) < 10 && ...
    (~strcmp(cfg.fde.method, 'none') || nchi > 0), ...
    'χ² 검사 기본 on: 무효 epoch < 5%%, 유효 epoch |U| 최대 < 10 m');
end
