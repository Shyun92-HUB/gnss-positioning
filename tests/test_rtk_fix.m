function test_rtk_fix()
% TEST_RTK_FIX  RTK 모호정수 고정 (rtk_fix: LAMBDA + ratio, 고정해 잔차 검사, continuous / fix-and-hold).
%
% 합성 데이터 (tests/rtk_synth.m, test_rtk_float 과 같은 생성기, 2 시간 30 s, 기선 2.7 km):
%   고정한 epoch 마다 고정 정수 = 참 이중차분 정수인지(잘못된 고정 수), 첫 고정까지 시간, 고정률,
%   고정해 / float 해 오차를 본다.
% 1) L1+L2 정지 continuous   2) L1 정지 continuous   3) L1+L2 이동 continuous
% 4) L1+L2 정지 fix-and-hold  5) L1+L2 정지 + 슬립(LLI 없음) fix-and-hold
% 6) ratio 임계값을 매우 크게 → 고정 0 (검정이 실제로 막는지)
% 7) 실데이터 미리보기 SEJN→CNJU 18.3 km (L1+L2, 하루): 고정률·NGII 성과 대비 오차 (검사 없음, 7단계에서 분석)

fprintf('test_rtk_fix\n');
root = fileparts(fileparts(mfilename('fullpath')));
fobs = fullfile(root, 'data', 'raw', 'daily', 'SEJN00KOR_R_20263350000_01D_30S_MO.crx');
if ~isfile(fobs), fprintf('  [skip] 데이터 없음\n'); return; end
C = gnss_const();
nav = read_rinex_nav(fullfile(root, 'data', 'raw', 'daily', 'BRDC00IGS_R_20263350000_01D_MN.rnx'));
tpl = read_rinex_obs(fobs, struct('systems', 'G', 'codes', {{'C1C', 'S1C', 'L1C', 'C2W', 'S2W', 'L2W'}}));
nep = 240;
tpl = cut_epochs(tpl, 1:nep);
xb = tpl.header.approx_xyz(:)';
llh = ecef2llh(xb); Rn = rot_ecef2enu(llh(1), llh(2));
xr0 = xb + (Rn' * [1500; -2200; 30])';
rng(21);
N = randi([-200000, 200000], 32, 2, 2);
lam = [C.lambda_L1, C.lambda_L2];
cfg0 = load_config('', root);
cfg0.mode = 'rtk'; cfg0.data.base_xyz = xb;
cfg0.rtk.slip_gf_m = 0.16;                 % 합성 위상 잡음이 보수적 가중치 모델과 같음 (test_rtk_float 주석)
static_pos = @(j) xr0;
move_pos = @(j) xr0 + (Rn' * ([1; 0.3; 0] * 30 * (j - 1)))';
ob_b = rtk_synth(tpl, @(j) xb, nav, cfg0, N(:, :, 2), lam, []);
ob_r = rtk_synth(tpl, static_pos, nav, cfg0, N(:, :, 1), lam, []);
ob_m = rtk_synth(tpl, move_pos, nav, cfg0, N(:, :, 1), lam, []);
slip = struct('sat', 10, 'j0', nep / 2, 'dn', [3 1]);
ob_s = rtk_synth(tpl, static_pos, nav, cfg0, N(:, :, 1), lam, slip);

fprintf('  경우                    첫 고정   고정률(첫 고정 후)  잘못된 고정  ratio 중앙값  고정해 3D RMS  float 3D RMS (같은 epoch)  hold\n');
R1 = run_case('L1+L2 정지 continuous', cfg0, 'dual', 'static', 'continuous', ob_r, ob_b, nav, static_pos, N, []);
R2 = run_case('L1 정지 continuous', cfg0, 'single', 'static', 'continuous', ob_r, ob_b, nav, static_pos, N, []);
R3 = run_case('L1+L2 이동 continuous', cfg0, 'dual', 'kinematic', 'continuous', ob_m, ob_b, nav, move_pos, N, []);
R4 = run_case('L1+L2 정지 hold', cfg0, 'dual', 'static', 'fix_and_hold', ob_r, ob_b, nav, static_pos, N, []);
R5 = run_case('L1+L2 슬립 hold', cfg0, 'dual', 'static', 'fix_and_hold', ob_s, ob_b, nav, static_pos, N, slip);
c6 = cfg0; c6.rtk.ar_ratio = 1e6;
R6 = run_case('ratio 1e6 (고정 불가)', c6, 'dual', 'static', 'continuous', ob_r, ob_b, nav, static_pos, N, []);

check(all([R1.nwrong, R2.nwrong, R3.nwrong, R4.nwrong, R5.nwrong] == 0), '모든 경우 잘못된 고정 0 (고정 정수 = 참 이중차분 정수)');
check(R1.rate > 0.9 && R3.rate > 0.9 && R4.rate > 0.9, 'L1+L2 (정지·이동·hold): 첫 고정 후 고정률 > 90 %%');
check(R1.rms_fix < 0.5 * R1.rms_float && R1.rms_fix < 0.01, 'L1+L2 정지: 고정해 3D RMS < 1 cm 이고 같은 epoch float 의 절반 미만');
check(R1.ttff <= R2.ttff, 'L1+L2 의 첫 고정이 L1 단일보다 빠르거나 같음');
check(R4.rate >= R1.rate && R4.nhold > 0, 'fix-and-hold: 고정률 ≥ continuous, 가상 측정 적용 epoch 있음');
check(R5.refix && R5.nwrong == 0, '슬립(LLI 없음) 후: 재시작한 위성 포함해 다시 올바르게 고정');
check(R6.nfix == 0 && R6.ratio_med < 1e6, 'ratio 임계값을 못 넘으면 고정하지 않음 (float 유지)');

% ---- 7) 실데이터 미리보기
c7 = load_config('config/sejn_cnju_dgnss_lsq.json', root);
c7.mode = 'rtk'; c7.freq_mode = 'dual'; c7.signals.G = {'C1C'; 'C2W'}; c7.output.name = '';
for dyn = {'static', 'kinematic'}
    c7.rtk.dynamics = dyn{1};
    tic; s7 = run_positioning(c7); t7 = toc;
    ref = c7.data.ref_xyz(:)';
    llr = ecef2llh(ref); Rr = rot_ecef2enu(llr(1), llr(2));
    e = (s7.x - ref) * Rr';
    fx = s7.q == 1; fl = s7.q == 2;
    fprintf('  실데이터 SEJN→CNJU 18.3 km L1+L2 %-9s (%.0f s): fix %d / float %d / 전체 %d, ratio 중앙값 %.2f\n', ...
        dyn{1}, t7, sum(fx), sum(fl), numel(s7.q), median(s7.ratio(isfinite(s7.ratio))));
    pr('fix', e(fx, :)); pr('float', e(fl, :));
end
fprintf('  (참고) 이 실행은 sejn_cnju_dgnss_lsq 설정의 기본값: rtk.ant_corr = none, rtk.iono = auto (18 km < 20 km → 꺼짐).\n');
fprintf('         안테나 보정·전리층 추정을 켠 결과는 test_rtk_rtklib (_ant, _ion 경우) 참조\n');
end

% ========================================================================
function R = run_case(name, cfg0, fm, dyn, arm, ob_r, ob_b, nav, posf, N, slip)
cfg = cfg0;
cfg.freq_mode = fm; cfg.rtk.dynamics = dyn; cfg.rtk.ar_mode = arm;
if strcmp(fm, 'dual'), cfg.signals.G = {'C1C'; 'C2W'}; else, cfg.signals.G = 'C1C'; end
if strcmp(dyn, 'kinematic'), cfg.ekf.q_acc_h = 1e-4; cfg.ekf.q_acc_v = 1e-4; end
sp = signal_plan(cfg);
sol = run_rtk(cfg, ob_r, ob_b, nav, sp);
cf = cfg; cf.rtk.ar_enable = false;
solf = run_rtk(cf, ob_r, ob_b, nav, sp);
ne = numel(sol.tow);
truth = cell2mat(arrayfun(@(j) posf(j), (1:ne)', 'uni', 0));
nt = N(:, :, 1) - N(:, :, 2);
fx = find(sol.q == 1);
nwrong = 0;
for k = fx'
    fi = sol.fix{k};
    ntk = nt;
    if ~isempty(slip) && k >= slip.j0, ntk(slip.sat, :) = ntk(slip.sat, :) + slip.dn; end
    tr = ntk(sub2ind(size(ntk), fi.sat, fi.freq)) - ntk(sub2ind(size(ntk), fi.ref(:) .* ones(size(fi.sat)), fi.freq));   % ref: 행별 기준 위성
    nwrong = nwrong + ~isequal(round(fi.T * tr), fi.N);      % 고정한 정수 조합 T·DD (전체 고정이면 T = I)
end
R.nfix = numel(fx); R.nwrong = nwrong;
if isempty(fx), R.ttff = Inf; R.rate = 0; else, R.ttff = (fx(1) - 1) * 0.5; R.rate = numel(fx) / (ne - fx(1) + 1); end
e3 = sqrt(sum((sol.x - truth).^2, 2)); e3f = sqrt(sum((solf.x - truth).^2, 2));
R.rms_fix = sqrt(mean(e3(fx).^2)); R.rms_float = sqrt(mean(e3f(fx).^2));
R.ratio_med = median(sol.ratio(isfinite(sol.ratio)));
R.nhold = sum(sol.hold);
R.refix = ~isempty(slip) && any(arrayfun(@(k) any(sol.fix{k}.sat == slip.sat), fx(fx > slip.j0 + 2)));
fprintf('  %-22s %6.1f 분   %8.3f          %4d        %8.1f     %9.4f m      %9.4f m               %d\n', name, R.ttff, ...
    R.rate, R.nwrong, R.ratio_med, R.rms_fix, R.rms_float, R.nhold);
end

function pr(lbl, e)
if isempty(e), fprintf('      %-5s 없음\n', lbl); return; end
fprintf('      %-5s n=%4d  평균 E/N/U %+.3f %+.3f %+.3f m,  RMS E/N/U %.3f %.3f %.3f m\n', lbl, size(e, 1), ...
    mean(e), sqrt(mean(e.^2)));
end

function ob = cut_epochs(ob, keep)
rows = ismember(ob.epoch_idx, keep);
ob.ep_week = ob.ep_week(keep); ob.ep_tow = ob.ep_tow(keep);
fn = {'epoch_idx', 'week', 'tow', 'sys', 'prn', 'sat', 'val', 'lli', 'ssi'};
for k = 1:numel(fn)
    if isfield(ob, fn{k}), ob.(fn{k}) = ob.(fn{k})(rows, :); end
end
end
