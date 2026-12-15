function test_dgnss_iono()
% TEST_DGNSS_IONO  단일 주파수 DGNSS 의 기선장 기반 전리층 자동 보정 (dgnss.iono = 'auto') 검증.
%   1) 설정: 'auto' 기본값, iono_auto_km 기본 20, 잘못된 값 거부
%   2) 판정: 기선장 < 임계값 → 'none' 과 같은 해, ≥ 임계값 → 'klobuchar' 와 같은 해 (모든 epoch, 1 mm 이내)
%      임계값을 바꾸면 판정도 바뀌는지 (사용자 설정 반영)
%   3) 효과 (기준 = 이동국 NGII 성과, 기본 해의 χ² 통과 epoch):
%      'none' 대비 'auto' 의 U 평균, 기선 방향/직교 수평 평균, U RMS — 모든 기선 출력
%      판정: 190 km 기선 방향 |평균| 이 줄어듦 (전리층 기하 항 제거, 7.6절)
%   기선 방향 = 기준국 → 이동국 수평 단위벡터 (이동국 ENU).

fprintf('test_dgnss_iono\n');
root = fileparts(fileparts(mfilename('fullpath')));

% ---- 1) 설정
c0 = load_config('', root);
check(strcmpi(c0.dgnss.iono, 'auto') && c0.dgnss.iono_auto_km == 20, '기본값: dgnss.iono = auto, iono_auto_km = 20');
bad = false;
try
    tmp = fullfile(tempdir, 'dgnss_bad.json');
    fid = fopen(tmp, 'w'); fprintf(fid, '{"dgnss": {"iono_auto_km": -5}}'); fclose(fid);
    load_config(tmp, root);
catch err
    bad = strcmp(err.identifier, 'load_config:badValue');
    fprintf('  (에러 메시지) %s\n', err.message);
end
check(bad, '음수 iono_auto_km 는 에러로 거부');

pairs = {'sejn_cnju', 'suwn_ansg', 'chwn_pusn', 'sejn_ansg', 'sejn_suwn', 'sejn_chwn'};
if ~isfile(fullfile(root, 'data', 'raw', 'daily', 'CNJU3350.26o'))
    fprintf('  [skip] 데이터 없음\n'); return;
end

% ---- 2), 3)
fprintf('  기준국→이동국  기선   적용 | none: U평균  along  cross U_RMS | auto: U평균  along  cross U_RMS | Δalong\n');
R = struct();
for k = 1:numel(pairs)
    p = pairs{k};
    cfg = load_config(['config/' p '_dgnss_lsq.json'], root); cfg.output.name = '';
    rr = cfg.data.ref_xyz(:)'; rb = cfg.data.base_xyz(:)';
    bl = norm(rr - rb) / 1e3;
    c = cfg; c.dgnss.iono = 'none';      evalc('sn = run_positioning(c);');
    c = cfg; c.dgnss.iono = 'klobuchar'; evalc('sk = run_positioning(c);');
    evalc('sa = run_positioning(cfg);');                       % auto (설정 파일 그대로)
    applied = bl >= cfg.dgnss.iono_auto_km;
    same = ternary(applied, sk, sn);
    % 판정은 매 반복의 현재 추정 위치로 한다. 첫 반복(원점 출발) 직후의 중간 해는 기준국에서 20 km 이상
    % 떨어질 수 있어 그 반복에서만 판정이 달라질 수 있다 → 최종 해는 수렴 허용오차(1e-4 m) 수준의 차이만 남는다.
    v = sa.valid & same.valid;
    R(k).dmax = max(sqrt(sum((sa.x(v, :) - same.x(v, :)).^2, 2)));
    R(k).exact = isequal(sa.valid, same.valid) && R(k).dmax < 1e-3;
    % 기본(none) 해의 χ² 통과 epoch 로 같은 집합 비교
    badn = sn.dof > 0 & sn.ssr > arrayfun(@(d) chi2_inv(1 - cfg.lsq.chi2_alpha, max(d, 1)), sn.dof);
    g = sn.valid & sa.valid & ~badn;
    llh = ecef2llh(rr); Rn = rot_ecef2enu(llh(1), llh(2));
    bv = Rn * (rr - rb)'; ab = bv(1:2) / norm(bv(1:2)); cb = [-ab(2); ab(1)];
    st = @(s) summ(enu_errors(s, rr), g, ab, cb);
    a = st(sn); b = st(sa);
    fprintf('  %-12s %5.1f km  %s  |  %+5.2f  %+5.2f  %+5.2f  %4.2f  |  %+5.2f  %+5.2f  %+5.2f  %4.2f  | %+6.3f\n', ...
        upper(strrep(p, '_', '→')), bl, ternary(applied, '예 ', '아니오'), a, b, b(2) - a(2));
    R(k).name = upper(strrep(p, '_', '→')); R(k).bl = bl; R(k).applied = applied; R(k).a = a; R(k).b = b;
end
for k = 1:numel(R)
    check(R(k).exact, '%s (%.1f km): auto 해 = %s 해 (모든 epoch, 최대 차이 %.1e m < 1 mm)', R(k).name, R(k).bl, ...
        ternary(R(k).applied, 'klobuchar', 'none'), R(k).dmax);
end
check(~R(1).applied && all([R(2:end).applied]), '기본 임계값 20 km: 18.3 km 는 미적용, 34.7 km 이상은 적용');

% 사용자 설정: 임계값 200 km → 190 km 도 미적용 → none 과 같아야 함
cfg = load_config('config/sejn_chwn_dgnss_lsq.json', root); cfg.output.name = '';
cfg.dgnss.iono_auto_km = 200;  evalc('s200 = run_positioning(cfg);');
cfg.dgnss.iono = 'none';       evalc('sn = run_positioning(cfg);');
v = s200.valid & sn.valid;
check(max(sqrt(sum((s200.x(v, :) - sn.x(v, :)).^2, 2))) < 1e-3, '사용자 설정 iono_auto_km = 200: 190 km 기선도 미적용 (none 과 동일)');

k = numel(R);   % SEJN→CHWN 190 km
check(abs(R(k).b(2)) < abs(R(k).a(2)), '190 km: auto 적용으로 기선 방향 평균 편향 감소 (%+.3f → %+.3f m)', R(k).a(2), R(k).b(2));
end

function v = summ(E, g, ab, cb)
E = E(g, :);
v = [mean(E(:, 3)), mean(E(:, 1:2) * ab), mean(E(:, 1:2) * cb), sqrt(mean(E(:, 3).^2))];
end

function s = ternary(t, a, b)
if t, s = a; else, s = b; end
end
