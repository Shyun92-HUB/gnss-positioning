function test_rtk_1s()
% TEST_RTK_1S  1 s 자료 RTK: LLI 확인(slip_lli = 'verify')과 시간 상관 오차 보정(err_corr_s).
%
% 자료: SEJN(기준) → CNJU(이동국 위치, 18 km), 2026-12-01 00~03 h GPST, 시간별 1 s 파일 3개씩 (10,800 epoch)
% 경우: L1+L2, 정지, 전리층 추정 (rtk_rtklib_cases 의 sejn_cnju_rtk_dual_static_ion 과 같은 설정)
%   (a) 기본값 1 s:  slip_lli = 'verify', err_corr_s = 'auto' → 정지 30 s → 표준편차 × √30
%   (b) 같은 자료를 30 s 로 솎음 (기본값; Δt = 30 s ≥ τ_c 이므로 배수 1)
%   (c) 1 s, RTKLIB 과 같은 처리 (slip_lli = 'reset', err_corr_s = 0)
% 진단 배경 (2026-12-15, 6 경우):
%   (c) 처럼 처리하면 1 s 고정률이 같은 자료를 30 s 로 솎았을 때보다 낮았다 (RTKLIB 1 s 도 같음).
%   다중경로 등 시간 상관 오차를 1 s 마다 독립 측정으로 받아 float 해가 과신하기 때문 → τ_c 보정.
%   약한 위성에서 L2 가 몇 초 끊겼다 LLI 표시와 함께 돌아오는 일이 잦아 모호정수가 자주 재시작 → verify.
% 확인:
%   1) 세 경우 모두 오고정 0 (고정해 3D 오차 > 0.15 m, 국토지리정보원 고시 좌표 기준)
%   2) 배수: (a) √30, (b) 1.  이동 모드 'auto' 는 1 (err_corr_kin_s = 0, 측정에 바로 반응)
%   3) (a) 고정률 ≥ (b) 고정률,  (a) ≥ (c) + 5 %p
%   4) (a) 모호정수 재시작 < (c) 재시작 (LLI 표시를 GF·MW 로 확인해 유지)

fprintf('test_rtk_1s\n');
root = fileparts(fileparts(mfilename('fullpath')));
hd = fullfile(root, 'data', 'raw', 'hourly');
hf = @(st) fullfile(hd, strcat(st, {'335a.26O', '335b.26O', '335c.26O'}));
if ~all(cellfun(@isfile, [hf('SEJN'), hf('CNJU')]))
    fprintf('  [skip] data/raw/hourly 에 SEJN·CNJU 1 s 파일이 없습니다.\n'); return;
end
C = rtk_rtklib_cases(root);
c0 = C(strcmp({C.name}, 'sejn_cnju_rtk_dual_static_ion')).cfg;
c0.data.obs = hf('CNJU'); c0.data.base_obs = hf('SEJN');
sp = signal_plan(c0); codes = reshape([sp.codes; sp.snr; sp.phase], 1, []);
o = read_rinex_obs(c0.data.obs, struct('systems', 'G', 'codes', {codes}));
b = read_rinex_obs(c0.data.base_obs, struct('systems', 'G', 'codes', {codes}));
nav = read_rinex_nav(fullfile(root, c0.data.nav));
ref = c0.data.ref_xyz(:)'; llr = ecef2llh(ref); Rr = rot_ecef2enu(llr(1), llr(2));

cR = c0; cR.rtk.slip_lli = 'reset'; cR.rtk.err_corr_s = 0;
runs = {'(a) 1 s 기본 (verify, τc auto)', c0, o, b;
        '(b) 30 s 솎음 (기본)', c0, decim(o, 30), decim(b, 30);
        '(c) 1 s RTKLIB 식 (reset, τc 0)', cR, o, b};
fprintf('  경우                              epoch  배수   fix%%  오고정  fix3D중앙  재시작  ratio중\n');
Rs = struct([]);
for k = 1:size(runs, 1)
    [sol, ~, aux] = run_rtk(runs{k, 2}, runs{k, 3}, runs{k, 4}, nav, sp);
    e3 = sqrt(sum(((sol.x - ref) * Rr').^2, 2)); fx = sol.q == 1;
    r = struct('fixp', 100 * mean(fx), 'wrong', sum(e3(fx) > 0.15), 'scale', aux.err_scale, ...
        'nreset', sum(sol.n_reset), 'e50', 1000 * median(e3(fx)), 'ratio', median(sol.ratio(isfinite(sol.ratio))));
    Rs = [Rs, r]; %#ok<AGROW>
    fprintf('  %-32s %6d  %4.2f  %5.1f  %6d  %7.1fmm  %6d  %6.1f\n', runs{k, 1}, numel(sol.tow), r.scale, ...
        r.fixp, r.wrong, r.e50, r.nreset, r.ratio);
end
fr = fullfile(root, 'data', 'rtklib', 'sejn_cnju_rtk_dual_static_ion_1s.pos');
if isfile(fr)
    q = read_rtklib_pos(fr);
    e3 = sqrt(sum(((q.x - ref) * Rr').^2, 2)); fx = q.q == 1;
    fprintf('  (참고) RTKLIB 2.4.3 1 s                   %6d        %5.1f  %6d  %7.1fmm\n', numel(q.tow), ...
        100 * mean(fx), sum(e3(fx) > 0.15), 1000 * median(e3(fx)));
end

% 이동 모드 'auto' 배수 (앞 10 분만)
ck = c0; ck.rtk.dynamics = 'kinematic';
[~, ~, auxk] = run_rtk(ck, first_n(o, 600), first_n(b, 600), nav, sp);

check(all([Rs.wrong] == 0), '세 경우 모두 오고정 0');
check(abs(Rs(1).scale - sqrt(30)) < 1e-9 && Rs(2).scale == 1 && auxk.err_scale == 1, ...
    '배수: 정지 1 s = √30, 30 s = 1, 이동 모드(auto) = 1');
check(Rs(1).fixp >= Rs(2).fixp && Rs(1).fixp >= Rs(3).fixp + 5, ...
    '1 s 기본 고정률 ≥ 30 s 솎음, ≥ RTKLIB 식 1 s + 5 %%p');
check(Rs(1).nreset < Rs(3).nreset, 'verify 로 모호정수 재시작 감소');
end

function o = decim(o, dt)
% epoch 솎기: tow 가 dt 의 배수인 epoch 만
ke = abs(mod(o.ep_tow + 1e-6, dt)) < 1e-3;
o = keep_epochs(o, ke);
o.header.interval = dt;
end

function o = first_n(o, n)
ke = false(numel(o.ep_tow), 1); ke(1:min(n, end)) = true;
o = keep_epochs(o, ke);
end

function o = keep_epochs(o, ke)
newi = zeros(numel(ke), 1); newi(ke) = 1:sum(ke);
kr = ke(o.epoch_idx);
o.ep_week = o.ep_week(ke); o.ep_tow = o.ep_tow(ke); o.ep_flag = o.ep_flag(ke);
o.epoch_idx = newi(o.epoch_idx(kr));
for f = {'week', 'tow', 'sys', 'prn', 'sat', 'val', 'lli', 'ssi'}
    o.(f{1}) = o.(f{1})(kr, :);
end
end

function check(ok, varargin)
if ok
    fprintf('  [ok] %s\n', sprintf(varargin{:}));
else
    error('test_rtk_1s:fail', 'FAIL: %s', sprintf(varargin{:}));
end
end
