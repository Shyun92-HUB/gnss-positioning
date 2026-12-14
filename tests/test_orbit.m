function test_orbit()
% TEST_ORBIT  방송궤도력 위성 위치·시계 계산 검증 (2026-12-01 IGS BRDC, SEJN 관측)
%
%  1) 케플러 방정식 해의 잔차
%  2) 물리 법칙: 궤도 반경, vis-viva 속도 |v_I| = √(μ(2/r - 1/A)), 상대론 보정 크기
%  3) 궤도력 전환 연속성: 이웃한 두 궤도력(toe 2시간 차)으로 중간 시각을 각각 계산해 비교
%     → toe·주 처리, 섭동 보정 부호 오류가 있으면 수 km 차이가 난다
%  4) Sagnac 근사식 vs 정확한 회전 계산
%  5) 실측 점검: SEJN 첫 epoch 에서 P - ρ + c·(dts - TGD) 가 위성마다 거의 같아야 한다
%     (= 수신기 시계 c·dtr + 전리층 + 대류권, 위성 간 차이는 대기지연 차이 수 m~수십 m)

fprintf('test_orbit\n');
root = fileparts(fileparts(mfilename('fullpath')));
fnav = fullfile(root, 'data', 'raw', 'daily', 'BRDC00IGS_R_20263350000_01D_MN.rnx');
fobs = fullfile(root, 'data', 'raw', 'daily', 'SEJN00KOR_R_20263350000_01D_30S_MO.crx');
if ~isfile(fnav) || ~isfile(fobs)
    fprintf('  [skip] data/raw/daily 에 파일이 없습니다.\n');
    return;
end
C = gnss_const();
nav = read_rinex_nav(fnav);
eph = nav.eph;
week = 2447;

% ---- 1) 케플러 방정식
tows = 172800 + (0:900:86400)';            % 15분 간격 하루
sats = unique(eph.sat);
[S, T] = ndgrid(sats, tows);
S = S(:); T = T(:);
idx = select_eph(eph, S, week, T);
ok = idx > 0;
[rs, dts, rel, E] = eph2posclk(eph, idx, week, T);
k = idx(ok);
n = sqrt(C.mu_gps ./ eph.sqrtA(k).^6) + eph.deln(k);
M = eph.M0(k) + n .* time_diff(week, T(ok), eph.week(k), eph.toe(k));
res = E(ok) - eph.e(k) .* sin(E(ok)) - M;
fprintf('  위성 %d개 × %d 시각, 궤도력 선택 성공 %d/%d\n', numel(sats), numel(tows), sum(ok), numel(ok));
check(max(abs(res)) < 1e-12, '케플러 방정식 잔차 최대 %.1e rad', max(abs(res)));

% ---- 2) 물리 법칙
r = sqrt(sum(rs(ok, :).^2, 2));
check(all(r > 25.9e6 & r < 27.2e6), '궤도 반경 %.0f ~ %.0f km (A(1±e) 범위)', min(r) / 1e3, max(r) / 1e3);
dt = 1e-3;
rs2 = eph2posclk(eph, idx, week, T + dt);
vE = (rs2(ok, :) - rs(ok, :)) / dt;                          % ECEF 속도
vI = vE + C.omega_e * [-rs(ok, 2), rs(ok, 1), zeros(sum(ok), 1)];  % 관성계 속도 = v_E + ω × r
vv = sqrt(C.mu_gps * (2 ./ r - 1 ./ eph.sqrtA(k).^2));      % vis-viva
relv = max(abs(sqrt(sum(vI.^2, 2)) - vv) ./ vv);
fprintf('  ECEF 속도 %.2f ~ %.2f km/s, 관성 속도 %.3f ~ %.3f km/s, vis-viva 대비 최대 상대차 %.1e\n', ...
    min(sqrt(sum(vE.^2, 2))) / 1e3, max(sqrt(sum(vE.^2, 2))) / 1e3, min(vv) / 1e3, max(vv) / 1e3, relv);
check(relv < 1e-3, '관성 속도가 vis-viva 식과 일치 (차이는 섭동 보정 항 수준)');
fprintf('  상대론 보정 |Δt_rel| 최대 %.1f ns (= %.1f m), 위성 시계 |dts| 최대 %.3f ms\n', ...
    max(abs(rel(ok))) * 1e9, max(abs(rel(ok))) * C.c, max(abs(dts(ok))) * 1e3);
check(max(abs(rel(ok))) < 50e-9 && max(abs(rel(ok))) > 10e-9, ...
    '상대론 보정 크기 10~50 ns (F·e·√A, e ≤ 0.021)');

% ---- 3) 궤도력 전환 연속성
dpos = []; dclk = [];
for s = sats'
    j = find(eph.sat == s & eph.health == 0);
    [~, o] = sort(eph.toe(j) + 604800 * eph.week(j));
    j = j(o);
    for m = 1:numel(j) - 1
        a = j(m); b = j(m + 1);
        gap = time_diff(eph.week(b), eph.toe(b), eph.week(a), eph.toe(a));
        if gap <= 0 || gap > 4 * 3600, continue; end
        tm = eph.toe(a) + gap / 2;              % 두 궤도력의 중간 시각
        [ra, da] = eph2posclk(eph, a, eph.week(a), tm);
        [rb, db] = eph2posclk(eph, b, eph.week(a), tm);
        dpos(end + 1, 1) = norm(ra - rb); %#ok<AGROW>
        dclk(end + 1, 1) = abs(da - db);  %#ok<AGROW>
    end
end
fprintf('  궤도력 전환 %d쌍: 위치차 중앙값 %.2f m / 최대 %.2f m, 시계차 중앙값 %.2f ns / 최대 %.2f ns\n', ...
    numel(dpos), median(dpos), max(dpos), median(dclk) * 1e9, max(dclk) * 1e9);
check(median(dpos) < 1 && max(dpos) < 10, '이웃 궤도력 위치 연속 (방송궤도 정확도 수준)');
check(max(dclk) < 10e-9, '이웃 궤도력 시계 연속 (< 10 ns = 3 m)');

% ---- 4) Sagnac 근사 vs 정확한 회전
rr = [-3110081.5340, 4082094.0969, 3775023.5958];          % SEJN 헤더 근사좌표
rsx = rs(ok, :);
rho = geodist(rsx, rr);
tau = sqrt(sum((rsx - rr).^2, 2)) / C.c;
for it = 1:5                                                % 정확해: 회전 후 거리, τ 반복
    th = C.omega_e * tau;
    rot = [cos(th) .* rsx(:,1) + sin(th) .* rsx(:,2), -sin(th) .* rsx(:,1) + cos(th) .* rsx(:,2), rsx(:,3)];
    tau = sqrt(sum((rot - rr).^2, 2)) / C.c;
end
sag = rho - sqrt(sum((rsx - rr).^2, 2));
d_exact = abs(rho - tau * C.c);
fprintf('  Sagnac 보정 크기 최대 %.1f m, 정확한 회전 계산과의 차 최대 %.2f mm\n', max(abs(sag)), max(d_exact) * 1e3);
check(max(d_exact) < 1e-3, 'Sagnac 1차 근사 오차 < 1 mm');

% ---- 5) 실측 점검: SEJN 첫 epoch
o = read_rinex_obs(fobs, struct('systems', 'G', 'codes', {{'C1C'}}));
r1 = find(o.epoch_idx == 1);
P = o.val(r1, 1);
sv = sat_posclk(o.ep_week(1), o.ep_tow(1), o.sat(r1), P, nav);
[rho, ~] = geodist(sv.rs, rr);
[az, el] = sat_azel(sv.rs, rr);
resid = P - rho + C.c * (sv.dts - sv.tgd);                 % = c·dtr + I + T + 잡음
use = sv.ok & el > 10 * pi / 180;
cdtr = median(resid(use));
fprintf('  SEJN %s GPST, GPS %d개 (고도각 10° 이상 %d개)\n', ...
    datestr_(o.ep_week(1), o.ep_tow(1)), numel(r1), sum(use));
fprintf('     PRN   el[°]   az[°]   전파시간[ms]  dts[μs]   TGD[ns]  P-ρ+c(dts-TGD)-중앙값[m]\n');
for q = 1:numel(r1)
    fprintf('     G%02d  %6.1f  %6.1f   %9.3f   %9.3f  %7.2f   %10.2f%s\n', o.prn(r1(q)), el(q) * 180 / pi, ...
        az(q) * 180 / pi, (o.ep_tow(1) - sv.tow(q)) * 1e3, sv.dts(q) * 1e6, sv.tgd(q) * 1e9, ...
        resid(q) - cdtr, repmat(' (고도각 10° 미만)', 1, ~use(q)));
end
fprintf('  공통 성분(수신기 시계 c·dtr + 평균 대기지연) = %.2f m (= %.3f μs)\n', cdtr, cdtr / C.c * 1e6);
spread = max(abs(resid(use) - cdtr));
check(all(sv.ok) && spread < 30, ...
    '위성별 잔차가 공통 성분 ±%.1f m 안 (위치 미추정 상태에서 대기지연 차이 수준)', spread);
end

function s = datestr_(w, t)
[y, mo, d, h, mi, sec] = gpst2cal(w, t);
s = sprintf('%04d-%02d-%02d %02d:%02d:%04.1f', y, mo, d, h, mi, sec);
end
