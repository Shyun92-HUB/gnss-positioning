function test_rinex_nav()
% TEST_RINEX_NAV  RINEX 2.x / 3.0x 항법 파일 읽기 검증 (2026-12-01, DOY 335)
%
% 핵심 검증: 같은 날의 IGS 방송궤도력을 RINEX 2(brdc3350.26n)와 RINEX 3.04
%   (BRDC00IGS..._MN.rnx) 두 형식으로 읽어, 같은 (위성, toe, IODE) 궤도력의 모든
%   매개변수가 일치하는지 본다. 두 파서가 서로 다른 열 위치를 쓰므로 교차 검증이 된다.

fprintf('test_rinex_nav\n');
root = fileparts(fileparts(mfilename('fullpath')));
f2 = fullfile(root, 'data', 'raw', 'daily', 'brdc3350.26n');
f3 = fullfile(root, 'data', 'raw', 'daily', 'BRDC00IGS_R_20263350000_01D_MN.rnx');
if ~isfile(f2) || ~isfile(f3)
    fprintf('  [skip] data/raw/daily 에 항법 파일이 없습니다.\n');
    return;
end

tic; n2 = read_rinex_nav(f2); t2 = toc;
tic; n3 = read_rinex_nav(f3); t3 = toc;
fprintf('  v%.2f: 레코드 %d개 -> 중복 제거 후 %d개, 위성 %d개 (%.2f s)\n', ...
    n2.version, n2.n_raw, numel(n2.eph.sat), numel(unique(n2.eph.sat)), t2);
fprintf('  v%.2f: GPS 레코드 %d개 -> 중복 제거 후 %d개, 위성 %d개 (%.2f s)\n', ...
    n3.version, n3.n_raw, numel(n3.eph.sat), numel(unique(n3.eph.sat)), t3);
check(n2.version < 3 && abs(n3.version - 3.04) < 1e-9, '버전 인식: %.2f, %.2f', n2.version, n3.version);

% 1) 첫 레코드(G01, toc 2026-12-01 00:00) 값이 파일 원문과 같은지
k = find(n2.eph.sat == 1, 1);
e = n2.eph;
fprintf('  G01 첫 궤도력: toc=(%d, %g) af0=%.12e sqrtA=%.8f toe=%g IODE=%g week=%d\n', ...
    e.toc_week(k), e.toc_tow(k), e.af0(k), e.sqrtA(k), e.toe(k), e.iode(k), e.week(k));
check(e.toc_week(k) == 2447 && e.toc_tow(k) == 172800 && ...
      abs(e.af0(k) - 0.116281677038e-3) < 1e-18 && abs(e.sqrtA(k) - 0.515373297310e4) < 1e-8 && ...
      e.toe(k) == 172800 && e.iode(k) == 26 && e.week(k) == 2447 && e.tgd(k) == -0.931322574616e-8, ...
    'G01 첫 레코드 값이 원문과 일치 (af0, sqrtA, toe, IODE, week, TGD)');

% 2) Klobuchar 계수: v2 는 유효숫자 4자리, v3 는 5자리 → 상대차 1e-3 이내
fprintf('  ion_alpha v2: %s\n  ion_alpha v3: %s\n', mat2str(n2.ion_alpha, 5), mat2str(n3.ion_alpha, 5));
fprintf('  ion_beta  v2: %s\n  ion_beta  v3: %s\n', mat2str(n2.ion_beta, 5), mat2str(n3.ion_beta, 5));
rel = max(abs([n2.ion_alpha - n3.ion_alpha, n2.ion_beta - n3.ion_beta]) ./ ...
          abs([n3.ion_alpha, n3.ion_beta]));
check(all(isfinite([n2.ion_alpha n2.ion_beta n3.ion_alpha n3.ion_beta])) && rel < 1e-3, ...
    'Klobuchar 계수 v2/v3 일치 (최대 상대차 %.1e)', rel);

% 3) 교차 검증: v2 의 모든 궤도력을 v3 에서 찾아 매개변수 비교
%   허용 기준(물리적 의미로 정함):
%   - 궤도·시계 매개변수: 상대차 < 1e-10. v2 는 0.dddddddddddd D±ee (12자리), v3 는
%     d.dddddddddddd D±ee (13자리)로 적혀 마지막 자리 반올림만 다를 수 있다.
%   - 정수형 필드(toe, week, health, IODC, fit): 완전 일치.
%   - TGD: |차| < 1e-12 s (0.3 mm) — 값이 작아 상대차보다 절대차가 의미 있음.
%   - sva(URA, m): 같은 URA 지수를 공칭값(2.8 m)으로 쓰는지 2^(1+N/2)=2.83 m 로 쓰는지
%     생성 프로그램마다 다르고, 같은 IODE 라도 다른 시각에 받은 사본이면 URA 가 다를 수
%     있다. 가중치에만 쓰이므로 1% 이하 불일치를 허용하고 개수만 보고한다.
%   - ttr(전송시각): 수신국마다 다르므로 비교하지 않는다.
rel_flds = {'af0','af1','af2','crs','deln','M0','cuc','e','cus','sqrtA','cic','Omega0', ...
            'cis','i0','crc','omega','OmegaDot','idot'};
int_flds = {'toe','week','health','iodc','fit'};
k2 = [n2.eph.sat, n2.eph.week, n2.eph.toe, n2.eph.iode];
k3 = [n3.eph.sat, n3.eph.week, n3.eph.toe, n3.eph.iode];
[found, loc] = ismember(k2, k3, 'rows');
A = @(f) n2.eph.(f)(found);
B = @(f) n3.eph.(f)(loc(found));
maxrel = 0; worst = '';
for f = rel_flds
    a = A(f{1}); b = B(f{1});
    r = max(abs(a - b) ./ max(max(abs(a), abs(b)), realmin));
    if r > maxrel, maxrel = r; worst = f{1}; end
end
n_int = sum(cellfun(@(f) sum(A(f) ~= B(f)), int_flds));
d_tgd = max(abs(A('tgd') - B('tgd')));
n_sva = sum(A('sva') ~= B('sva'));
fprintf('  v2 궤도력 %d개 중 %d개를 v3 에서 찾음\n', numel(found), sum(found));
fprintf('  궤도·시계 %d개 매개변수 최대 상대차 %.1e (%s), 정수형 불일치 %d개, TGD 최대차 %.1e s, sva 불일치 %d개\n', ...
    numel(rel_flds), maxrel, worst, n_int, d_tgd, n_sva);
check(sum(found) >= 0.99 * numel(found), 'v2 궤도력의 99%% 이상이 v3 에 존재');
check(maxrel < 1e-10, '궤도·시계 매개변수 일치 (마지막 자리 반올림 수준)');
check(n_int == 0, '정수형 필드(toe, week, health, IODC, fit) 완전 일치');
check(d_tgd < 1e-12, 'TGD 일치 (|차| %.1e s = %.1e m)', d_tgd, d_tgd * 299792458);
check(n_sva <= 0.01 * sum(found), 'sva(URA) 불일치 %d개 ≤ 1%% (생성 프로그램 관례 차이)', n_sva);

% 4) 물리적 타당성 (GPS 궤도: 장반경 ≈ 26,560 km, 경사 ≈ 55°, 이심률 < 0.03)
A = n3.eph.sqrtA .^ 2;
inc = n3.eph.i0 * 180 / pi;
fprintf('  장반경 %.0f ~ %.0f km, 경사각 %.1f ~ %.1f°, 이심률 최대 %.4f, 비정상(health≠0) %d개\n', ...
    min(A) / 1e3, max(A) / 1e3, min(inc), max(inc), max(n3.eph.e), sum(n3.eph.health ~= 0));
check(all(A > 26.4e6 & A < 26.7e6) && all(inc > 50 & inc < 60) && all(n3.eph.e < 0.03), ...
    'GPS 궤도요소가 물리적 범위 안');
end
