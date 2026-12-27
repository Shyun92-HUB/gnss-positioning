function nav = read_rinex_nav(file, opts)
% READ_RINEX_NAV  RINEX 항법(방송궤도력) 파일에서 케플러 궤도력(GPS·Galileo·QZSS)과 Klobuchar 계수를 읽는다.
%
%   nav = read_rinex_nav(file)             % file: 이름 하나, 또는 여러 날을 처리할 때 이름 목록(cell)
%   nav = read_rinex_nav(file, opts)    % opts.systems = 'G' (기본) 또는 'GEJ' 처럼 여러 개
%   opts.progress - (선택) 레코드마다 progress(k, K) 를 부른다 (진행 표시, read_rinex_obs 와 같음)
%
% 지원 버전: RINEX 2.x GPS 항법('N'), RINEX 3.0x 항법(혼합 'M' 또는 단일 시스템).
%   지원 시스템: G(GPS), E(Galileo), J(QZSS), C(BeiDou) 는 같은 케플러 매개변수 8줄 레코드 → nav.eph.
%   R(GLONASS)은 위치·속도·가속도 상태벡터 4줄 레코드 → nav.geph (아래 read_geph 머리말),
%   위성별 주파수 채널 → nav.glo_frq (27×1, 슬롯 번호 순). opts.leap_sec: 머리말에 윤초가 없을 때.
%
% 출력: nav
%   .version, .file, .systems
%   .ion_alpha (1×4), .ion_beta (1×4)  GPS Klobuchar 계수 (v2: ION ALPHA/BETA, v3: IONOSPHERIC CORR GPSA/GPSB)
%   .leap_sec
%   .eph : 궤도력 표 (struct of arrays, K×1 열 벡터들 — Python 에서는 dict of numpy arrays)
%       sys(char), sat, prn, toc_week, toc_tow, af0, af1, af2, iode, crs, deln, M0, cuc, e, cus, sqrtA,
%       toe, cic, Omega0, cis, i0, crc, omega, OmegaDot, idot, code_l2, week, l2p,
%       sva, health, tgd, iodc, ttr, fit, src, tgd2, toes
%       (week = toe 의 GPS 주, toc 와 같은 주가 되도록 정렬됨. 모든 시각은 GPST)
%
% 레코드 형식 (IS-GPS-200 의 방송궤도력 매개변수, 8줄 × 최대 4개, D19.12):
%   0: PRN, toc(연월일시분초), af0, af1, af2
%   1: IODE, Crs, Δn, M0          2: Cuc, e, Cus, √A
%   3: toe, Cic, Ω0, Cis          4: i0, Crc, ω, Ω̇
%   5: IDOT, L2코드, GPS주, L2P    6: SV정확도(URA, m), 건강상태, TGD, IODC
%   7: 전송시각(ttr), 적합구간(fit)
%   v2 와 v3 는 열 위치만 1칸 다르다 (v3 는 'G01' 처럼 시스템 문자가 붙고 연도가 4자리).
%
% Galileo 레코드에서 같은 칸의 뜻이 다른 것 (RINEX 3.04 Table A8, Galileo OS SIS ICD):
%   1: IODnav → iode          5: 데이터 출처(data sources) → src,  GAL 주(= GPS 주 번호) → week
%   6: SISA [m] → sva,  건강 비트 → health,  BGD E5a/E1 → tgd,  BGD E5b/E1 → tgd2   (iodc 는 NaN)
%   src 비트: 0 I/NAV E1-B, 1 F/NAV E5a-I, 2 I/NAV E5b-I, 8 시계(af0-2, toc)가 E5a·E1 기준, 9 E5b·E1 기준
%   - 같은 위성·같은 IODnav 라도 I/NAV(E1/E5b 시계)와 F/NAV(E1/E5a 시계)는 시계 기준이 달라
%     af0 이 수 ns 다르다. 둘을 모두 남기고(중복 키에 src 포함) 어느 것을 쓸지는 select_eph 가 정한다.
%   - Galileo 시스템 시각(GST)은 GPS 시각과 정수 초 차이가 없고, RINEX 는 GAL 주를 GPS 주 번호로 적는다.
%     GPS-Galileo 시각차(GGTO, 수 ns)는 수신기 쪽 시스템 간 편향(ISB) 상태가 흡수하므로 보정하지 않는다.
%
% BeiDou 레코드 (RINEX 3.04 Table A14, BDS-SIS-ICD B1I):
%   0: toc 는 BDT 달력     1: AODE → iode       3: toe = BDT 주중 초      5: BDT 주 → week (예비 칸 2개)
%   6: SV 정확도 [m] → sva,  SatH1 → health,  TGD1 (B1I/B3I) → tgd,  TGD2 (B2I/B3I) → tgd2
%   7: ttr (BDT 주중 초),  AODC → iodc
%   시각은 모두 GPST 로 바꿔 둔다: t_GPST = t_BDT + 14 s, GPS 주 = BDT 주 + 1356 (RTKLIB bdt2gpst).
%   방송 위성시계는 B3I 기준이라 B1I 단일 주파수에는 dts − TGD1 을 쓴다 (sat_posclk, RTKLIB prange).
%
% 설계 이유:
%   - 두 버전의 차이를 "열 오프셋(off)" 하나로 흡수해 레코드 해석 코드를 공유한다.
%   - 병합 BRDC 파일에는 같은 궤도력이 여러 번(다른 수신국에서 받은 사본) 들어 있으므로
%     (위성, 주, toe, IODE, src, toc) 기준으로 중복을 제거한다.
%     toc 를 넣는 이유: BeiDou 는 궤도(toe, AODE)는 그대로 두고 시계만 다시 맞춘 레코드를 따로 보낸다
%     (SEJN 2026-12-01 C28: toe 07:00, toc 07:12, af0 차이 1.6 ns). 이것은 사본이 아니라 새 시계다.
%     select_eph 는 같은 toe 중 ttr 이 늦은 것을 고르므로 새 시계를 쓴다 (RTKLIB seleph 와 같은 결과).
%   - Fortran 'D' 지수 표기(0.1D-07)는 'E' 로 바꿔 읽는다.
%   - 시스템별 칸 뜻 차이는 표를 다 읽은 뒤 열을 옮기는 것으로 처리해, 레코드 해석은 하나로 둔다.

if nargin < 2 || isempty(opts), opts = struct(); end
if ~isfield(opts, 'systems'), opts.systems = 'G'; end
if ~isfield(opts, 'progress'), opts.progress = @(varargin) []; end
sys_sel = unique(char(opts.systems));
bad = setdiff(sys_sel, 'GEJCR');
if ~isempty(bad)
    error('read_rinex_nav:sys', '궤도력은 G, E, J, C, R 만 지원합니다 (요청: %s).', sys_sel);
end
kep_sel = setdiff(sys_sel, 'R');        % 케플러 8줄 레코드 시스템 (GLONASS 는 상태벡터라 따로 읽는다)

if iscell(file)                         % 파일 여러 개: 하나씩 읽어 잇는다
    nav = nav_concat(cellfun(@(f) read_rinex_nav(f, opts), file(:)', 'UniformOutput', false));
    return;
end
file = char(file);
txt = fileread(file);
L = regexp(txt, '\r?\n', 'split');
ver = str2double(L{1}(1:9));
typ = L{1}(21);
if typ ~= 'N'
    error('read_rinex_nav:type', '항법 파일이 아닙니다(type=%c): %s', typ, file);
end
if ver >= 4
    error('read_rinex_nav:version', 'RINEX %.2f 항법은 아직 지원하지 않습니다.', ver);
end

if ver < 3 && any(sys_sel ~= 'G')
    error('read_rinex_nav:sys', 'RINEX 2 항법 파일은 GPS 만 읽습니다. 다중 GNSS 는 RINEX 3 혼합(BRDC ... MN) 파일을 쓰세요.');
end

nav.version = ver;
nav.file = file;
nav.systems = sys_sel;
% Galileo 궤도력 종류 (select_eph 가 사용): 'inav'(E1/E5b 시계, RTKLIB 기본) | 'fnav'(E1/E5a 시계)
nav.gal_nav = 'inav';
if isfield(opts, 'gal_nav') && ~isempty(opts.gal_nav), nav.gal_nav = lower(char(opts.gal_nav)); end
if ~any(strcmp(nav.gal_nav, {'inav', 'fnav'}))
    error('read_rinex_nav:gal_nav', 'gal_nav = "%s" 는 지원하지 않습니다. 가능한 값: inav, fnav', nav.gal_nav);
end
nav.ion_alpha = nan(1, 4);
nav.ion_beta  = nan(1, 4);
nav.leap_sec  = NaN;

% ---------------- 헤더
i = 2;
while i <= numel(L)
    ln = L{i};
    i = i + 1;
    if numel(ln) <= 60, continue; end
    lab = strtrim(ln(61:end));
    switch lab
        case 'ION ALPHA'                       % v2: 2X,4D12.4
            nav.ion_alpha = parse_d(ln, [3 15 27 39], 12);
        case 'ION BETA'
            nav.ion_beta  = parse_d(ln, [3 15 27 39], 12);
        case 'IONOSPHERIC CORR'                % v3: A4,1X,4D12.4
            if strncmp(ln, 'GPSA', 4)
                nav.ion_alpha = parse_d(ln, [6 18 30 42], 12);
            elseif strncmp(ln, 'GPSB', 4)
                nav.ion_beta  = parse_d(ln, [6 18 30 42], 12);
            end
        case 'LEAP SECONDS'
            nav.leap_sec = str2double(ln(1:6));
        case 'END OF HEADER'
            break;
    end
end

% ---------------- 본문: 선택한 시스템의 케플러 레코드 시작 줄 찾기
if ver < 3
    off = 0;
    % v2: 첫 줄은 I2 PRN (2열이 숫자), 연속 줄은 3칸 공백으로 시작
    is_start = cellfun(@(s) numel(s) >= 22 && s(2) ~= ' ', L(i:end));
else
    off = 1;
    % v3: 레코드 첫 줄만 시스템 문자로 시작, 연속 줄은 공백으로 시작.
    %   GLONASS(4줄)·SBAS(4줄)·BeiDou 등 선택하지 않은 시스템의 레코드는 시작 줄이 아니므로 건너뛴다.
    is_start = cellfun(@(s) numel(s) >= 23 && any(s(1) == kep_sel), L(i:end));
end
starts = find(is_start) + i - 1;
i_body = i;

K = numel(starts);
V = nan(K, 31);
prn = zeros(K, 1);
sysv = repmat('G', K, 1);
toc_cal = zeros(K, 6);
nrec = 0;
for k = 1:K
    s = starts(k);
    opts.progress(k, K);
    if s + 7 > numel(L), break; end
    [v, p, tc] = parse_record(L(s:s + 7), off);
    nrec = nrec + 1;
    V(nrec, :) = v;
    prn(nrec) = p;
    if off == 1, sysv(nrec) = L{s}(1); end
    toc_cal(nrec, :) = tc;
end
V = V(1:nrec, :); prn = prn(1:nrec); sysv = sysv(1:nrec); toc_cal = toc_cal(1:nrec, :);

% ---------------- 표 구성
[tw, tt] = cal2gpst(toc_cal(:,1), toc_cal(:,2), toc_cal(:,3), toc_cal(:,4), toc_cal(:,5), toc_cal(:,6));
names = {'af0','af1','af2','iode','crs','deln','M0','cuc','e','cus','sqrtA', ...
         'toe','cic','Omega0','cis','i0','crc','omega','OmegaDot','idot','code_l2', ...
         'week','l2p','sva','health','tgd','iodc','ttr','fit'};
eph.sys = sysv;
eph.sat = sat_id(sysv, prn);
eph.prn = prn;
eph.toc_week = tw;
eph.toc_tow = tt;
for k = 1:numel(names)
    eph.(names{k}) = V(:, k);
end

% Galileo: 같은 칸의 다른 뜻을 이름 있는 열로 옮긴다 (머리말 표 참고)
eph.src  = zeros(nrec, 1);           % 데이터 출처 비트 (GPS·QZSS 는 0)
eph.tgd2 = nan(nrec, 1);             % 두 번째 군지연 (Galileo BGD E5b/E1)
isE = sysv == 'E';
eph.src(isE)     = eph.code_l2(isE);
eph.tgd2(isE)    = eph.iodc(isE);    % 6번 줄 4번째 = BGD E5b/E1
eph.code_l2(isE) = NaN;
eph.iodc(isE)    = NaN;
eph.l2p(isE)     = NaN;              % 5번 줄 4번째는 예비(spare)
eph.fit(isE)     = NaN;              % 7번 줄 2번째는 예비 (Galileo 는 적합구간 필드 없음)
% QZSS 적합구간 플래그: 0 → 2 h, 1 → 2 h 초과 (IS-QZSS). 시간 [h] 으로 바꿔 둔다 (진단용)
isJ = sysv == 'J';
eph.fit(isJ) = 2 + 2 * (eph.fit(isJ) == 1);

% BeiDou: 칸 뜻 (머리말 표) 과 BDT → GPST 시각 변환
%   toes : 궤도력에 적힌 toe 그대로 (BDT 주중 초). GEO 위성 좌표 회전식의 ωe·toes 항에 쓴다
%          (eph2posclk). 다른 시스템은 toes = toe.
eph.toes = eph.toe;
isC = sysv == 'C';
if any(isC)
    C = gnss_const();
    eph.tgd2(isC) = eph.iodc(isC);       % 6번 줄 4번째 = TGD2 (B2I/B3I)
    eph.iodc(isC) = eph.fit(isC);        % 7번 줄 2번째 = AODC (시계 데이터 나이)
    eph.fit(isC)  = NaN;
    eph.code_l2(isC) = NaN; eph.l2p(isC) = NaN;   % 5번 줄 2·4번째는 예비
    % BDT → GPST:  t_GPST = t_BDT + 14 s,  GPS 주 = BDT 주 + 1356  (RTKLIB bdt2gpst 와 같음)
    [w, t] = norm_wt(eph.week(isC) + C.bdt_week_ofs, eph.toe(isC) + C.bdt_gpst_s);
    eph.week(isC) = w; eph.toe(isC) = t;
    [~, t] = norm_wt(eph.week(isC), eph.ttr(isC) + C.bdt_gpst_s);   % ttr 도 BDT 주중 초 (주 경계는 정렬용이라 무시)
    eph.ttr(isC) = t;
    [w, t] = norm_wt(eph.toc_week(isC), eph.toc_tow(isC) + C.bdt_gpst_s);   % 첫 줄 toc 는 BDT 달력
    eph.toc_week(isC) = w; eph.toc_tow(isC) = t;
end

% toe 주 정렬: 궤도력의 주 번호 필드가 toe 와 다른 주를 가리키는 경우(주 경계 근처) 보정
dt = time_diff(eph.week, eph.toe, eph.toc_week, eph.toc_tow);
eph.week = eph.week - (dt > 302400) + (dt < -302400);
isG = sysv == 'G';
eph.fit(isG & (isnan(eph.fit) | eph.fit == 0)) = 4;   % GPS 적합구간 미기재 = 4시간 (IS-GPS-200)

% 중복 제거 (위성, 주, toe, IODE, 출처, toc) 후 위성·toc 순 정렬
key = [eph.sat, eph.week, eph.toe, eph.iode, eph.src, eph.toc_week, eph.toc_tow];
[~, ia] = unique(key, 'rows', 'stable');
t_abs = eph.toc_week(ia) * 604800 + eph.toc_tow(ia);   % 정렬용 (정밀도 무관)
[~, ord] = sortrows([eph.sat(ia), t_abs]);
idx = ia(ord);
fn = fieldnames(eph);
for k = 1:numel(fn)
    eph.(fn{k}) = eph.(fn{k})(idx);
end
nav.eph = eph;
nav.n_raw = nrec;              % 중복 제거 전 레코드 수 (진단용)

% ---------------- GLONASS 상태벡터 궤도력
if any(sys_sel == 'R')
    leap = nav.leap_sec;
    if isfield(opts, 'leap_sec') && ~isempty(opts.leap_sec), leap = opts.leap_sec; end
    if ~isfinite(leap)
        error('read_rinex_nav:leap', ['GLONASS 궤도력 시각(UTC)을 GPST 로 바꾸려면 윤초가 필요합니다. ' ...
            '항법 파일 머리말에 LEAP SECONDS 가 없으니 opts.leap_sec 로 주세요 (2017-01-01 이후 18 s).']);
    end
    nav.geph = read_geph(L(i_body:end), ver, leap);
    % 위성(슬롯)별 주파수 채널 k: 가장 최근 레코드 값 (FDMA 주파수 f = f0 + k·Δf 계산용)
    nav.glo_frq = nan(27, 1);
    g = nav.geph;
    for q = 1:numel(g.sat)
        nav.glo_frq(g.prn(q)) = g.frq(q);   % 시각순 정렬이라 마지막 값이 남는다
    end
else
    nav.geph = empty_geph();
    nav.glo_frq = nan(27, 1);
end
end

% ========================================================================
function nav = nav_concat(P)
% 여러 파일의 궤도력을 합친다. 이웃한 날의 파일에는 자정 근처의 같은 레코드가 함께 있어 한 번 더 중복을 없앤다 (키와 정렬은 본문과 같음).
% Klobuchar 계수는 날마다 다르므로 파일마다 남긴다: nav.ion_day (F×2: 그날 0 시의 week, tow), ion_tab (F×8: α, β). 고르는 것은 iono_coef
nav = P{1}; if isscalar(P), return; end
nav.file = cellfun(@(q) q.file, P, 'UniformOutput', false);
nav.version = max(cellfun(@(q) q.version, P)); nav.n_raw = sum(cellfun(@(q) q.n_raw, P));
e = join_rows(cellfun(@(q) q.eph, P, 'UniformOutput', false));
key = [e.sat, e.week, e.toe, e.iode, e.src, e.toc_week, e.toc_tow];
[~, ia] = unique(key, 'rows', 'stable'); [~, o] = sortrows([e.sat(ia), e.toc_week(ia) * 604800 + e.toc_tow(ia)]);
nav.eph = pick_rows(e, ia(o));
g = join_rows(cellfun(@(q) rmfield(q.geph, 'n_raw'), P, 'UniformOutput', false));
key = [g.sat, g.week, g.toe, g.taun, g.gamn, g.pos, g.vel, g.svh];
[~, ia] = unique(key, 'rows', 'stable'); [~, o] = sortrows([g.sat(ia), g.week(ia) * 604800 + g.toe(ia), g.week(ia) * 604800 + g.tof(ia)]);
nav.geph = pick_rows(g, ia(o)); nav.geph.n_raw = sum(cellfun(@(q) q.geph.n_raw, P));
for q = 1:numel(nav.geph.sat), nav.glo_frq(nav.geph.prn(q)) = nav.geph.frq(q); end
nav.ion_day = zeros(0, 2); nav.ion_tab = zeros(0, 8);
for k = 1:numel(P)
    if any(isnan([P{k}.ion_alpha P{k}.ion_beta])) || isempty(P{k}.eph.sat) && isempty(P{k}.geph.sat), continue; end
    t = [P{k}.eph.toc_week * 604800 + P{k}.eph.toc_tow; P{k}.geph.week * 604800 + P{k}.geph.toe];
    d = floor(median(t) / 86400) * 86400;            % 파일의 날: 레코드 시각의 중앙값이 있는 날
    nav.ion_day(end + 1, :) = [floor(d / 604800), mod(d, 604800)]; nav.ion_tab(end + 1, :) = [P{k}.ion_alpha, P{k}.ion_beta];
end
if ~isempty(nav.ion_tab), nav.ion_alpha = nav.ion_tab(1, 1:4); nav.ion_beta = nav.ion_tab(1, 5:8); end
end

function s = join_rows(P)
fn = fieldnames(P{1}); s = struct();
for k = 1:numel(fn), c = cellfun(@(q) q.(fn{k}), P, 'UniformOutput', false); s.(fn{k}) = vertcat(c{:}); end
end

function s = pick_rows(s, i)
fn = fieldnames(s);
for k = 1:numel(fn), s.(fn{k}) = s.(fn{k})(i, :); end
end

% ========================================================================
function g = read_geph(L, ver, leap)
% GLONASS 레코드 (RINEX 3.04: 4줄, 3.05: 5줄 — 다섯째 줄 상태 플래그는 쓰지 않음)
%   0: toc (UTC 달력),  −τn [s],  +γn,  메시지 프레임 시각 tk (UTC 주중 초)
%   1: X [km], Ẋ [km/s], Ẍ [km/s²], 건강 (0 = 정상)
%   2: Y,      Ẏ,        Ÿ,         주파수 채널 k (−7 … +6)
%   3: Z,      Ż,        Z̈,         정보 나이 E [일]
% 시각: RINEX 는 GLONASS 시각을 UTC 로 적는다 (GLONASS 시각 = UTC(SU) + 3 h, 그 3 h 는 RINEX 에서 이미 뺐음).
%   t_GPST = t_UTC + 윤초 (RTKLIB utc2gpst 와 같음).
nl = 4 + (ver >= 3.05);
st = find(cellfun(@(s) numel(s) >= 23 && s(1) == 'R', L));
K = numel(st);
V = nan(K, 15); prn = zeros(K, 1); tc = zeros(K, 6);
n = 0;
for k = 1:K
    s = st(k);
    if s + nl - 1 > numel(L), break; end
    ln = L{s};
    n = n + 1;
    prn(n) = str2double(ln(2:3));
    tc(n, :) = [str2double(ln(5:8)), str2double(ln(10:11)), str2double(ln(13:14)), ...
                str2double(ln(16:17)), str2double(ln(19:20)), str2double(ln(22:23))];
    V(n, 1:3) = parse_d(ln, [24 43 62], 19);
    for j = 1:3
        V(n, 3 * j + 1 : 3 * j + 3) = parse_d(L{s + j}, [5 24 43], 19);
        V(n, 12 + j) = parse_d(L{s + j}, 62, 19);
    end
end
V = V(1:n, :); prn = prn(1:n); tc = tc(1:n, :);
[w, t] = cal2gpst(tc(:,1), tc(:,2), tc(:,3), tc(:,4), tc(:,5), tc(:,6));
[w, t] = norm_wt(w, t + leap);
g.sat = sat_id(repmat('R', n, 1), prn);
g.prn = prn;
g.week = w;
g.toe = t;                                 % 기준 시각 tb [GPST 주중 초]
tf = V(:, 3) + leap;                       % 프레임 시각 (UTC 주중 초 → GPST)
tf = tf + 604800 * round((t - tf) / 604800);   % toe 와 같은 주로 맞춤 (주 경계)
g.tof = tf;
g.taun = -V(:, 1);                         % RINEX 는 −τn 을 적는다 → τn
g.gamn = V(:, 2);
g.pos = V(:, [4 7 10]) * 1e3;              % [m] (PZ-90.11)
g.vel = V(:, [5 8 11]) * 1e3;              % [m/s]
g.acc = V(:, [6 9 12]) * 1e3;              % [m/s²] 달·해 섭동 가속도
g.svh = V(:, 13);
g.frq = V(:, 14);
g.age = V(:, 15);
% 중복 제거: 병합 BRDC 에는 같은 레코드가 여러 수신국 사본으로 들어 있다. 내용까지 같은 것만 지운다.
key = [g.sat, g.week, g.toe, g.taun, g.gamn, g.pos, g.vel, g.svh];
[~, ia] = unique(key, 'rows', 'stable');
[~, o] = sortrows([g.sat(ia), g.week(ia) * 604800 + g.toe(ia), g.week(ia) * 604800 + g.tof(ia)]);
ia = ia(o);
fn = fieldnames(g);
for k = 1:numel(fn), g.(fn{k}) = g.(fn{k})(ia, :); end
g.n_raw = n;
end

function g = empty_geph()
z = zeros(0, 1);
g = struct('sat', z, 'prn', z, 'week', z, 'toe', z, 'tof', z, 'taun', z, 'gamn', z, ...
    'pos', zeros(0, 3), 'vel', zeros(0, 3), 'acc', zeros(0, 3), 'svh', z, 'frq', z, 'age', z, 'n_raw', 0);
end

% ========================================================================
function [v, prn, tc] = parse_record(R, off)
% R: 8줄 cell, off: 0 (v2) 또는 1 (v3)
ln = R{1};
if off == 0
    prn = str2double(ln(1:2));
    yy = str2double(ln(4:5));
    y = yy + 2000 * (yy < 80) + 1900 * (yy >= 80);
    tc = [y, str2double(ln(7:8)), str2double(ln(10:11)), ...
          str2double(ln(13:14)), str2double(ln(16:17)), str2double(ln(18:22))];
else
    prn = str2double(ln(2:3));
    tc = [str2double(ln(5:8)), str2double(ln(10:11)), str2double(ln(13:14)), ...
          str2double(ln(16:17)), str2double(ln(19:20)), str2double(ln(22:23))];
end
v = nan(1, 31);
v(1:3) = parse_d(ln, [23 42 61] + off, 19);
for j = 1:7
    v(4 * j : 4 * j + 3) = parse_d(R{j + 1}, [4 23 42 61] + off, 19);
end
end

function [w, t] = norm_wt(w, t)
% 주중 초를 [0, 604800) 로 맞춘다
k = floor(t / 604800);
w = w + k;
t = t - k * 604800;
end

function x = parse_d(ln, starts, w)
% 고정폭 w 의 Fortran 실수 필드들을 읽는다. 'D' 지수는 'E' 로, 빈 필드는 NaN.
x = nan(1, numel(starts));
for k = 1:numel(starts)
    a = starts(k);
    if a > numel(ln), continue; end
    seg = ln(a:min(a + w - 1, numel(ln)));
    seg(seg == 'D' | seg == 'd') = 'E';
    x(k) = str2double(seg);
end
end
