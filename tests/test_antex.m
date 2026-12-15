function test_antex()
% TEST_ANTEX  ANTEX 읽기(read_antex)와 수신기 안테나 보정(ant_model, rtk_ant_setup) 검사.
%   data/antex/igs20.atx 가 없으면 건너뛴다 (https://files.igs.org/pub/station/general/igs20.atx.gz).
fprintf('test_antex\n');
root = fileparts(fileparts(mfilename('fullpath')));
f = fullfile(root, 'data', 'antex', 'igs20.atx');
if ~isfile(f), fprintf('  [skip] %s 없음\n', f); return; end

tic;
a = read_antex(f, {'TRM59800.00     SCIS', 'TRM55971.00     NONE', 'TRM55971.00', 'XXX123 NONE'});
fprintf('  읽기 %.1f s\n', toc);
for k = 1:2
    i1 = strcmp(a(k).code, 'G01'); i2 = strcmp(a(k).code, 'G02');
    fprintf('  %-22s %s %s  G01 PCO NEU [%5.2f %5.2f %6.2f] mm, G02 [%5.2f %5.2f %6.2f] mm, 천정각 %g:%g:%g°\n', ...
        a(k).type, a(k).method, a(k).date, 1e3 * a(k).pco(i1, :), 1e3 * a(k).pco(i2, :), ...
        a(k).zen(1), a(k).zen(2) - a(k).zen(1), a(k).zen(end));
end
% 1) 파일에서 직접 확인한 값 (igs20.atx 2026-11-30 판)
s = a(1); n = a(2);
check(all(abs(1e3 * s.pco(strcmp(s.code, 'G01'), :) - [0.69 0.16 86.63]) < 1e-9) && ...
      all(abs(1e3 * s.pco(strcmp(s.code, 'G02'), :) - [0.32 -0.11 117.14]) < 1e-9) && ...
      all(abs(1e3 * n.pco(strcmp(n.code, 'G01'), :) - [0.85 0.34 64.19]) < 1e-9), ...
    'PCO (TRM59800 SCIS G01/G02, TRM55971 NONE G01) = 파일 값');
check(isequal(s.zen, 0:5:90) && size(s.pcv, 2) == 19 && s.pcv(1, 1) == 0 && ...
      abs(1e3 * s.pcv(1, 11) - (-9.58)) < 1e-9, 'PCV NOAZI: 천정각 0–90° 5° 간격, 천정 0, z = 50° 값 = -9.58 mm');
check(a(3).found && strcmp(a(3).type, 'TRM55971.00 NONE') && ~a(4).found, ...
    '레이돔이 빈 종류는 NONE 으로 찾고, 없는 종류는 found = false');

% 2) ant_model: 천정 위성 → d = −(PCO_U + ΔH), PCV(0) = 0.  수평 성분은 방위각 방향으로 투영
hdr = struct('ant_type', 'TRM59800.00     SCIS', 'ant_delta_hen', [0.047 0 0]);
cfg = struct('data', struct('antex', f), 'rtk', struct('ant_corr', 'pco_pcv'));
sp = struct('nf', 2, 'freq', [1575.42e6 1227.60e6]);
antc = rtk_ant_setup(cfg, hdr, hdr, sp, root);
d0 = ant_model(antc.r, 0, pi / 2);
check(all(abs(d0 - (-[0.08663 0.11714] - 0.047)) < 1e-12), '천정: d = −(PCO_U + ΔH) (L1 −133.6 mm, L2 −164.1 mm)');
el = 30 * pi / 180; az = pi / 2;                                  % 동쪽 고도 30°
d1 = ant_model(antc.r, az, el);
pcv1 = interp1(s.zen, s.pcv(1, :), 60);
exp1 = -(cos(el) * antc.r.off(1, 1) + sin(el) * antc.r.off(1, 3)) + pcv1;
check(abs(d1(1) - exp1) < 1e-12, '동쪽 30°: d = −(cos el · E + sin el · U) + PCV(z = 60°)');
cfg.rtk.ant_corr = 'pco';
d2 = ant_model(rtk_ant_setup(cfg, hdr, hdr, sp, root).r, az, el);
check(abs(d2(1) - (exp1 - pcv1)) < 1e-12, "'pco' 는 PCV 를 빼고 PCO·안테나 높이만");
% 3) 같은 안테나·같은 높이면 단일차분에서 소거 (단기선 ≈ 같은 고도각)
ifs = ifu(s); ifn = ifu(n);
fprintf('  IF 조합 PCO_U (2.546 L1 − 1.546 L2): SCIS %.1f mm, TRM55971 %.1f mm (차 %+.1f mm → 전리층 추정 시 높이 편향 크기)\n', ...
    1e3 * ifs, 1e3 * ifn, 1e3 * (ifn - ifs));
fprintf('  ANTEX 주파수 순서 (SCIS): %s\n', strjoin(s.code, ' '));
end

function u = ifu(a)
u = 2.546 * a.pco(strcmp(a.code, 'G01'), 3) - 1.546 * a.pco(strcmp(a.code, 'G02'), 3);
end
