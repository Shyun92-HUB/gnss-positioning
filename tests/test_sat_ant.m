function test_sat_ant()
% TEST_SAT_ANT  위성 안테나 PCO: ANTEX 위성 항목, 태양 위치, 공칭 자세, 방송궤도(위상중심)와의 비교.
%   data/antex/igs20.atx 와 data/products 의 CODE 제품이 없으면 건너뛴다.
fprintf('test_sat_ant\n');
root = fileparts(fileparts(mfilename('fullpath')));
fa = fullfile(root, 'data', 'antex', 'igs20.atx');
pd = fullfile(root, 'data', 'products');
f3 = arrayfun(@(d) fullfile(pd, sprintf('COD0OPSFIN_2026%03d0000_01D_05M_ORB.SP3', d)), 334:336, 'UniformOutput', false);
fc = fullfile(pd, 'COD0OPSFIN_20263350000_01D_30S_CLK.CLK');
if ~isfile(fa) || ~all(cellfun(@isfile, [f3, {fc}])), fprintf('  [skip] ANTEX 또는 CODE 제품 없음\n'); return; end
C = gnss_const();
[w0, t0] = cal2gpst(2026, 12, 1, 0, 0, 0);

% 1) ANTEX 위성 항목
tic; sa_all = read_antex_sat(fa, w0, t0); tr = toc;
% read_antex_sat 은 내부 위성번호(1~168) 순서로 돌려준다. 아래 검사는 GPS(1~32) 항목
gal = sat_id('E', (1:36)');
fprintf('  Galileo 항목 %d / 36,  ', sum([sa_all(gal).found]));
sa = sa_all(1:32);
fnd = [sa.found];
blk = {sa(fnd).block}; ub = unique(blk);
fprintf('  위성 항목 %d / 32 (%.1f s): ', sum(fnd), tr);
for k = 1:numel(ub)
    m = strcmp({sa.block}, ub{k});
    z = arrayfun(@(s) s.pco(strcmp(s.code, 'G01'), 3), sa(m));
    fprintf('%s %d개 (z %.2f~%.2f m)  ', ub{k}, sum(m), min(z), max(z));
end
fprintf('\n');
check(all(fnd), '2026-12-01 에 유효한 GPS 위성 안테나 항목 32개 모두 찾음 (VALID FROM/UNTIL)');
xy = cell2mat(arrayfun(@(s) s.pco(strcmp(s.code, 'G01'), 1:2), sa, 'UniformOutput', false));
z12 = cell2mat(arrayfun(@(s) s.pco(strcmp(s.code, 'G02'), 3) - s.pco(strcmp(s.code, 'G01'), 3), sa, 'UniformOutput', false));
fprintf('  |x|, |y| 최대 %.3f m,  z(L2) − z(L1) 최대 |차| %.3f m,  천저각 격자 %g:%g:%g°\n', max(abs(xy(:))), max(abs(z12)), ...
    sa(1).nad(1), sa(1).nad(2) - sa(1).nad(1), sa(1).nad(end));
id = find(abs(z12) > 1e-9)';
fprintf('  L1·L2 PCO 가 다른 위성:');
for s = id
    fprintf(' G%02d %s (L1 %.3f, L2 %.3f m)', s, sa(s).block, sa(s).pco(strcmp(sa(s).code, 'G01'), 3), sa(s).pco(strcmp(sa(s).code, 'G02'), 3));
end
if isempty(id), fprintf(' 없음'); end
fprintf('\n');
check(max(abs(xy(:))) < 0.5, 'PCO x, y 성분은 작음 (< 0.5 m), z(지구 방향)가 주성분');

% 2) 태양 위치: 2026-12-01 적위 ≈ −21.8°, 거리 ≈ 0.986 AU, 12:00 UTC 태양 직하 경도 ≈ −2.7° (균시차 +11 분)
[w1, t1] = cal2gpst(2026, 12, 1, 12, 0, 18);               % GPST = UTC + 18 s
rsun = sun_pos_ecef(w1, t1);
r = norm(rsun); dec = asind(rsun(3) / r); lon = atan2d(rsun(2), rsun(1));
fprintf('  태양 2026-12-01 12:00 UTC: 거리 %.4f AU, 적위 %.2f°, 직하 경도 %.2f°\n', r / 1.495978707e11, dec, lon);
check(abs(r / 1.495978707e11 - 0.986) < 0.002 && abs(dec - (-21.8)) < 0.3 && abs(lon - (-2.7)) < 0.5, ...
    '태양 위치가 천문력 값과 일치 (거리 ±0.002 AU, 적위 ±0.3°, 경도 ±0.5°)');

% 3) 공칭 자세 축
sp = read_sp3(f3); ck = read_rinex_clk(fc); pe = struct('sp3', sp, 'clk', ck);
sv = sat_posclk_prec(w1, t1, (1:32)', zeros(32, 1), pe);
P = zeros(32, 3, 2);
for s = 1:32, P(s, :, 1) = sa(s).pco(strcmp(sa(s).code, 'G01'), :); P(s, :, 2) = sa(s).pco(strcmp(sa(s).code, 'G02'), :); end
[d, ex, ey, ez] = sat_ant_off(sv.rs, rsun, P);
orth = max(abs([dot(ex, ey, 2); dot(ey, ez, 2); dot(ex, ez, 2)])); unit = max(abs(vecnorm([ex; ey; ez], 2, 2) - 1));
es = (rsun - sv.rs) ./ vecnorm(rsun - sv.rs, 2, 2);
check(orth < 1e-12 && unit < 1e-12 && all(dot(ex, es, 2) >= -1e-12) && all(abs(dot(ey, es, 2)) < 1e-12), ...
    '위성 좌표축: 정규직교, e_z 지구 방향, e_y ⊥ 태양, e_x 는 태양 쪽 반공간');
check(max(abs(dot(d(:, :, 1), -ez, 2) + P(:, 3, 1))) < 1e-9, 'd 의 지구 방향 성분 = PCO z (반경 방향으로 지구 쪽)');

% 4) 방송궤도(위상중심) − 정밀궤도: PCO 적용 전후
nav = read_rinex_nav(fullfile(root, 'data', 'raw', 'daily', 'BRDC00IGS_R_20263350000_01D_MN.rnx'));
a1 = C.f_L1^2 / (C.f_L1^2 - C.f_L2^2); a2 = -C.f_L2^2 / (C.f_L1^2 - C.f_L2^2);
R0 = []; R1 = []; A1 = []; C1 = []; DT = []; EP = []; SID = [];
for j = 289:3:576
    s = (1:32)';
    idx = select_eph(nav.eph, s, sp.week(j), sp.tow(j));
    [rb, db] = eph2posclk(nav.eph, idx, sp.week(j) * ones(32, 1), sp.tow(j) * ones(32, 1));
    hl = zeros(32, 1); hl(idx > 0) = nav.eph.health(idx(idx > 0));
    sv = sat_posclk_prec(sp.week(j), sp.tow(j), s, zeros(32, 1), pe);
    dd = sat_ant_off(sv.rs, sun_pos_ecef(sp.week(j), sp.tow(j)), P);
    dIF = a1 * dd(:, :, 1) + a2 * dd(:, :, 2);
    ok = idx > 0 & hl == 0 & sv.ok & all(isfinite(rb), 2);
    for i = find(ok)'
        rr = sv.rs(i, :); v = sv.vs(i, :);
        er = rr / norm(rr); ec = cross(rr, v); ec = ec / norm(ec); ea = cross(ec, er);
        e0 = rb(i, :) - rr; e1 = rb(i, :) - (rr + dIF(i, :));
        R0 = [R0; e0 * er']; R1 = [R1; e1 * er']; A1 = [A1; e1 * ea']; C1 = [C1; e1 * ec']; %#ok<AGROW>
        DT = [DT; db(i) - sv.dts(i)]; EP = [EP; j]; SID = [SID; i]; %#ok<AGROW>
    end
end
for j = unique(EP)', m = EP == j; DT(m) = DT(m) - mean(DT(m)); end
s0 = sqrt((R0 - C.c * DT).^2 + (A1.^2 + C1.^2) / 49); s1 = sqrt((R1 - C.c * DT).^2 + (A1.^2 + C1.^2) / 49);
fprintf('  방송 − 정밀 반경: PCO 전 평균 %+.2f m RMS %.2f  →  PCO(IF) 후 평균 %+.2f m RMS %.2f  (n = %d)\n', ...
    mean(R0), rms_(R0), mean(R1), rms_(R1), numel(R1));
fprintf('  SISRE RMS: %.2f → %.2f m\n', rms_(s0), rms_(s1));
fprintf('  위성별 반경 평균 (PCO 후) [m]:');
for s = unique(SID)', fprintf(' G%02d %+.2f', s, mean(R1(SID == s))); end
fprintf('\n');
check(abs(mean(R1)) < 0.3 && abs(mean(R1)) < abs(mean(R0)) && rms_(s1) < rms_(s0), ...
    'PCO 적용 후 방송 − 정밀 반경 평균 |·| < 0.3 m, SISRE 감소 (방송궤도 = 위상중심 기준 확인)');
end

function r = rms_(x), r = sqrt(mean(x.^2)); end
