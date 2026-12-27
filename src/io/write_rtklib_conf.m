function write_rtklib_conf(file, cfg)
% WRITE_RTKLIB_CONF  이 프로그램의 설정(cfg)과 같은 조건의 RTKLIB rnx2rtkp 설정 파일(.conf)을 만든다.
%
%   write_rtklib_conf(file, cfg)
%   실행 예 (RTKLIB 2.4.3 b34):
%     rnx2rtkp -k sejn_spp_rtklib.conf -o sejn_spp.pos <obs.rnx> <nav.rnx>
%
% 대응 관계 (cfg → RTKLIB 옵션):
%   mode 'spp'                → pos1-posmode = single, pos1-frequency = l1
%   systems {'G'}             → pos1-navsys = 1 (GPS),  {'G','E'} → 9,  비트: G 1, R 4, E 8, J 16, C 32 (RTKLIB SYS_*)
%                               Galileo 는 RTKLIB 기본 I/NAV 궤도력(pos1-... 없음, eph_sel 기본 0)과 맞추려면 gal_nav = inav
%   elev_mask_deg             → pos1-elmask
%   snr_mask_dbhz, snr_mask2_dbhz (0 = 끔) → pos1-snrmask_r, _b, _L1, _L2
%   iono 'klobuchar' / 'none' → pos1-ionoopt = brdc / off
%   trop 'saastamoinen'/'none'→ pos1-tropopt = saas / off
%   weight.eratio, a, b       → stats-eratio1, stats-errphase, stats-errphaseel
%       (RTKLIB varerr: σ² = eratio²·(a² + b²/sin el) — 코드 오차를 위상 오차의 eratio 배로 둠)
%   RAIM FDE                  → pos1-posopt5 = off (이 프로그램에 없는 기능이라 끔)
%   출력: xyz-ecef(m), GPST week/tow, 소수 3자리 → read_rtklib_pos 로 읽음
%         (llh 출력은 위경도 1e-9 deg 반올림이 있어 xyz 로 해서 비교 정밀도를 높인다)
% 설계 이유: 비교 조건을 손으로 맞추면 한 항목만 달라도 원인 추적이 어려워진다.
%   같은 cfg 에서 자동으로 만들고, 생성된 .conf 를 결과와 함께 보관해 재현 가능하게 한다.
% 주의: weight.type 이 'rtklib' 이 아니면 RTKLIB 과 가중이 달라 cm 수준 일치는 기대할 수 없다.

% mode 'dgnss' → pos1-posmode = dgps (코드 이중차분, RTKLIB rtkpos relpos)
%   ant2-postype = xyz, ant2-pos1..3 = data.base_xyz (안테나 오프셋 0, PCV 없음)
%   pos2-maxage = dgnss.max_age_s, pos2-armode = off, stats-errphasebl = dgnss.err_bl
%   실행: rnx2rtkp -k <conf> -o <out.pos> <rover obs> <base obs> <nav>
%   (iono/trop 옵션은 RTKLIB DGPS 에서 이동국 SPP 초기값 계산에만 쓰인다. DD 잔차에는
%    전리층 없음, 대류권은 건조 성분 × NMF 가 항상 적용된다 — meas_model_dgnss 기본값과 같음)

% mode 'rtk' → pos1-posmode = static | kinematic (rtk.dynamics), RTKLIB rtkpos relpos (DD 위상·코드 EKF)
%   pos1-frequency = l1 | l1+l2 (주파수별 모호정수, IF 조합 아님), pos1-ionoopt = off (DD 전리층 무시, 단기선)
%   pos2-armode = continuous | fix-and-hold (rtk.ar_mode) | off (rtk.ar_enable = false),  arthres = ar_ratio,  arelmask = ar_elmask_deg,
%   arlockcnt = ar_min_lock,  arminfix = hold_min_fix,  slipthres = slip_gf_m,  maxage = max_age_s
%   stats-prnbias = prn_amb,  stats-stdbias = std_amb0 (2.4.3 의 모호정수 초기 σ),  ant2 = base_xyz (안테나 보정 없음)
%   대류권: RTKLIB relpos 는 tropopt 와 무관하게 DD 잔차에 건조 성분 × NMF 를 넣는다 (rtk.trop = nmf_hydro 와 같음)
%   알려진 차이 (같게 만들 수 없는 것, README 7.9):
%     - 슬립 검출: RTKLIB 은 LLI + GF 1차 차분. 이 프로그램은 GF 선형 예측 + MW (TurboEdit)
%     - 이동(kinematic): RTKLIB (dynamics off) 은 매 epoch 위치를 SPP 로 다시 두고 분산 30² m² (속도 상태 없음),
%       이 프로그램은 위치·속도 WNA 모델
%     - 초기 위치: RTKLIB 은 이동국 SPP, 이 프로그램은 코드 DGNSS
%     - 이상치: RTKLIB 은 사전 잔차 > rejionno(30 m) 제외, 이 프로그램은 5σ 게이팅 + w-검정 + 고정해 잔차 검사

% mode 'ppp' → pos1-posmode = ppp-static | ppp-kine (ppp.dynamics), RTKLIB ppp.c (비차분 IF 위상·코드 EKF)
%   pos1-sateph = precise (SP3 + CLK 를 rnx2rtkp 명령행 파일로), pos1-ionoopt = dual-freq (IF), pos1-tropopt = est-ztd,
%   pos1-tidecorr = on (고체조석, ppp.tide), posopt1 = 위성 PCV (ppp.sat_ant), posopt2 = 수신기 PCV,
%   posopt3 = wind-up (ppp.windup), posopt4 = 식 위성 제거 off, ant1-anttype = '*' + file-satantfile/rcvantfile = ANTEX,
%   pos2-armode = off (float), stats-prnbias = prn_amb, stats-prntrop = prn_trop
%   실행: rnx2rtkp -k <conf> -o <out.pos> <obs> <nav> <sp3 ...> <clk>
%   알려진 차이: RTKLIB 2.4.3 은 Bias-SINEX OSB 를 읽지 못한다 → C1C 코드 Bias(−0.3 ~ +0.7 m) 미보정.
%     위상이 위치를 정하는 정지 PPP 에서는 수렴 뒤 영향이 작지만 초기 수렴에는 차이가 난다.
if ~any(strcmpi(cfg.mode, {'spp', 'dgnss', 'rtk', 'ppp'}))
    error('write_rtklib_conf:mode', 'RTKLIB 비교 설정은 spp, dgnss, rtk, ppp 만 지원합니다.');
end
onoff = @(t) ternary(t, 'on', 'off');
is_ppp = strcmpi(cfg.mode, 'ppp');
iono = ternary(strcmpi(cfg.iono, 'klobuchar'), 'brdc', 'off');
% 신호 (freq_mode, signals.G):
%   single L1  → pos1-frequency = l1
%   dual L1+L2 → pos1-frequency = l1+l2, pos1-ionoopt = dual-freq (RTKLIB IFLC: zdres_sat 에서 IF 조합,
%                varerr 분산 ×3, IF 위상 필요). RTKLIB 2.4.3 의 IF 는 주파수 인덱스 0·1 (L1·L2) 만 쓰므로
%                L1+L5 는 비교 설정을 만들 수 없다.
%   코드 고정: misc-rnxopt1/2 = '-GL1C -GL2W' 처럼 주면 RTKLIB getcodepri 가 그 코드만 우선순위 15,
%                나머지 0 으로 둔다 (위성마다 L2W/L2C 가 섞이지 않게, 내 쪽 signal_plan 과 같은 규칙).
sp = signal_plan(cfg);
% RTKLIB 2.4.3 의 둘째 주파수 자리(인덱스 1)에 들어가는 대역: GPS·QZSS L2 ('2'), Galileo E5b ('7'), BeiDou B2I ('7')
%   (Galileo E5a, BeiDou B3I 는 인덱스 2 이상이라 l1+2 로는 쓰이지 않는다)
dual_band = struct('G', '12', 'J', '12', 'E', '17', 'C', '27', 'R', '12');
if sp.nf == 2
    if ~all(arrayfun(@(s) strcmp(sp.by.(s).band, dual_band.(s)), sp.sys))
        error('write_rtklib_conf:freq', ['RTKLIB 2.4.3 비교 설정은 이중 주파수 GPS L1+L2, Galileo E1+E5b, ' ...
            'BeiDou B1I+B2I 만 지원합니다 (요청: %s).'], sp.label);
    end
    % RTKLIB 2.4.3 b34 의 표기는 'l1+2' ('1:l1,2:l1+2,...'). 'l1+l2' 는 2.4.2 표기라 2.4.3 에서는
    % "invalid option value" 경고 후 기본값(nf = 2)이 쓰인다 → 이전 DGPS 이중 주파수 비교 결과는 같았음.
    freq = 'l1+2';
    iono = 'dual-freq';                           % rtk 는 아래 mode 분기에서 다시 정함
elseif all(arrayfun(@(s) sp.by.(s).band == ternary(s == 'C', '2', '1'), sp.sys))
    % 단일 주파수: 시스템마다 RTKLIB 2.4.3 의 주파수 인덱스 0 에 들어가는 신호여야 한다.
    %   GPS·QZSS L1, Galileo E1, GLONASS G1 은 RINEX 대역 '1', BeiDou B1I 는 대역 '2' (C2I) 이지만
    %   RTKLIB 2.4.3 code2idx 는 B1I 를 L1 자리(인덱스 0)로 둔다 → 모두 pos1-frequency = l1.
    %   (첫 시스템의 대역만 보면 BeiDou 단독 설정을 잘못 거부한다)
    freq = 'l1';
else
    error('write_rtklib_conf:freq', 'RTKLIB 비교 설정은 단일 주파수 L1/E1/G1/B1I 만 지원합니다 (요청: %s).', sp.label);
end
% 시스템마다 코드 고정 (RTKLIB getcodepri: '-GL1C', '-EL7X', '-CL2I' …, 접두 문자 = 시스템)
ro = {};
for s = sp.sys
    ro = [ro, cellfun(@(c) ['-' s 'L' c(2:3)], sp.by.(s).codes, 'UniformOutput', false)]; %#ok<AGROW>
end
rnxopt = strjoin(ro, ' ');
trop = ternary(strcmpi(cfg.trop, 'saastamoinen'), 'saas', 'off');
rb = cfg.data.base_xyz;
if numel(rb) ~= 3, rb = [0 0 0]; end           % spp, ppp 에는 기준국 없음 (ant2 줄은 rtk 에서만 씀)
ant_lines = {
        'ant1-postype       =llh'
        'ant1-anttype       ='
        'ant1-antdele       =0'
        'ant1-antdeln       =0'
        'ant1-antdelu       =0'
        'ant2-postype       =xyz'
        sprintf('ant2-pos1          =%.4f', rb(1))
        sprintf('ant2-pos2          =%.4f', rb(2))
        sprintf('ant2-pos3          =%.4f', rb(3))
        'ant2-anttype       ='
        'ant2-antdele       =0'
        'ant2-antdeln       =0'
        'ant2-antdelu       =0'
        };
antfile = '';
if strcmpi(cfg.mode, 'rtk')
    rc = cfg.rtk;
    % 수신기 안테나 보정: rtk.ant_corr ≠ 'none' → ant1/2-anttype = '*' (RTKLIB postpos 가 RINEX 헤더의 안테나 종류와
    %   DELTA H/E/N 을 그대로 씀) + file-rcvantfile = ANTEX. RTKLIB 2.4.3 은 PCO·PCV(NOAZI) 를 함께 적용하므로
    %   'pco' (PCV 없음) 는 같은 조건을 만들 수 없다 → 'pco_pcv' 로만 비교할 것.
    if ~strcmpi(rc.ant_corr, 'none')
        % rtk.ant_type_rover / ant_type_base (헤더 대신 지정한 안테나) 는 '*' 로 전달되지 않는다 → 비교 조건이 다름을 알린다
        if (isfield(rc, 'ant_type_rover') && ~isempty(strtrim(rc.ant_type_rover))) || ...
           (isfield(rc, 'ant_type_base') && ~isempty(strtrim(rc.ant_type_base)))
            warning('write_rtklib_conf:anttype', ['rtk.ant_type_rover/base 지정은 RTKLIB 설정에 반영되지 않습니다 ' ...
                '(RTKLIB 은 RINEX 헤더 안테나를 씀). 비교 조건이 다릅니다.']);
        end
        ant_lines = regexprep(ant_lines, '^(ant[12]-anttype\s+=).*$', '$1*');
        ant_lines = ant_lines(cellfun(@isempty, regexp(ant_lines, '^ant[12]-antdel', 'once')));
        antfile = cfg.data.antex;
        if isfield(cfg, 'root') && ~isfile(antfile), antfile = fullfile(cfg.root, antfile); end
    end
    arm = struct('continuous', 'continuous', 'fix_and_hold', 'fix-and-hold');
    if rc.ar_enable, armode = arm.(lower(rc.ar_mode)); else, armode = 'off'; end
    % RTKLIB 2.4.3 에는 부분 모호정수 결정이 없다 → ar_subset 은 옮기지 않는다 (비교는 'full' 로)
    mode_lines = [{
        ['pos1-posmode       =' lower(rc.dynamics)]
        ['pos2-armode        =' armode]
        'pos2-gloarmode     =off'
        sprintf('pos2-arthres       =%g', rc.ar_ratio)
        sprintf('pos2-arlockcnt     =%g', rc.ar_min_lock)
        sprintf('pos2-arelmask      =%g', rc.ar_elmask_deg)
        sprintf('pos2-arminfix      =%g', rc.hold_min_fix)
        'pos2-elmaskhold    =0'
        'pos2-aroutcnt      =5'
        sprintf('pos2-maxage        =%g', rc.max_age_s)
        sprintf('pos2-slipthres     =%g', rc.slip_gf_m)
        'pos2-rejionno      =30'
        'pos2-niter         =1'
        'pos2-baselen       =0'
        'pos2-basesig       =0'
        sprintf('stats-prnbias      =%g', rc.prn_amb)
        sprintf('stats-stdbias      =%g', rc.std_amb0)
        sprintf('stats-stdiono      =%g', rc.std_iono)
        sprintf('stats-prniono      =%g', rc.prn_iono)
        sprintf('stats-stdtrop      =%g', rc.std_trop)
        sprintf('stats-prntrop      =%g', rc.prn_trop)
        }; ant_lines];
    errbl = 0;
    % 전리층: rtk.iono = 'est' → est-stec (RTKLIB udion: 천정 상태 × 매핑, σ ∝ 기선/10 km), 아니면 off
    %   (RTKLIB relpos 에서 brdc 는 DD 잔차에 쓰이지 않으므로 off 와 같다)
    %   'auto' → 이중 주파수 + 기선 ≥ iono_auto_km 이면 est-stec. RTKLIB 은 실행 중 전환이 없으므로
    %   기선은 data.ref_xyz (이동국 기준좌표) − base_xyz 로 한 번 정한다 (ref_xyz 가 없으면 off).
    use_ion = strcmpi(rc.iono, 'est');
    if strcmpi(rc.iono, 'auto') && sp.nf >= 2 && numel(cfg.data.ref_xyz) == 3
        use_ion = norm(cfg.data.ref_xyz(:) - rb(:)) >= rc.iono_auto_km * 1e3;
    end
    iono = ternary(use_ion, 'est-stec', 'off');
    % 대류권: rtk.trop_est 'est' (또는 'auto' + 기선 ≥ trop_auto_km) → est-ztd (이동국·기준국 ZWD 상태,
    %   RTKLIB udtrop: 초기 0.15 m, σ = stdtrop). 아니면 off (건조 × NMF 는 tropopt 와 무관하게 relpos 가 적용)
    use_trp = strcmpi(rc.trop_est, 'est');
    if strcmpi(rc.trop_est, 'auto') && numel(cfg.data.ref_xyz) == 3
        use_trp = norm(cfg.data.ref_xyz(:) - rb(:)) >= rc.trop_auto_km * 1e3;
    end
    trop = ternary(use_trp, 'est-ztd', 'off');
elseif strcmpi(cfg.mode, 'ppp')
    pc = cfg.ppp;
    antfile = cfg.data.antex;
    if isfield(cfg, 'root') && ~isfile(antfile), antfile = fullfile(cfg.root, antfile); end
    pm = ternary(strcmpi(pc.dynamics, 'kinematic'), 'ppp-kine', 'ppp-static');
    mode_lines = {
        ['pos1-posmode       =' pm]
        'pos2-armode        =off'
        sprintf('pos2-slipthres     =%g', cfg.rtk.slip_gf_m)
        'pos2-rejionno      =30'
        'pos2-niter         =1'
        sprintf('stats-prnbias      =%g', pc.prn_amb)
        sprintf('stats-prntrop      =%g', pc.prn_trop)
        'ant1-postype       =llh'
        ['ant1-anttype       =' ternary(strcmpi(pc.ant_corr, 'none'), '', '*')]
        ['file-satantfile    =' ternary(pc.sat_ant, antfile, '')]
        };
    if strcmpi(pc.ant_corr, 'none'), antfile = ''; end
    errbl = 0;
    iono = 'dual-freq';
    trop = 'est-ztd';
elseif strcmpi(cfg.mode, 'dgnss')
    mode_lines = {
        'pos1-posmode       =dgps'
        'pos2-armode        =off'
        sprintf('pos2-maxage        =%g', cfg.dgnss.max_age_s)
        'pos2-niter         =1'
        'ant1-postype       =llh'
        'ant1-anttype       ='
        'ant1-antdele       =0'
        'ant1-antdeln       =0'
        'ant1-antdelu       =0'
        'ant2-postype       =xyz'
        sprintf('ant2-pos1          =%.4f', rb(1))
        sprintf('ant2-pos2          =%.4f', rb(2))
        sprintf('ant2-pos3          =%.4f', rb(3))
        'ant2-anttype       ='
        'ant2-antdele       =0'
        'ant2-antdeln       =0'
        'ant2-antdelu       =0'
        };
    errbl = cfg.dgnss.err_bl;
else
    mode_lines = {'pos1-posmode       =single'};
    errbl = 0;
end
snr_on = cfg.snr_mask_dbhz > 0 || (strcmpi(cfg.freq_mode, 'dual') && cfg.snr_mask2_dbhz > 0);
L = [{
    '# RTKLIB 2.4.3 rnx2rtkp options - generated by write_rtklib_conf.m (GNSS_positioning_algorithm)'}
    mode_lines
    {
    ['pos1-frequency     =' freq]
    'pos1-soltype       =forward'
    sprintf('pos1-elmask        =%g', cfg.elev_mask_deg)
    sprintf('pos1-snrmask_r     =%s', onoff(snr_on))
    sprintf('pos1-snrmask_b     =%s', onoff(snr_on))
    sprintf('pos1-snrmask_L1    =%s', strjoin(repmat({sprintf('%g', cfg.snr_mask_dbhz)}, 1, 9), ','))
    sprintf('pos1-snrmask_L2    =%s', strjoin(repmat({sprintf('%g', cfg.snr_mask2_dbhz)}, 1, 9), ','))
    'pos1-dynamics      =off'
    ['pos1-tidecorr      =' onoff(is_ppp && cfg.ppp.tide)]
    sprintf('pos1-ionoopt       =%s', iono)
    sprintf('pos1-tropopt       =%s', trop)
    ['pos1-sateph        =' ternary(is_ppp, 'precise', 'brdc')]
    ['pos1-posopt1       =' onoff(is_ppp && cfg.ppp.sat_ant)]
    ['pos1-posopt2       =' onoff(is_ppp && strcmpi(cfg.ppp.ant_corr, 'pco_pcv'))]
    ['pos1-posopt3       =' onoff(is_ppp && cfg.ppp.windup)]
    'pos1-posopt4       =off'
    'pos1-posopt5       =off'
    'pos1-posopt6       =off'
    'pos1-exclsats      ='
    sprintf('pos1-navsys        =%d', navsys_mask(cfg))
    'out-solformat      =xyz'
    'out-outhead        =on'
    'out-outopt         =on'
    'out-timesys        =gpst'
    'out-timeform       =tow'
    'out-timendec       =3'
    'out-height         =ellipsoidal'
    'out-solstatic      =all'
    'out-outstat        =off'
    sprintf('stats-eratio1      =%g', cfg.weight.eratio)
    sprintf('stats-eratio2      =%g', cfg.weight.eratio)
    sprintf('stats-errphase     =%g', cfg.weight.a)
    sprintf('stats-errphaseel   =%g', cfg.weight.b)
    sprintf('stats-errphasebl   =%g', errbl)
    'stats-errdoppler   =1'
    'misc-timeinterp    =off'
    }];
if sp.nf == 2
    L = [L; {['misc-rnxopt1       =' rnxopt]; ['misc-rnxopt2       =' rnxopt]}];
end
if ~isempty(antfile)
    L = [L; {['file-rcvantfile    =' antfile]}];
end
d = fileparts(file);
if ~isempty(d) && ~isfolder(d), mkdir(d); end
fid = fopen(file, 'w');
if fid < 0, error('write_rtklib_conf:open', '파일을 열 수 없습니다: %s', file); end
fprintf(fid, '%s\n', L{:});
fclose(fid);
end

function m = navsys_mask(cfg)
% RTKLIB pos1-navsys 비트마스크 (rtklib.h: SYS_GPS 0x01, SYS_GAL 0x08, SYS_QZS 0x10)
bits = struct('G', 1, 'R', 4, 'E', 8, 'J', 16, 'C', 32);
m = 0;
if ~isfield(cfg, 'systems') || isempty(cfg.systems), m = 1; return; end
sl = cellstr(cfg.systems);
for s = sl(:)'                  % 가로·세로 셀 배열 모두 (for 는 열 단위로 돈다)
    m = m + bits.(s{1});
end
end

function s = ternary(t, a, b)
if t, s = a; else, s = b; end
end
