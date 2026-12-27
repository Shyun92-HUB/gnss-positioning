function test_ppp_models()
% TEST_PPP_MODELS  PPP 오차 모델: OSB 코드 Bias, 달 위치, 고체조석, 위상 wind-up.
fprintf('test_ppp_models\n');
root = fileparts(fileparts(mfilename('fullpath')));
C = gnss_const();
a1 = C.f_L1^2 / (C.f_L1^2 - C.f_L2^2); a2 = -C.f_L2^2 / (C.f_L1^2 - C.f_L2^2);

% ---------- 1) OSB
fb = fullfile(root, 'data', 'products', 'COD0OPSFIN_20263350000_01D_01D_OSB.BIA');
if isfile(fb)
    bs = read_bias_sinex(fb);
    ic = @(s) find(strcmp(bs.code, s));
    fprintf('  OSB: 모드 %s, GPS 위성 시계 기준 "%s", 관측 %d종 (%s), 중복 %d\n', bs.mode, bs.clk_ref, numel(bs.code), ...
        strjoin(bs.code, ' '), bs.ndup);
    sb = fieldnames(bs.clk_ref_by);
    for q = 1:numel(sb), fprintf('    시계 기준 %s: %s\n', sb{q}, bs.clk_ref_by.(sb{q})); end
    check(isfield(bs.clk_ref_by, 'E') && strcmp(bs.clk_ref_by.E, 'C1C C5Q') && all(isfinite(bs.val(sat_id('E', [2 3 4]), ic('C5Q')))), ...
        '다중 시스템 OSB: Galileo 시계 기준 C1C C5Q, E02~E04 C5Q Bias 있음');
    g32 = 1:32;                                           % GPS 위성 행 (bs.val 은 모든 시스템 위성번호)
    bW1 = bs.val(g32, ic('C1W')); bW2 = bs.val(g32, ic('C2W')); bC = bs.val(g32, ic('C1C'));
    ifb = a1 * bW1 + a2 * bW2;
    fprintf('  IF(C1W, C2W) OSB: 최대 |·| %.2f mm,  C1C − C1W: %+.2f ~ %+.2f m\n', 1e3 * max(abs(ifb)), min(bC - bW1), max(bC - bW1));
    check(strcmp(bs.mode, 'ABSOLUTE') && all(isfinite(bW1)) && max(abs(ifb)) < 1e-3, ...
        '32개 위성 OSB, C1W·C2W 의 IF 조합 = 0 (위성 시계 기준과 일치)');
    % 부호 확인: SUWN 실측 (C2W − C2X) 의 하루 중앙값(위성별) 과 OSB 차를 비교
    %   SUWN (RINEX 2.11, NetR9) 은 P1 이 없고 C2 (L2C → C2X), P2 (→ C2W) 가 있다.
    ob = read_rinex_obs(fullfile(root, 'data', 'raw', 'daily', 'SUWN3350.26o'), struct('systems', 'G', 'codes', {{'C2X', 'C2W'}}));
    d = ob.val(:, 2) - ob.val(:, 1);
    bC = bs.val(g32, ic('C2X')); bW1 = bW2;                % 아래 비교식에서 C1C → C2X, C1W → C2W 로 바꿔 씀
    m = nan(32, 1); nn = zeros(32, 1);
    for s = 1:32
        k = ob.sat == s & isfinite(d);
        nn(s) = sum(k); if nn(s) > 100, m(s) = median(d(k)); end
    end
    g = isfinite(m);
    pp = (bW1 - bC);                                      % 규약 "관측 = 참 + OSB" 이면 C2W − C2X = OSB(C2W) − OSB(C2X)
    e_p = (m(g) - pp(g)) - median(m(g) - pp(g));          % 수신기 공통 성분 제거
    e_m = (m(g) + pp(g)) - median(m(g) + pp(g));
    fprintf('  SUWN C2W − C2X (위성 %d, 일 중앙값) vs OSB 차: 규약대로 RMS %.3f m / 부호 반대 RMS %.3f m (OSB 차 RMS %.3f m)\n', ...
        sum(g), rms_(e_p), rms_(e_m), rms_(pp(g) - mean(pp(g))));
    check(rms_(e_p) < 0.1 && rms_(e_p) < 0.5 * rms_(e_m), 'OSB 부호: 관측 = 참값 + OSB (보정 = 관측 − OSB) 가 실측과 일치');
else
    fprintf('  [skip] OSB 파일 없음\n');
end

% ---------- 2) 달 위치: 일식·월식 (잘 알려진 사건)
[w, t] = cal2gpst(2024, 4, 8, 18, 18, 18);              % 개기일식 최대 18:17 UTC 무렵
ang = angle_(sun_pos_ecef(w, t), moon_pos_ecef(w, t));
[w2, t2] = cal2gpst(2025, 3, 14, 6, 59, 18);            % 개기월식 최대 06:58 UTC 무렵
ang2 = angle_(sun_pos_ecef(w2, t2), moon_pos_ecef(w2, t2));
[wd, td] = cal2gpst(2026, 12, 1, 0, 0, 0);
tt = td + (0:3600:31 * 86400)';
rm = vecnorm(moon_pos_ecef(wd * ones(size(tt)), tt), 2, 2);
fprintf('  지구 중심에서 본 태양–달 각: 2024-04-08 일식 %.2f°, 2025-03-14 월식 %.2f°,  2026-12 달 거리 %.0f ~ %.0f km\n', ...
    ang, ang2, min(rm) / 1e3, max(rm) / 1e3);
check(ang < 0.6 && ang2 > 179.4 && min(rm) > 355e6 && max(rm) < 407e6, ...
    '달 위치: 일식 때 태양과 겹치고(< 0.6°) 월식 때 반대(> 179.4°), 거리 355 000 ~ 407 000 km');

% ---------- 3) 고체조석
RE = 6378137.0; GMM = 4.902801e12; GME = 3.986004415e14; rmo = 3.84e8;
K2 = GMM / GME * RE^4 / rmo^3; K3 = K2 * RE / rmo;
rr0 = [RE 0 0];                                          % 적도, 경도 0 (2단계 항 sin2φ = 0)
d0 = tide_solid(rr0, [0 0 0], [rmo 0 0], 0);
d90 = tide_solid(rr0, [0 0 0], [0 rmo 0], 0);
h2 = 0.6078 + 0.0003;
fprintf('  달 천정: 반경 %.2f mm (식 K2 h2 + K3 h3 = %.2f mm),  달 수평선: 반경 %.2f mm (−K2 h2/2 = %.2f), 수평 %.3f mm\n', ...
    1e3 * d0(1), 1e3 * (K2 * h2 + K3 * 0.292), 1e3 * d90(1), -1e3 * K2 * h2 / 2, 1e3 * d90(2));
check(abs(d0(1) - (K2 * h2 + K3 * 0.292)) < 1e-6 && norm(d0(2:3)) < 1e-9 && abs(d90(1) + K2 * h2 / 2) < 1e-6, ...
    '고체조석 해석해: 천체 천정 = K2 h2 + K3 h3, 수평선 = −K2 h2 / 2');
xs = [-3062023.48960755, 4055447.72548554, 3841818.05791009];  % SUWN (IGS20)
llh = ecef2llh(xs); R = rot_ecef2enu(llh(1), llh(2));
tt = td + (0:300:86400 - 300)';
E = zeros(numel(tt), 3);
for i = 1:numel(tt)
    E(i, :) = (R * tide_solid(xs, sun_pos_ecef(wd, tt(i)), moon_pos_ecef(wd, tt(i)), gmst_gpst(wd, tt(i)))')';
end
fprintf('  SUWN 2026-12-01 조석 [cm]: U %+.1f ~ %+.1f (평균 %+.1f), N %+.1f ~ %+.1f, E %+.1f ~ %+.1f\n', ...
    100 * min(E(:, 3)), 100 * max(E(:, 3)), 100 * mean(E(:, 3)), 100 * min(E(:, 2)), 100 * max(E(:, 2)), 100 * min(E(:, 1)), 100 * max(E(:, 1)));
check(range(E(:, 3)) > 0.1 && range(E(:, 3)) < 0.7 && max(abs(E(:, 1:2)), [], 'all') < 0.15, ...
    'SUWN 하루 조석: 높이 변화 폭 10 ~ 70 cm, 수평 15 cm 이내 (일반적 크기)');

% ---------- 4) 위상 wind-up
rr = [RE 0 0]; rs = rr + [20e6 0 0];                    % 위성이 천정 (k = −x)
ez = -rs / norm(rs);
ph = zeros(37, 1); p = NaN;
for j = 0:36
    th = j * 10 * pi / 180;
    ex = cos(th) * [0 0 1] + sin(th) * [0 1 0];         % 위성을 자기 축(e_z)으로 θ 회전
    ey = cross(ez, ex);
    p = phase_windup(rs, rr, ex, ey, p); ph(j + 1) = p;
end
fprintf('  천정 위성을 자기 축으로 10°씩 회전: 0° %.4f, 60° %+.4f (θ/2π = %.4f), 360° 누적 %+.4f cycle\n', ...
    ph(1), ph(7), 60 / 360, ph(end));
check(abs(ph(1)) < 1e-12 && abs(abs(ph(7)) - 1 / 6) < 1e-9 && abs(abs(ph(end)) - 1) < 1e-9 && all(abs(diff(ph)) < 0.03), ...
    'wind-up: 위성 θ 회전 → θ/2π cycle, 한 바퀴 누적 1 cycle (연속 처리)');
% 실제 궤도: SUWN 하루 (CODE SP3, 5분)
pd = fullfile(root, 'data', 'products');
f3 = arrayfun(@(d) fullfile(pd, sprintf('COD0OPSFIN_2026%03d0000_01D_05M_ORB.SP3', d)), 334:336, 'UniformOutput', false);
if all(cellfun(@isfile, f3))
    sp = read_sp3(f3);
    pe = struct('sp3', sp, 'clk', []);
    jj = find(sp.ts >= time_diff(wd, td, sp.week(1), sp.tow(1)), 1) + (0:287);
    W = nan(numel(jj), 32); p = nan(32, 1);
    for q = 1:numel(jj)
        j = jj(q);
        rsj = peph_posclk(pe, (1:32)', sp.week(j), sp.tow(j));
        [~, el] = sat_azel(rsj, xs);
        [~, ex, ey] = sat_ant_off(rsj, sun_pos_ecef(sp.week(j), sp.tow(j)), zeros(32, 3, 1));
        v = el > 0 & all(isfinite(rsj), 2);
        p(~v) = NaN;
        if any(v), p(v) = phase_windup(rsj(v, :), xs, ex(v, :), ey(v, :), p(v)); end
        W(q, :) = p';
    end
    dW = abs(diff(W)); big = sum(dW(:) > 0.1);
    pr = max(W) - min(W);
    fprintf('  SUWN 하루 (고도 > 0°, 5분): 통과당 wind-up 변화 중앙값 %.2f, 최대 %.2f cycle;  5분에 0.1 cycle 넘게 변한 경우 %d 회 (yaw 회전 구간)\n', ...
        median(pr(isfinite(pr))), max(pr), big);
end
end

function a = angle_(u, v), a = acosd(max(-1, min(1, dot(u, v) / norm(u) / norm(v)))); end
function r = rms_(x), r = sqrt(mean(x.^2)); end
