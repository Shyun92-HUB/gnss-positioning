function test_bancroft()
% TEST_BANCROFT  Bancroft 닫힌 해와 LSQ 초기값으로의 사용 검증.
%   1) 합성(잡음 없음, Sagnac 포함): N = 4, 8 에서 참값 복원, 두 근 중 지구 표면 근 선택
%   2) 합성(잡음 σ): Bancroft 오차가 같은 데이터의 LSQ(같은 가중) 오차와 비슷한 크기인지 (몬테카를로)
%   3) SEJN 실데이터 첫 epoch: Bancroft 해의 오차 (대기 무시 → 수~수십 m 예상), LSQ 반복 횟수 비교
%   4) 하루 전체: lsq.init = 'zero' 와 'bancroft' 의 최종 해가 같은지 (SPP, DGNSS)

fprintf('test_bancroft\n');
root = fileparts(fileparts(mfilename('fullpath')));
C = gnss_const();
r_true = [-3110081.533, 4082094.098, 3775023.595];   % SEJN
b_true = 1.2e5;                                       % c·dtr = 120 km (≈ 0.4 ms)

% ---- 1) 잡음 없음
rng(1);
for N = [4 8]
    [rs, P] = synth(r_true, b_true, N, C);
    [x, info] = bancroft(rs, P);
    e = norm(x(1:3)' - r_true); eb = abs(x(4) - b_true);
    other = info.roots(3 - info.pick, :);
    fprintf('  N=%d: 위치 오차 %.2e m, 시계 오차 %.2e m | 고른 근 |r| = %.1f km, 다른 근 |r| = %.1f km\n', ...
        N, e, eb, norm(x(1:3)) / 1e3, norm(other(1:3)) / 1e3);
    check(e < 1e-4 && eb < 1e-4, 'N=%d 잡음 없음: 참값 복원 (위치·시계 < 0.1 mm)', N);
end

% ---- 2) 잡음 있음
sig = 3; T = 500; eB = zeros(T, 1); eL = eB;
for t = 1:T
    [rs, P, rs_rx] = synth(r_true, b_true, 8, C);
    P = P + sig * randn(size(P));
    xb = bancroft(rs, P);
    eB(t) = norm(xb(1:3)' - r_true);
    xl = gn(rs_rx, P, xb);                % 같은 데이터, 등가중 Gauss–Newton (최적 해)
    eL(t) = norm(xl(1:3)' - r_true);
end
fprintf('  잡음 σ=%g m, N=8, %d회: 3D 오차 RMS  Bancroft %.2f m,  LSQ %.2f m  (비 %.3f)\n', ...
    sig, T, sqrt(mean(eB.^2)), sqrt(mean(eL.^2)), sqrt(mean(eB.^2) / mean(eL.^2)));
check(sqrt(mean(eB.^2)) < 1.5 * sqrt(mean(eL.^2)), '잡음 있음: Bancroft 오차 RMS 가 LSQ 의 1.5배 이내 (초기값으로 충분)');

% ---- 3), 4) 실데이터
if ~isfile(fullfile(root, 'data', 'raw', 'daily', 'SEJN00KOR_R_20263350000_01D_30S_MO.crx'))
    fprintf('  [skip] 데이터 없음\n'); return;
end
cfg = load_config('config/sejn_spp_lsq.json', root); cfg.output.name = '';
nav = read_rinex_nav(fullfile(root, cfg.data.nav));
obs = read_rinex_obs(fullfile(root, cfg.data.obs), struct('systems', 'G', 'codes', {{'C1C'}}));
r = obs.epoch_idx == obs.epoch_idx(1);
w = obs.ep_week(obs.epoch_idx(1)); tw = obs.ep_tow(obs.epoch_idx(1));
sv = sat_posclk(w, tw, obs.sat(r), obs.val(r, 1), nav);
P = obs.val(r, 1); k = sv.ok & isfinite(P);
[xb, ib] = bancroft(sv.rs(k, :), P(k) + C.c * sv.dts(k));
d = xb(1:3)' - cfg.data.ref_xyz(:)';
llh = ecef2llh(cfg.data.ref_xyz(:)'); Rn = rot_ecef2enu(llh(1), llh(2));
fprintf('  SEJN 첫 epoch: 위성 %d개 (고도각 마스크 전), Bancroft 오차 ENU [%+.1f %+.1f %+.1f] m (3D %.1f m), 다른 근 |r| = %.0f km\n', ...
    sum(k), Rn * d', norm(d), norm(ib.roots(3 - ib.pick, 1:3)) / 1e3);
check(norm(d) < 100, 'SEJN 첫 epoch: Bancroft 해 오차 < 100 m (대기·TGD 무시, 저고도 위성 포함)');

out = struct();
for mode = {'spp', 'dgnss'}
    if strcmp(mode{1}, 'spp'), c0 = cfg; else, c0 = load_config('config/sejn_cnju_dgnss_lsq.json', root); c0.output.name = ''; end
    cz = c0; cz.lsq.init = 'zero';     evalc('sz = run_positioning(cz);');
    cb = c0; cb.lsq.init = 'bancroft'; evalc('sb = run_positioning(cb);');
    v = sz.valid & sb.valid;
    dmax = max(sqrt(sum((sz.x(v, :) - sb.x(v, :)).^2, 2)));
    i1 = find(sz.iter > 0, 1);
    fprintf('  %-5s 첫 epoch 반복: zero %d회 → bancroft %d회 | 하루 유효 epoch zero %d, bancroft %d | 최종 해 최대 차이 %.1e m\n', ...
        upper(mode{1}), sz.iter(i1), sb.iter(i1), sum(sz.valid), sum(sb.valid), dmax);
    check(isequal(sz.valid, sb.valid) && dmax < 1e-3 && sb.iter(i1) < sz.iter(i1), ...
        '%s: 초기값만 바뀌고 최종 해는 같음 (< 1 mm), 첫 epoch 반복 횟수 감소', upper(mode{1}));
end
end

% ------------------------------------------------------------------------
function [rs_tx, P, rs_rx] = synth(r, b, N, C)
% 수신기 r 위에서 고도각 15° 이상인 위성 N 개 (궤도 반지름 26560 km), 의사거리 = 기하거리 + b
llh = ecef2llh(r); R = rot_ecef2enu(llh(1), llh(2));
rs_rx = zeros(N, 3); rs_tx = rs_rx; P = zeros(N, 1);
for i = 1:N
    az = 2 * pi * rand; el = (15 + 75 * rand) * pi / 180;
    u = R' * [cos(el) * sin(az); cos(el) * cos(az); sin(el)];   % ENU → ECEF 단위벡터
    % |r + ρ u| = 26560 km 인 ρ
    bq = 2 * r * u; cq = r * r' - 26560e3^2;
    rho = (-bq + sqrt(bq^2 - 4 * cq)) / 2;
    rs_rx(i, :) = r + rho * u';
    tau = rho / C.c; th = -C.omega_e * tau;       % 수신 시각 ECEF → 송신 시각 ECEF (반대 회전)
    rs_tx(i, :) = [cos(th) * rs_rx(i, 1) + sin(th) * rs_rx(i, 2), -sin(th) * rs_rx(i, 1) + cos(th) * rs_rx(i, 2), rs_rx(i, 3)];
    P(i) = rho + b;
end
end

function x = gn(rs, P, x)
% 등가중 Gauss–Newton (수신 시각 ECEF 위성 위치 사용 → Sagnac 이 이미 반영된 기하)
for it = 1:10
    d = rs - x(1:3)'; rho = sqrt(sum(d.^2, 2));
    H = [-d ./ rho, ones(size(rho))];
    dx = H \ (P - rho - x(4));
    x = x + dx;
    if norm(dx) < 1e-6, break; end
end
end
