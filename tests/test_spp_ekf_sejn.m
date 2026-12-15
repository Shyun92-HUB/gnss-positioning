function test_spp_ekf_sejn()
% TEST_SPP_EKF_SEJN  SEJN 하루 실데이터로 LSQ 와 EKF 변형들을 비교한다.
%
% 비교 (기준 좌표 = RINEX 헤더 근사좌표, 임시):
%   A  LSQ
%   B  EKF  PV, q_acc = 0.01 m²/s³, 시계 white  (config/sejn_spp_ekf.json, 첫 실행 기본)
%   C  EKF  PV, q_acc = 1e-6 m²/s³, 시계 allan (TCXO 계수)
%   D  EKF  static, q_pos = 1e-8 m²/s, 시계 allan
% 관찰 포인트:
%   - 과정잡음이 작을수록(정지 모델에 가까울수록) 시계열이 매끄러워진다 (σ_t 감소).
%   - 하지만 SPP 오차의 대부분은 수십 분~수 시간 상관된 편향(대기 잔차, 다중경로)이라
%     평균 편향은 그대로 남는다 → RMS 는 크게 줄지 않는다.
%   - 측정 분산 R(RTKLIB 모델)이 보수적이면 NIS/m ≪ 1, 반대로 Q 가 너무 작으면 필터가
%     과신해 NEES ≫ 3 이 된다.

fprintf('test_spp_ekf_sejn\n');
root = fileparts(fileparts(mfilename('fullpath')));
if ~isfile(fullfile(root, 'data', 'raw', 'daily', 'SEJN00KOR_R_20263350000_01D_30S_MO.crx'))
    fprintf('  [skip] 데이터 없음\n'); return;
end
cfgB = load_config('config/sejn_spp_ekf.json', root);
cfgA = load_config('config/sejn_spp_lsq.json', root);
cfgC = cfgB; cfgC.ekf.q_acc_h = 1e-6; cfgC.ekf.q_acc_v = 1e-6; cfgC.ekf.clock_model = 'allan';
cfgD = cfgB; cfgD.ekf.dynamics = 'static'; cfgD.ekf.clock_model = 'allan';
names = {'A LSQ', 'B EKF pv q=1e-2 white', 'C EKF pv q=1e-6 allan', 'D EKF static allan'};
cfgs = {cfgA, cfgB, cfgC, cfgD};

fprintf('  %-24s %6s %6s %6s %6s %6s %7s %7s %6s %7s %5s %5s\n', '방식', '가용%', 'H_rms', 'U_rms', ...
    'U_avg', 'U_std', 'H_95', 'σU평균', 'NEES', 'NIS/m', '재초', '게이트');
out = cell(1, 4);
for c = 1:4
    tic;
    [sol, ~, aux] = run_positioning(cfgs{c});
    t = toc;
    ref = aux.obs.header.approx_xyz;
    [enu, Penu, nees] = enu_errors(sol, ref);
    S = error_stats(enu);
    sU = sqrt(Penu(:, 3, 3));
    if strcmpi(cfgs{c}.estimator, 'ekf')
        nism = sum(sol.nis, 'omitnan') / sum(sol.nis_dof(~isnan(sol.nis)));
    else
        nism = sum(sol.ssr(sol.valid)) / sum(sol.dof(sol.valid));   % LSQ: vᵀWv / (m-4)
    end
    fprintf('  %-24s %6.1f %6.2f %6.2f %6.2f %6.2f %7.2f %7.2f %6.2f %7.3f %5d %5d  (%.1f s)\n', ...
        names{c}, 100 * mean(sol.valid), S.H.rms, S.U.rms, S.U.mean, S.U.std, S.H.p95, ...
        mean(sU, 'omitnan'), mean(nees, 'omitnan'), nism, sum(sol.reinit), sum(sol.nrej), t);
    out{c} = struct('S', S, 'sol', sol, 'aux', aux);
end
fprintf('  (NIS/m: EKF 는 ΣNIS/Σm, LSQ 는 ΣvᵀWv/Σ(m-4). 기대 1 / NEES 기대 3)\n');
if isfield(out{3}.aux, 'n_clkjump')
    fprintf('  시계 점프 검출: C %d회, D %d회\n', out{3}.aux.n_clkjump, out{4}.aux.n_clkjump);
end
vB = out{2}.sol.vel(out{2}.sol.valid, :);
fprintf('  B 추정 속도 크기: 중앙값 %.3f m/s,  C: %.4f m/s\n', median(sqrt(sum(vB.^2, 2))), ...
    median(sqrt(sum(out{3}.sol.vel(out{3}.sol.valid, :).^2, 2))));

for c = 1:4
    check(mean(out{c}.sol.valid) >= 0.99, '%s: 가용률 ≥ 99%%', names{c});
end
check(out{4}.S.U.std < out{1}.S.U.std && out{3}.S.U.std < out{1}.S.U.std, ...
    '정지/저잡음 EKF(C, D)의 수직 오차 산포가 LSQ 보다 작음 (평활 효과)');
check(out{2}.S.H.rms < 3 && out{2}.S.U.rms < 6, 'B(기본 설정): 수평 RMS < 3 m, 수직 RMS < 6 m');
end
