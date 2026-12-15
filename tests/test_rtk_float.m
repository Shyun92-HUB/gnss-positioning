function test_rtk_float()
% TEST_RTK_FLOAT  RTK float (이중차분 측정 모델 + 모호정수 상태 관리 + EKF) 검증.
%
% 합성 데이터: 실제 SEJN 관측의 시각·위성 목록과 방송 궤도로 두 수신기의 코드·위상을 만든다.
%   P = ρ − c·dts + T + c·dtr + ε_P,  φ = (ρ − c·dts + T + c·dtr)/λ + N + ε_φ   (전리층 0, 단기선)
%   ε 분산 = 필터와 같은 모델 (a² + b²/sin²el, 코드 × eratio²) → 필터가 맞으면 NIS ~ χ², 오차 ~ P
%   참값: 이동국 위치, 정수 모호정수 N (수신기·위성·주파수별 무작위 정수), 수신기 시계 (epoch 마다 무작위)
% 1) L1 정지 2 h: 최종 오차, NEES, NIS 평균, LAMBDA 로 float DD 모호정수 → 참 정수
% 2) L1+L2 정지: 수렴 시간 비교
% 3) L1+L2 이동 (1 m/s 직선, kinematic = WNA): 오차 RMS
% 4) L1+L2 정지 + 사이클 슬립 (LLI 없이 L1 +3, L2 +1 cycle): GF/MW 검출 → 재시작, 최종 정수 정확
% 5) 실데이터 영기선 (이동국 = 기준국 = SEJN 같은 파일): 위치 = 기준국 좌표, 잔차 0

fprintf('test_rtk_float\n');
root = fileparts(fileparts(mfilename('fullpath')));
fobs = fullfile(root, 'data', 'raw', 'daily', 'SEJN00KOR_R_20263350000_01D_30S_MO.crx');
if ~isfile(fobs), fprintf('  [skip] 데이터 없음\n'); return; end
C = gnss_const();
nav = read_rinex_nav(fullfile(root, 'data', 'raw', 'daily', 'BRDC00IGS_R_20263350000_01D_MN.rnx'));
tpl = read_rinex_obs(fobs, struct('systems', 'G', 'codes', {{'C1C', 'S1C', 'L1C', 'C2W', 'S2W', 'L2W'}}));
nep = 240;                                          % 2 시간 (30 s)
tpl = cut_epochs(tpl, 1:nep);
xb = tpl.header.approx_xyz(:)';
llh = ecef2llh(xb); Rn = rot_ecef2enu(llh(1), llh(2));
d_enu = [1500, -2200, 30];                          % 기선 ≈ 2.7 km
xr0 = xb + (Rn' * d_enu(:))';
rng(11);
N = randi([-200000, 200000], 32, 2, 2);             % (위성, 주파수, 수신기) 정수 모호정수
cfg0 = load_config('', root);
cfg0.mode = 'rtk'; cfg0.output.name = '';
cfg0.data.base_xyz = xb;
% 합성 위상 잡음은 필터 가중치 모델(3 mm + 3 mm/sin el, RTKLIB 기본)과 같게 만든다 (NIS·NEES 일관성 검증용).
% 이 모델은 실제 위상 잡음보다 크게 보수적이라 (실데이터 GF 예측 잔차 95 % ≈ 10 mm, 합성은 고도 15° 에서 σ ≈ 40 mm)
% 기본 GF 임계값 0.05 m 로는 합성 데이터에서 오경보가 많다 → 합성 시험에서만 0.16 m (≈ 4σ, 15°)
cfg0.rtk.slip_gf_m = 0.16;
cfg0.rtk.ar_mode = 'off';                           % float 만 검증 (고정은 test_rtk_fix)
lam =[C.lambda_L1, C.lambda_L2];
fprintf('  합성: %d epoch (30 s), 기선 %.2f km, 잡음 = 필터 모델 (위상 a=b=%.0f mm, 코드 × %g)\n', nep, ...
    norm(d_enu) / 1e3, 1e3 * cfg0.weight.a, cfg0.weight.eratio);

% ---- 1) L1 정지, 2) L1+L2 정지
static_pos = @(j) xr0;
[ob_b, ~] = synth(tpl, @(j) xb, nav, cfg0, N(:, :, 2), lam, []);
[ob_r, ~] = synth(tpl, static_pos, nav, cfg0, N(:, :, 1), lam, []);
fprintf('  경우            수렴(3D<5cm 유지)  최종 3D 오차   NEES    평균 NIS/m   LAMBDA = 참값 (n, ratio)\n');
R1 = run_case('L1 정지', cfg0, 'single', 'static', ob_r, ob_b, nav, static_pos, N, Rn);
R2 = run_case('L1+L2 정지', cfg0, 'dual', 'static', ob_r, ob_b, nav, static_pos, N, Rn);
check(R1.err_end < 0.05 && R1.nees < 11.34 && abs(R1.nis - 1) < 0.15 && R1.amb_ok, ...
    'L1 정지: 최종 오차 < 5 cm, NEES < χ²(0.99,3), 평균 NIS/m ≈ 1 (±0.15), LAMBDA 정수 = 참값');
check(R2.err_end < 0.02 && R2.nees < 11.34 && abs(R2.nis - 1) < 0.15 && R2.amb_ok && R2.t_conv < R1.t_conv, ...
    'L1+L2 정지: 최종 오차 < 2 cm, NEES·NIS 일관, LAMBDA = 참값, 수렴이 L1 보다 빠름');

% ---- 3) L1+L2 이동 (동쪽 1 m/s 직선)
vel_enu = [1, 0.3, 0];
move_pos = @(j) xr0 + (Rn' * (vel_enu(:) * 30 * (j - 1)))';
[ob_m, ~] = synth(tpl, move_pos, nav, cfg0, N(:, :, 1), lam, []);
R3 = run_case('L1+L2 이동', cfg0, 'dual', 'kinematic', ob_m, ob_b, nav, move_pos, N, Rn);
check(R3.rms_last < 0.05 && R3.amb_ok, 'L1+L2 이동(kinematic): 마지막 1 시간 3D RMS < 5 cm, LAMBDA = 참값');

% ---- 4) 슬립 (LLI 없음): 위성 하나에 L1 +3, L2 +1 cycle (ΔGF 0.33 m, ΔMW 2 cycle → 검출)
slip = struct('sat', [], 'j0', nep / 2, 'dn', [3 1]);
s_used = mode_sat(tpl, nep / 2);
slip.sat = s_used;
[ob_s, ~] = synth(tpl, static_pos, nav, cfg0, N(:, :, 1), lam, slip);
[R4, sol4] = run_case('L1+L2 슬립', cfg0, 'dual', 'static', ob_s, ob_b, nav, static_pos, N, Rn, slip);
k = find(sol4.n_reset > 0);
fprintf('  슬립 위성 G%02d, 삽입 epoch %d → 모호정수 재시작 epoch: %s (재시작 수 %d)\n', s_used, slip.j0, ...
    mat2str(k(:)'), sum(sol4.n_reset));
check(any(k == slip.j0) && R4.err_end < 0.02 && R4.amb_ok, ...
    '슬립(LLI 없음)을 그 epoch 에 검출해 그 위성 모호정수 재시작, 최종 오차 < 2 cm, 정수 = 참값 (슬립 반영)');

% ---- 5) 실데이터 영기선
c5 = cfg0; c5.data.obs = fobs; c5.data.base_obs = fobs; c5.data.nav = fullfile(root, 'data', 'raw', 'daily', 'BRDC00IGS_R_20263350000_01D_MN.rnx');
c5.freq_mode = 'dual'; c5.signals.G = {'C1C'; 'C2W'}; c5.rtk.dynamics = 'static';
tic; [s5, r5] = run_positioning(c5); t5 = toc;
e5 = sqrt(sum((s5.x(s5.valid, :) - xb).^2, 2));
fprintf('  실데이터 영기선 (SEJN 같은 파일, L1+L2, %d epoch, %.0f s): 유효 %d, |위치 − 기준국| 최대 %.1e m, |잔차| 최대 %.1e m, 모호정수 재시작 %d\n', ...
    numel(s5.tow), t5, sum(s5.valid), max(e5), max(abs(r5.v)), sum(s5.n_reset));
check(sum(s5.valid) > 0.95 * sum(~strcmp(s5.stat, '')) && max(e5) < 1e-3 && max(abs(r5.v)) < 1e-6, ...
    '영기선: 해 > 95 %%, 위치 = 기준국 좌표 (< 1 mm), 이중차분 잔차 0');
end

% ========================================================================
function [R, sol] = run_case(name, cfg0, fm, dyn, ob_r, ob_b, nav, posf, N, Rn, slip)
if nargin < 11, slip = []; end
cfg = cfg0;
cfg.freq_mode = fm; cfg.rtk.dynamics = dyn;
if strcmp(fm, 'dual'), cfg.signals.G = {'C1C'; 'C2W'}; else, cfg.signals.G = 'C1C'; end
if strcmp(dyn, 'kinematic'), cfg.ekf.q_acc_h = 1e-4; cfg.ekf.q_acc_v = 1e-4; end
sp = signal_plan(cfg);
[sol, res, aux] = run_rtk(cfg, ob_r, ob_b, nav, sp);
ne = numel(sol.tow);
truth = cell2mat(arrayfun(@(j) posf(j), (1:ne)', 'uni', 0));
e = sol.x - truth;
e3 = sqrt(sum(e.^2, 2));
good = e3 < 0.05 & sol.valid;
kc = find(~good, 1, 'last');                  % 이 뒤로는 계속 < 5 cm
if isempty(kc), kc = 0; end
R.t_conv = kc * 30 / 60;                      % [min]
R.err_end = e3(end);
P = squeeze(sol.Pxyz(end, :, :));
R.nees = e(end, :) * (P \ e(end, :)');
v = sol.valid & sol.nis_dof > 0;
R.nis = sum(sol.nis(v)) / sum(sol.nis_dof(v));
half = (1:ne)' > ne / 2 & sol.valid;
R.rms_last = sqrt(mean(e3(half).^2));
% 마지막 epoch 의 float DD 모호정수 → LAMBDA → 참값 비교
sm = aux.sm; as = aux.as; x = aux.x; Pk = aux.P;
ref = sol.ref(end); nf = sm.nf;
nt = N(:, 1:nf, 1) - N(:, 1:nf, 2);           % 단일차분 참값
if ~isempty(slip)
    nt(slip.sat, :) = nt(slip.sat, :) + slip.dn(1:nf);
end
% 마지막 epoch 측정에 쓰인 위성만 (고도각 마스크 아래 위성은 상태가 초기화돼 있어도 측정이 없어 float 이 코드 수준)
used = unique(res.sat(res.epoch == ne & res.type == 1 & ~res.excluded));
act = false(size(as.act)); act(used, :) = as.act(used, :); act(ref, :) = false;
[si, fi] = find(act);
ja = sm.amb(sub2ind(size(sm.amb), si, fi)); jq = sm.amb(ref, fi)';
D = zeros(numel(si), sm.n);
D(sub2ind(size(D), (1:numel(si))', ja)) = 1;
D(sub2ind(size(D), (1:numel(si))', jq(:))) = -1;
a = D * x; Q = D * Pk * D'; Q = (Q + Q') / 2;
ntrue = nt(sub2ind(size(nt), si, fi)) - nt(sub2ind(size(nt), ref * ones(numel(si), 1), fi));
[F, s] = lambda_ils(a, Q, 2);
R.amb_ok = isequal(F(:, 1), ntrue);
R.ratio = s(2) / s(1);
fprintf('  %-12s %10.1f 분   %10.4f m  %7.2f   %8.3f      %d (%d개, %.1f)  |float−참| 최대 %.3f cycle, 재시작 %d (슬립 이동국 %d 기준국 %d)\n', ...
    name, R.t_conv, R.err_end, R.nees, R.nis, R.amb_ok, numel(a), R.ratio, max(abs(a - ntrue)), ...
    sum(sol.n_reset), aux.nslip.rover(5), aux.nslip.base(5));
end

function ob = cut_epochs(ob, keep)
rows = ismember(ob.epoch_idx, keep);
ob.ep_week = ob.ep_week(keep); ob.ep_tow = ob.ep_tow(keep);
fn = {'epoch_idx', 'week', 'tow', 'sys', 'prn', 'sat', 'val', 'lli', 'ssi'};
for k = 1:numel(fn)
    if isfield(ob, fn{k}), ob.(fn{k}) = ob.(fn{k})(rows, :); end
end
end

function [ob, truth] = synth(tpl, posf, nav, cfg, N, lam, slip)
% 합성 관측 (tests/rtk_synth.m, test_rtk_fix 와 공유)
ob = rtk_synth(tpl, posf, nav, cfg, N, lam, slip);
truth = [];
end

function s = mode_sat(tpl, j0)
% 슬립 넣을 위성: j0 전후 40 epoch 동안 계속 보이는 위성 중 번호가 가장 작은 것 (기준 위성일 수도 있음)
c = [];
for s = unique(tpl.sat)'
    e = tpl.epoch_idx(tpl.sat == s & isfinite(tpl.val(:, 1)));
    if all(ismember(j0 - 40:j0 + 40, e)), c(end + 1) = s; end %#ok<AGROW>
end
s = c(1);
end
