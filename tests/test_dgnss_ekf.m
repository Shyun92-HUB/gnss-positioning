function test_dgnss_ekf()
% TEST_DGNSS_EKF  DGNSS EKF 검증: LSQ 와 정확도·평활·일관성 비교 (기준 = 이동국 NGII 성과).
%
% 비교 (모두 mode = dgnss, 상대 시계 white, χ² 검사 on 으로 LSQ 초기화):
%   A  LSQ                                   (config/<pair>_dgnss_lsq.json)
%   B  EKF pv,     q_acc = 0.01 m²/s³         (sejn_cnju_dgnss_ekf.json 과 같은 설정, 6개 기선)
%   D  EKF static, q_pos = 기본값 (정지 모델)   (SEJN→CNJU, SEJN→CHWN)
% 상대 시계를 white 로 두는 이유:
%   상태 c·(dtr_r − dtr_b) 는 두 수신기 발진기의 차라 물리 모델(Allan)이 두 배로 복잡하고, 시계 조정(steering)
%   점프도 두 수신기 것이 섞인다. 매 epoch 큰 분산으로 재추정(white)하면 측정에서 시계가 사실상 소거되어
%   RTKLIB 이중차분(시계 상태 없음)과 같은 정보 구조가 된다.
% 지표:
%   가용%, H_RMS, U_RMS, U 평균·표준편차 (평활 효과 = U 표준편차 감소), |U|>5 m epoch 수,
%   NEES (위치 3자유도, 기대 3), NIS/m (EKF: ΣNIS/Σm, LSQ: ΣvᵀWv/Σ(m−4), 기대 1), 게이팅 제외 위성 수
% 해석 포인트:
%   - 측정 R(RTKLIB 기본 가중)이 정상 epoch 에서 σ 로 약 2.2배 보수적 (LSQ vᵀWv/(m−4) ≈ 0.2, 7.6절)
%     → NIS/m 도 1 보다 작을 것.
%   - DGNSS 잔여 오차(다중경로)는 수 분~수십 분 상관 → 정지 모델 EKF 는 평활되지만 NEES 는 커질 수 있다.

fprintf('test_dgnss_ekf\n');
root = fileparts(fileparts(mfilename('fullpath')));
if ~isfile(fullfile(root, 'data', 'raw', 'daily', 'CNJU3350.26o'))
    fprintf('  [skip] 데이터 없음\n'); return;
end
e0 = load_config('config/sejn_cnju_dgnss_ekf.json', root);   % EKF 설정 원본
pairs = {'sejn_cnju', 'suwn_ansg', 'chwn_pusn', 'sejn_ansg', 'sejn_suwn', 'sejn_chwn'};
fprintf('  %-11s %-14s %6s %6s %6s %6s %6s %5s %6s %7s %6s %6s %5s %5s\n', '기선', '방식', '가용%', 'H_rms', 'U_rms', ...
    'U_avg', 'U_std', '>5m', '|U|max', 'NEES', 'NIS/m', '게이트', '무효', '재초');
R = struct();
for k = 1:numel(pairs)
    p = pairs{k};
    cA = load_config(['config/' p '_dgnss_lsq.json'], root); cA.output.name = '';
    cB = cA; cB.estimator = 'ekf'; cB.ekf = e0.ekf;
    runs = {cA, cB}; names = {'A LSQ', 'B EKF pv'};
    if any(strcmp(p, {'sejn_cnju', 'sejn_chwn'}))
        cD = cB; cD.ekf.dynamics = 'static';
        runs{end + 1} = cD; names{end + 1} = 'D EKF static'; %#ok<AGROW>
    end
    nm = upper(strrep(p, '_', '→'));
    for c = 1:numel(runs)
        evalc('sol = run_positioning(runs{c});');
        [enu, ~, nees] = enu_errors(sol, runs{c}.data.ref_xyz(:)');
        v = sol.valid;
        S = error_stats(enu(v, :));
        if strcmpi(runs{c}.estimator, 'ekf')
            nism = sum(sol.nis(v), 'omitnan') / sum(sol.nis_dof(v & ~isnan(sol.nis)));
        else
            nism = sum(sol.ssr(v)) / sum(sol.dof(v));
        end
        U = abs(enu(v, 3));
        nbad = sum(ismember(sol.stat, {'chi2', 'gdop', 'nis'}));      % χ²(LSQ) 또는 NIS(EKF) 로 무효
        fprintf('  %-11s %-14s %6.1f %6.2f %6.2f %+6.2f %6.2f %5d %6.1f %7.2f %6.3f %6d %5d %5d\n', ...
            ternary(c == 1, nm, ''), names{c}, 100 * mean(v), S.H.rms, S.U.rms, S.U.mean, S.U.std, ...
            sum(U > 5), max(U), mean(nees(v), 'omitnan'), nism, sum(sol.nrej), nbad, sum(sol.reinit));
        R(k).nbad(c) = nbad;
        R(k).S{c} = S; R(k).avail(c) = mean(v); R(k).names = names; R(k).nm = nm;
        R(k).nism(c) = nism; R(k).nees(c) = mean(nees(v), 'omitnan'); R(k).umax(c) = max(U);
    end
end
fprintf('  (NEES 기대 3, NIS/m 기대 1. 게이트 = 정규화 혁신 > gate_sigma(%g) 로 제외된 위성 수)\n', e0.ekf.gate_sigma);

for k = 1:numel(R)
    A = R(k).S{1}; B = R(k).S{2};
    check(R(k).avail(2) >= 0.99 && B.H.rms <= 1.2 * A.H.rms && B.U.rms <= 1.2 * A.U.rms, ...
        '%s: EKF pv 가용률 %.1f%% (≥ 99%%), H/U RMS 가 LSQ 의 1.2배 이내 (%.2f/%.2f vs %.2f/%.2f m)', ...
        R(k).nm, 100 * R(k).avail(2), B.H.rms, B.U.rms, A.H.rms, A.U.rms);
    if numel(R(k).S) >= 3
        D = R(k).S{3};
        check(D.U.std < A.U.std, '%s: 정지 모델 EKF 의 U 표준편차가 LSQ 보다 작음 (평활 효과, %.2f < %.2f m)', ...
            R(k).nm, D.U.std, A.U.std);
    end
end
end

function s = ternary(t, a, b)
if t, s = a; else, s = b; end
end
