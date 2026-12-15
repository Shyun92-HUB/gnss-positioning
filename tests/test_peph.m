function test_peph()
% TEST_PEPH  정밀궤도(SP3)·정밀시계(CLK) 읽기와 보간, 방송궤도와 비교.
%   data/products 의 CODE 최종 제품 (2026-12-01 ± 1일)이 없으면 건너뛴다.
fprintf('test_peph\n');
root = fileparts(fileparts(mfilename('fullpath')));
pd = fullfile(root, 'data', 'products');
f3 = arrayfun(@(d) fullfile(pd, sprintf('COD0OPSFIN_2026%03d0000_01D_05M_ORB.SP3', d)), 334:336, 'UniformOutput', false);
fc = fullfile(pd, 'COD0OPSFIN_20263350000_01D_30S_CLK.CLK');
if ~all(cellfun(@isfile, [f3, {fc}])), fprintf('  [skip] CODE 제품 없음 (%s)\n', pd); return; end
C = gnss_const();

% 1) 읽기
tic; sp = read_sp3(f3); t1 = toc;
tic; ck = read_rinex_clk(fc); t2 = toc;
% read_sp3 는 모든 시스템을 내부 위성번호(1~168) 열로 읽는다 (GPS = 1~32). CLK 는 아직 GPS 32 열.
has = any(isfinite(sp.pos(:, :, 1)), 1);
nsat = sum(has(1:32)); nall = sum(has);
fprintf('  SP3: %d epoch (%s, %s), 간격 %g s, GPS 위성 %d / 전체 %d (%.1f s) / CLK: %d epoch, 간격 %g s, %s %s (%.1f s)\n', ...
    numel(sp.ts), sp.agency, sp.frame, sp.dt, nsat, nall, t1, numel(ck.ts), ck.dt, ck.ac, ck.pcv, t2);
[y, mo, d, h, mi] = gpst2cal(sp.week([1 end]), sp.tow([1 end]));
fprintf('  SP3 범위 %04d-%02d-%02d %02d:%02d ~ %04d-%02d-%02d %02d:%02d\n', y(1), mo(1), d(1), h(1), mi(1), y(2), mo(2), d(2), h(2), mi(2));
check(numel(sp.ts) == 3 * 288 + 1 && sp.dt == 300 && ck.dt == 30 && numel(ck.ts) == 2880, ...
    'SP3 3일 이어 붙이기 865 epoch (경계 중복 제거), 5분 / CLK 2880 epoch, 30 s');

% 2) SP3 위치·시계 원문 값
check(abs(sp.pos(289, 1, 1) - 15579.031138e3) < 1e-6 && abs(sp.clk(289, 1) - 116.284009e-6) < 1e-15, ...
    'G01 2026-12-01 00:00 = 원문 (X 15579.031138 km, 시계 116.284009 μs)');
check(abs(ck.clk(1, 1) - 0.116284025406e-3) < 1e-18, 'CLK G01 00:00:00 = 원문 0.116284025406E-03 s');

% 3) CLK ↔ SP3 시계 (5분 epoch)
i3 = 289:289 + 287; [~, ic] = ismember(round(sp.ts(i3) - time_diff(ck.week(1), ck.tow(1), sp.week(1), sp.tow(1))), round(ck.ts));
dc = ck.clk(ic, :) - sp.clk(i3, 1:size(ck.clk, 2));
dv = dc(isfinite(dc));
fprintf('  CLK − SP3 시계 (5분 epoch, %d 값): RMS %.1f ps, 최대 |차| %.1f ps (= %.1f cm)\n', numel(dv), ...
    1e12 * rms_(dv), 1e12 * max(abs(dv)), 1e2 * C.c * max(abs(dv)));
% CODE 헤더: 30 s 시계는 "위상 데이터 기반 고빈도 보간" 이라 5분 SP3 시계와 완전히 같지 않다 (실측 수십 ps)
check(max(abs(dv)) < 1e-10, 'CLK 와 SP3 시계 차 < 0.1 ns (= 3 cm, 제품 시계 정확도 75 ps 수준)');

% 4) 위치 보간 정확도: 15분 간격만 남기고 빠진 5분 epoch 에서 비교 (보간 간격 3배 → 실제 오차의 상한)
k3 = 1:3:numel(sp.ts);
sd = sp; sd.week = sp.week(k3); sd.tow = sp.tow(k3); sd.ts = sp.ts(k3); sd.pos = sp.pos(k3, :, :); sd.clk = sp.clk(k3, :);
ii = setdiff(300:560, k3);                               % 12-01 하루 안쪽
E = []; E0 = [];
for s = 1:32
    for j = ii
        p = squeeze(sp.pos(j, s, :))';
        if any(~isfinite(p)), continue; end
        r1 = peph_posclk(struct('sp3', sd, 'clk', []), s, sp.week(j), sp.tow(j));
        r0 = peph_posclk(struct('sp3', sd, 'clk', [], 'nint', 8), s, sp.week(j), sp.tow(j));
        E = [E; norm(r1 - p)]; E0 = [E0; norm(r0 - p)]; %#ok<AGROW>
    end
end
fprintf('  15분 간격 보간 → 5분 원값: 3D 오차 RMS %.2f mm, 최대 %.2f mm (11점) / %.2f mm (9점)  n = %d\n', ...
    1e3 * sqrt(mean(E.^2)), 1e3 * max(E), 1e3 * max(E0), numel(E));
check(max(E) < 0.01, '11점 Lagrange: 간격 15분에서도 최대 오차 < 1 cm → 실제 5분 간격은 이보다 훨씬 작음');
% 지구 자전 보정 효과: 같은 점에서 회전 없이 보간
pw = squeeze(sp.pos(k3, 5, :)); jj = 300; [~, j0] = min(abs(sd.ts - sp.ts(jj))); a = j0 - 5; w = a:a + 10;
tau = sd.ts(w) - sp.ts(jj); L = ones(11, 1);
for j = 1:11, for k = [1:j - 1, j + 1:11], L(j) = L(j) * (0 - tau(k)) / (tau(j) - tau(k)); end, end
e_norot = norm(L' * pw(w, :) - squeeze(sp.pos(jj, 5, :))');
e_rot = norm(peph_posclk(struct('sp3', sd, 'clk', []), 5, sp.week(jj), sp.tow(jj)) - squeeze(sp.pos(jj, 5, :))');
fprintf('  G05 한 점: 지구 자전 보정 없이 %.2f mm, 보정 %.2f mm (15분 간격)\n', 1e3 * e_norot, 1e3 * e_rot);

% 5) 시계 선형 보간: 60 s 만 남기고 30 s 홀수 epoch 에서 비교
cd2 = ck; k2 = 1:2:numel(ck.ts); cd2.week = ck.week(k2); cd2.tow = ck.tow(k2); cd2.ts = ck.ts(k2); cd2.clk = ck.clk(k2, :);
ji = 2:2:numel(ck.ts) - 1; Dc = [];
for s = [1 5 10 15 20 25 30]
    [~, dd] = peph_posclk(struct('sp3', sp, 'clk', cd2), s * ones(numel(ji), 1), ck.week(ji), ck.tow(ji));
    Dc = [Dc; dd - ck.clk(ji, s)]; %#ok<AGROW>
end
Dc = Dc(isfinite(Dc));
fprintf('  시계 선형 보간 (60 s → 30 s 중간점): RMS %.1f ps, 99%% %.1f ps (= %.1f mm)\n', 1e12 * sqrt(mean(Dc.^2)), ...
    1e12 * prctile_(abs(Dc), 99), 1e3 * C.c * prctile_(abs(Dc), 99));

% 6) 방송궤도 비교 (12-01, 5분 epoch, 위성별 RAC)
nav = read_rinex_nav(fullfile(root, 'data', 'raw', 'daily', 'BRDC00IGS_R_20263350000_01D_MN.rnx'));
pe = struct('sp3', sp, 'clk', ck);
R = []; Dt = []; SID = []; EP = [];
for j = 289:576
    s = (1:32)';
    idx = select_eph(nav.eph, s, sp.week(j), sp.tow(j));
    [rb, db] = eph2posclk(nav.eph, idx, sp.week(j) * ones(32, 1), sp.tow(j) * ones(32, 1));
    hl = zeros(32, 1); hl(idx > 0) = nav.eph.health(idx(idx > 0));
    sv = sat_posclk_prec(sp.week(j), sp.tow(j), s, zeros(32, 1), pe);   % P = 0 → 송신 = 수신 시각
    ok = idx > 0 & hl == 0 & sv.ok & all(isfinite(rb), 2);
    for i = find(ok)'
        r = sv.rs(i, :); v = sv.vs(i, :);
        er = r / norm(r); ec = cross(r, v); ec = ec / norm(ec); ea = cross(ec, er);
        dr = rb(i, :) - r;
        R = [R; dr * er', dr * ea', dr * ec']; Dt = [Dt; db(i) - sv.dts(i)]; SID = [SID; i]; EP = [EP; j]; %#ok<AGROW>
    end
end
% 시계는 기준(시간계 정의)이 달라 epoch 마다 공통 성분을 뺀다
for j = unique(EP)', m = EP == j; Dt(m) = Dt(m) - mean(Dt(m)); end
fprintf('  방송 − 정밀 (위성 %d, %d 값):  R 평균 %+.2f RMS %.2f / A RMS %.2f / C RMS %.2f m,  시계(공통 제거) RMS %.2f ns\n', ...
    numel(unique(SID)), numel(SID), mean(R(:, 1)), rms_(R(:, 1)), rms_(R(:, 2)), rms_(R(:, 3)), 1e9 * rms_(Dt));
sisre = sqrt((R(:, 1) - C.c * Dt).^2 + (R(:, 2).^2 + R(:, 3).^2) / 49);
fprintf('  SISRE ≈ √((R − cΔt)² + (A² + C²)/49): RMS %.2f m, 95%% %.2f m  (방송 궤도는 위성 안테나 위상중심, 정밀은 질량중심 → R 에 PCO 차가 섞임)\n', ...
    rms_(sisre), prctile_(sisre, 95));
check(rms_(R(:, 2)) < 2 && rms_(R(:, 3)) < 2 && rms_(sisre) < 2, ...
    '방송궤도 vs 정밀궤도: 진행·궤도면 수직 RMS < 2 m, SISRE RMS < 2 m (GPS 방송 정확도 수준)');

% 7) 상대론 주기항: −2 r·v/c² (정밀) 와 F·e·√A·sin E (방송) 가 같은 크기
j = 300; s = (1:32)'; idx = select_eph(nav.eph, s, sp.week(j), sp.tow(j)); g = idx > 0;
[r1, ~, rel_b] = eph2posclk(nav.eph, idx(g), sp.week(j), sp.tow(j));
r2 = eph2posclk(nav.eph, idx(g), sp.week(j), sp.tow(j) + 1e-3);
rel_v = -2 * sum(r1 .* (r2 - r1) / 1e-3, 2) / C.c^2;
fprintf('  상대론 항: 최대 |F e √A sinE| %.1f ns, |−2r·v/c² − 방송식| 최대 %.3f ns\n', 1e9 * max(abs(rel_b)), 1e9 * max(abs(rel_v - rel_b)));
check(max(abs(rel_v - rel_b)) < 0.1e-9, '상대론 주기항: −2 r·v/c² = F·e·√A·sin E (차 < 0.1 ns = 3 cm)');
end

function r = rms_(x), r = sqrt(mean(x.^2)); end
function p = prctile_(x, q), x = sort(x(:)); p = x(max(1, ceil(q / 100 * numel(x)))); end
