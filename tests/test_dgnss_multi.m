function test_dgnss_multi()
% TEST_DGNSS_MULTI  다중 GNSS 코드 DGNSS (단일 주파수, LSQ) 검사: CHWN→PUSN 34.8 km, 2026-12-01.
%
% 모델 (meas_model_dgnss):
%   단일차분 SD_s = P_rover − P_base (위성 s) 에서 위성 시계·궤도·TGD/BGD 는 모든 시스템에서 소거.
%   남는 것은 수신기 쪽 시스템별 지연 차이 → 상대 시계 c·Δdt_r + 시스템별 상대 ISB (GPS 기준, rcv_clock).
%   SD_s = Δρ_s + c·Δdt_r + ΔISB_sys(s) + ε   (ΔISB_G = 0)
%   RTKLIB DGPS 는 시스템마다 기준 위성을 잡아 이중차분 → 시스템별 시계를 소거하는 것과 같은 해.
%   GLONASS: 측정 분산 × efact_glo² (1.5²), 수신기 코드 IFB(주파수 채널별 편향)는 모형화하지 않음.
% 신호: GPS C1C, Galileo C1X (E1), GLONASS C1C (G1, FDMA), BeiDou C2I (B1I).
% 데이터: NGII RINEX 3.05 (PUSN Trimble NetR9, CHWN Trimble Alloy) — 두 관측소 모두 BeiDou B1I 기록.
%   (DAE2 [BKG, Javad, RINEX 4] 는 MEO·IGSO 의 B1I 코드·위상이 함께 ±100 m 흔들려 쓸 수 없었음:
%    2026-12-01·02 모두, RTKLIB BeiDou 단독 SPP 도 해 0개)
%
%   1) 기본 설정 정확도 (기준 = PUSN NGII 성과): 시스템을 더할수록 수평·높이 RMS 감소, 상대 ISB 안정
%   2) RTKLIB 2.4.3 DGPS 비교 (6 조합, test_dgnss_rtklib 과 같은 조건 + nav_compat = "rtklib")
%      RTKLIB 결과 만들기 (sy = g, c, gc, ge, gec, grec):
%        c = load_config('config/chwn_pusn_dgnss_lsq.json'); c.data.obs/base_obs = RINEX 3 파일 (아래 obs_r3);
%        c.signals.E = 'C1X'; c.signals.R = 'C1C'; c.signals.C = 'C2I'; c.dgnss.iono = 'none'; c.systems = {...};
%        write_rtklib_conf('data/rtklib/chwn_pusn_r3_dgps_<sy>_rtklib.conf', c)
%        rnx2rtkp -k <conf> -o data/rtklib/chwn_pusn_r3_dgps_<sy>.pos <PUSN .rnx> <CHWN .rnx> <BRDC MN .rnx>

fprintf('test_dgnss_multi\n');
root = fileparts(fileparts(mfilename('fullpath')));
obs_r3 = @(st) sprintf('data/raw/daily/%s00KOR_R_20263350000_01D_30S_MO.rnx', st);
if ~isfile(fullfile(root, obs_r3('PUSN'))) || ~isfile(fullfile(root, obs_r3('CHWN')))
    fprintf('  [skip] CHWN/PUSN RINEX 3 관측 파일 없음\n'); return;
end
c = load_config('config/chwn_pusn_dgnss_lsq.json', root);
c.data.obs = obs_r3('PUSN'); c.data.base_obs = obs_r3('CHWN');
c.signals.E = 'C1X'; c.signals.R = 'C1C'; c.signals.C = 'C2I';
c.output.name = '';
ref = c.data.ref_xyz(:)';
fprintf('  CHWN→PUSN %.1f km, 단일 주파수, 기본 설정 (dgnss.iono = auto → Klobuchar 양쪽 적용)\n', norm(ref - c.data.base_xyz(:)') / 1e3);

% ---- 1) 기본 설정 정확도
syss = {'G', 'C', 'GC', 'GE', 'GEC', 'GREC'};
fprintf('  조합   유효  위성수 | H_RMS  U_RMS  H_95 [m] | 상대 ISB 평균 (표준편차) [m]\n');
A = struct();
for q = 1:numel(syss)
    sy = syss{q};
    cq = c; cq.systems = cellstr(sy')';
    evalc('s = run_positioning(cq);');
    v = s.valid; E = enu_errors(s, ref); E = E(v, :); S = error_stats(E);
    isb = '';
    if ~isempty(s.isb)
        mu = mean(s.isb(v, :), 1, 'omitnan'); sd = std(s.isb(v, :), 0, 1, 'omitnan');
        for j = 1:numel(s.isb_sys), isb = [isb sprintf('%s %+.2f (%.2f)  ', s.isb_sys(j), mu(j), sd(j))]; end %#ok<AGROW>
        A.(sy).isb_sd = sd;
    else
        A.(sy).isb_sd = [];
    end
    fprintf('  %-5s %5d  %5.1f  | %5.3f  %5.3f  %5.3f    | %s\n', sy, sum(v), mean(s.ns(v)), S.H.rms, S.U.rms, S.H.p95, isb);
    A.(sy).n = sum(v); A.(sy).H = S.H.rms; A.(sy).U = S.U.rms;
end
check(all(cellfun(@(sy) A.(sy).n, syss) == 2880), '모든 조합 2880 epoch 유효 (χ² 검정 통과)');
for sy = {'GC', 'GE'}
    check(A.(sy{1}).H < 0.9 * A.G.H && A.(sy{1}).U < 0.9 * A.G.U, ...
        '%s: GPS 단독보다 H %.3f < 0.9×%.3f, U %.3f < 0.9×%.3f m', sy{1}, A.(sy{1}).H, A.G.H, A.(sy{1}).U, A.G.U);
end
check(A.GEC.H < min(A.GC.H, A.GE.H) && A.GEC.U < min(A.GC.U, A.GE.U) && A.GREC.H < A.GEC.H && A.GREC.U < A.GEC.U, ...
    '시스템 추가마다 개선: H %.3f → %.3f → %.3f, U %.3f → %.3f → %.3f m (GE → GEC → GREC)', ...
    A.GE.H, A.GEC.H, A.GREC.H, A.GE.U, A.GEC.U, A.GREC.U);
check(max(A.GREC.isb_sd) < 0.5, 'G+R+E+C 상대 ISB 하루 표준편차 최대 %.2f m (< 0.5 m: 상수에 가까운 수신기 편향)', max(A.GREC.isb_sd));

% ---- 2) RTKLIB 2.4.3 DGPS 비교
fpos = @(sy) fullfile(root, 'data', 'rtklib', sprintf('chwn_pusn_r3_dgps_%s.pos', lower(sy)));
if ~all(cellfun(@(sy) isfile(fpos(sy)), syss))
    fprintf('  [skip] RTKLIB 결과 없음 (data/rtklib/chwn_pusn_r3_dgps_*.pos)\n'); return;
end
fprintf('  RTKLIB 비교: 조합  공통  RTK누락 내누락 | 사전정보 반영 3D RMS  최대 [mm] | H/U RMS [m] RTKLIB  /  내 해\n');
for q = 1:numel(syss)
    sy = syss{q};
    cr = c; cr.systems = cellstr(sy')';
    cr.dgnss.iono = 'none'; cr.lsq.validate = false; cr.fde.method = 'none'; cr.nav_compat = 'rtklib';
    evalc('s1 = run_positioning(cr);');
    % RTKLIB DGPS 의 이동국 SPP 사전정보 (분산 30² m²) 를 내 해에 반영 (test_dgnss_rtklib 설명 (1))
    cs = load_config('config/sejn_spp_lsq.json', root); cs.output.name = '';
    cs.data.obs = c.data.obs; cs.data.ref_xyz = ref; cs.signals = c.signals; cs.systems = cr.systems;
    cs.fde.method = 'none'; cs.nav_compat = 'rtklib';
    evalc('sp = run_positioning(cs);');
    rt = read_rtklib_pos(fpos(sy));
    C = compare_rtklib(s1, rt, ref);
    d1 = zeros(C.n_common, 1);
    for j = 1:C.n_common
        i = C.i_mine(j);
        P = reshape(s1.Pxyz(i, :, :), 3, 3);
        xp = s1.x(i, :)';
        if sp.valid(i), xp = xp + P / (P + 30^2 * eye(3)) * (sp.x(i, :) - s1.x(i, :))'; end
        d1(j) = norm(xp' - rt.x(C.i_rtk(j), :));
    end
    Er = enu_errors(rt, ref); Em = enu_errors(s1, ref);
    Sr = error_stats(Er(rt.valid, :)); Sm = error_stats(Em(s1.valid, :));
    fprintf('              %-5s %5d  %4d  %4d  |        %5.2f  %6.2f          | %.3f/%.3f  /  %.3f/%.3f\n', sy, C.n_common, ...
        C.n_rtk_missing, C.n_mine_missing, 1e3 * sqrt(mean(d1.^2)), 1e3 * max(d1), Sr.H.rms, Sr.U.rms, Sm.H.rms, Sm.U.rms);
    check(C.n_common == 2880 && C.n_mine_missing == 0 && sqrt(mean(d1.^2)) < 0.003 && max(d1) < 0.015, ...
        '%s: RTKLIB DGPS 와 공통 %d epoch, 사전정보 반영 3D RMS %.2f mm (< 3 mm), 최대 %.2f mm (< 15 mm)', ...
        sy, C.n_common, 1e3 * sqrt(mean(d1.^2)), 1e3 * max(d1));
end
end
