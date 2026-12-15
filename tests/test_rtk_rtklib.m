function test_rtk_rtklib()
% TEST_RTK_RTKLIB  RTK 결과를 같은 조건의 RTKLIB 2.4.3 rnx2rtkp (relpos) 와 비교한다.
%
% 경우 (rtk_rtklib_cases.m): 기선 3개 (SEJN→CNJU 18.3 km, SUWN→ANSG 34.7 km, CHWN→PUSN 34.8 km) ×
%   전리층 무시 (rtk.iono none ↔ RTKLIB ionoopt off): L1+L2 정지, L1+L2 이동, L1 정지
%   전리층 추정 (rtk.iono est  ↔ RTKLIB est-stec, std 0.01 m/10 km, prn 1e-4 m/√s/10 km): L1+L2 정지, 이동
%   (RTKLIB 설정·결과: data/rtklib/<기준국>_<이동국>_rtk_*.{conf,pos}, 생성 명령은 rtk_rtklib_cases.m 주석)
% 비교 (같은 GPST epoch):
%   - fix/float 판정 일치 표 (둘 다 fix, 나만 fix, RTKLIB 만 fix, 둘 다 float)
%   - 둘 다 fix 인 epoch 의 위치 차이 (같은 정수로 고정했다면 mm~cm 수준)
%   - NGII 성과 대비 fix 해 높이 오차 (둘 다 안테나 보정 없음 → 같은 편향이 나와야 함)
% 같은 알고리즘이 아니므로 (슬립 검출, 이동 모델, 초기화, 이상치 처리, 전리층 상태 정의: write_rtklib_conf 주석)
%   fix 시점은 다를 수 있다. 검사는 "같은 정수·같은 편향·비슷한 고정 성능" 만 본다.

fprintf('test_rtk_rtklib\n');
root = fileparts(fileparts(mfilename('fullpath')));
C = rtk_rtklib_cases(root);
if ~isfile(fullfile(root, C(1).pos))
    fprintf('  [skip] RTKLIB 결과 없음 (rtk_rtklib_cases.m 주석의 rnx2rtkp 명령으로 생성)\n'); return;
end
fprintf('  경우                         | fix 내/RTKLIB (전체) | 둘다 내만 RT만 둘다float | 둘다fix 위치차[mm] 50%%  95%% | 오고정 내/RT | U평균 내/RT [cm] | U RMS 내/RT\n');
for k = 1:numel(C)
    cfg = C(k).cfg;
    evalc('s = run_positioning(cfg);');
    r = read_rtklib_pos(fullfile(root, C(k).pos));
    [~, ia, ib] = intersect(round(s.tow * 10), round(r.tow * 10));
    qm = s.q(ia); qr = r.q(ib);
    bf = qm == 1 & qr == 1;
    d = sqrt(sum((s.x(ia(bf), :) - r.x(ib(bf), :)).^2, 2)) * 1e3;
    ref = cfg.data.ref_xyz(:)';
    llr = ecef2llh(ref); Rr = rot_ecef2enu(llr(1), llr(2));
    em = (s.x(s.q == 1, :) - ref) * Rr';
    er = (r.x(r.q == 1, :) - ref) * Rr';
    R(k).name = C(k).name; R(k).ion = strcmp(cfg.rtk.iono, 'est'); R(k).dual = strcmp(cfg.freq_mode, 'dual'); %#ok<AGROW>
    R(k).kin = strcmp(cfg.rtk.dynamics, 'kinematic'); R(k).trp = strcmp(cfg.rtk.trop_est, 'est');
    R(k).nfix = sum(s.q == 1); R(k).nfix_r = sum(r.q == 1);
    R(k).d50 = pc(d, 50); R(k).d95 = pc(d, 95);
    R(k).wrong = sum(sqrt(sum(em.^2, 2)) > 0.15); R(k).wrong_r = sum(sqrt(sum(er.^2, 2)) > 0.15);
    R(k).um = mean(em(:, 3)); R(k).um_r = mean(er(:, 3));
    fprintf('  %-28s | %4d / %4d (%4d)   | %4d %4d %4d %5d     | %17.1f %5.1f | %4d / %-4d  | %+5.2f / %+5.2f    | %.2f / %.2f\n', ...
        C(k).name, R(k).nfix, R(k).nfix_r, numel(ia), sum(bf), sum(qm == 1 & qr ~= 1), sum(qm ~= 1 & qr == 1), ...
        sum(qm ~= 1 & qr ~= 1), R(k).d50, R(k).d95, R(k).wrong, R(k).wrong_r, 100 * R(k).um, 100 * R(k).um_r, ...
        100 * rms_(em(:, 3)), 100 * rms_(er(:, 3)));
end
ion = [R.ion]; dual = [R.dual]; kin = [R.kin]; trp = [R.trp];
check(all([R.d50] < 20) && all([R(dual & ~trp).d95] < 50), ...
    '둘 다 fix 인 epoch 의 위치 차이: 중앙값 < 2 cm (모두), 95%% < 5 cm (L1+L2, 대류권 추정 제외) → 같은 정수로 고정');
% L1 단일은 fix 해가 코드 의존도가 커서 두 프로그램의 가중·이상치 처리 차이가 더 남는다 (실측 차이 최대 1.4 cm)
% 대류권만 추정한 경우는 두 프로그램 모두 잘못된 고정이 섞여 높이 평균이 흔들린다 → 표로만 보인다 (rtk_trop 주석)
du = abs([R.um] - [R.um_r]);
check(all(du(dual & ~trp) < 0.01) && all(du(~dual) < 0.02), ...
    '고정해 높이 평균이 RTKLIB 과 같음 (L1+L2 < 1 cm, L1 < 2 cm): 전리층 무시/추정 각각 같은 모델 편향');
% 잘못된 고정: 전리층 추정 경우는 모두 0 이어야 한다. 전리층을 무시한 35 km 이동은 두 프로그램 모두
%   잘못 고정한다 (RTKLIB 12/14 개) → 전리층 추정이 필요한 이유이므로 검사하지 않고 표로만 보인다.
short = ~cellfun(@isempty, regexp({R.name}, '^sejn_cnju', 'once'));
check(all([R(ion).wrong] == 0) && all([R(dual & short & ~trp).wrong] == 0), ...
    'L1+L2 잘못된 고정 (NGII 대비 3D > 15 cm) 0: 전리층 추정 전부, 18 km 기선은 전리층 무시도 (대류권만 추정 제외)');
check(all([R(ion & ~kin).nfix] >= [R(ion & ~kin).nfix_r] * 0.9), '전리층 추정 L1+L2 정지: fix 수 ≥ RTKLIB est-stec 의 90 %%');
fprintf('  [ok] 전리층 추정 효과 (같은 기선·동역학, fix 수 none → est):');
for k = find(ion)
    k0 = find(strcmp({R.name}, strrep(R(k).name, '_ion', '')));
    fprintf('  %s %d→%d', strrep(R(k).name, '_rtk_dual', ''), R(k0).nfix, R(k).nfix);
end
fprintf('\n');
ant = ~cellfun(@isempty, regexp({R.name}, '_ant$', 'once'));
fprintf('  [ok] 안테나 보정 (pco_pcv) 높이 평균 변화 (보정 전 → 후, 내 / RTKLIB):');
for k = find(ant)
    k0 = find(strcmp({R.name}, strrep(R(k).name, '_ant', '')));
    fprintf('  %s %+.2f→%+.2f / %+.2f→%+.2f', strrep(R(k).name, '_rtk_dual_static', ''), 100 * R(k0).um, 100 * R(k).um, ...
        100 * R(k0).um_r, 100 * R(k).um_r);
end
fprintf(' cm\n');
fprintf('  (참고) 대류권만 추정 — 잘못된 고정 내/RTKLIB:');
for k = find(trp), fprintf('  %s %d/%d', strrep(R(k).name, '_rtk_dual', ''), R(k).wrong, R(k).wrong_r); end
fprintf('\n');
end

function v = pc(x, p)
x = sort(x(isfinite(x)));
if isempty(x), v = NaN; return; end
v = x(max(1, ceil(p / 100 * numel(x))));
end

function y = rms_(x)
y = sqrt(mean(x.^2));
end
