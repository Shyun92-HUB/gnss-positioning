function obs = read_rinex_obs(file, opts)
% READ_RINEX_OBS  RINEX 관측 파일을 읽어 "한 행 = 한 epoch·한 위성" 표(long format)로 만든다.
%
%   obs = read_rinex_obs(file)
%   obs = read_rinex_obs(file, opts)
%   opts.systems - 읽을 시스템 문자들 (기본 'G')
%   opts.codes   - 읽을 RINEX 3 관측 코드 (기본 {'C1C','L1C','D1C','S1C'})
%                  모든 시스템에 같은 목록을 쓰거나, 시스템별 struct (opts.codes.G = {...}, opts.codes.E = {...})
%                  로 줄 수 있다. struct 이면 목록 길이가 모두 같아야 하고, 열 k 는 "시스템마다 자기 코드의
%                  k 번째 관측" 이다 (예: 열 1 = GPS C1C, Galileo C1X). .codes 출력도 그 struct 다.
%   opts.progress - (선택) epoch 마다 progress(읽은 줄, 전체 줄) 을 부른다 (진행 표시. 이 함수가 오류를 내면 읽기를 그만둔다)
%   file 이 파일 이름의 셀 배열이면 각각 읽어 obs_concat 으로 시간 순으로 잇는다
%   (예: 시간별 1 s 파일 335a, 335b, 335c → 3시간 obs 하나). 이때 .file 은 셀 배열.
%
% 지원 버전: RINEX 2.11 (2.x), RINEX 3.0x. Hatanaka(.crx, CRINEX 3)는 자동으로 crx2rnx 로
%   풀어 같은 폴더의 <이름>.rnx 에 저장한 뒤 읽는다(이미 있으면 재사용).
%
% 출력: obs
%   .header : version, marker, approx_xyz(1×3), ant_delta_hen(1×3), interval, rec_type,
%             ant_type, time_first, obs_types.(sys) (RINEX 3 코드 목록), types_v2
%   .codes  : 1×K 요청 코드,  .systems
%   .ep_week, .ep_tow, .ep_flag : epoch 목록 (N×1)
%   .epoch_idx, .week, .tow, .sys(char), .prn, .sat : 행 정보 (M×1)
%   .val (M×K) 관측값 (없으면 NaN), .lli (M×K), .ssi (M×K) (없으면 NaN)
%
% RINEX 2 → 3 코드 대응 (2.11 은 신호 추적모드가 없으므로 관례적 대응):
%   GPS     : C1→C1C, P1→C1W, L1→L1C, D1→D1C, S1→S1C, C2→C2X, P2→C2W, L2→L2W, S2→S2W, C5/L5/S5→?5X
%   GLONASS : C1→C1C, P1→C1P, L1→L1C, S1→S1C, C2→C2C, P2→C2P, L2→L2P, S2→S2P
%   그 외   : 두 글자 + 'X'
%   (주의) 2.11 의 L1/L2 반송파는 어떤 코드로 추적했는지 모호하다. 1단계는 C1C 만 쓰므로 영향 없음.
%
% 설계 이유:
%   - long format 표는 위성 수가 epoch 마다 달라도 빈칸 없이 저장되고, 위성·시간별
%     필터링이 논리 인덱싱 한 번으로 끝난다 (Python 에서는 pandas DataFrame 과 같은 구조).
%   - 필요한 코드 열만 읽어 메모리와 시간을 줄인다.
%   - 이벤트 epoch(flag 2~5)와 사이클 슬립 레코드(flag 6)는 건너뛴다(flag 1 = 전원장애는 정상 데이터로 읽음).

if nargin < 2 || isempty(opts), opts = struct(); end
if ~isfield(opts, 'systems'), opts.systems = 'G'; end
if ~isfield(opts, 'codes'),   opts.codes = {'C1C', 'L1C', 'D1C', 'S1C'}; end
if ~isfield(opts, 'progress'), opts.progress = @(varargin) []; end
sys_sel = char(opts.systems);
if isstruct(opts.codes)
    codes = opts.codes;                       % 시스템별 코드 목록
    K = [];
    for s = sys_sel
        if ~isfield(codes, s)
            error('read_rinex_obs:codes', 'opts.codes 에 시스템 %s 의 코드 목록이 없습니다.', s);
        end
        cs = cellstr(codes.(s)); codes.(s) = cs(:)';
        if isempty(K), K = numel(codes.(s)); end
        if numel(codes.(s)) ~= K
            error('read_rinex_obs:codes', 'opts.codes 의 시스템별 목록 길이가 같아야 합니다.');
        end
    end
    codes_of = @(s) codes.(s);
else
    codes = cellstr(opts.codes);
    codes = codes(:)';
    K = numel(codes);
    codes_of = @(s) codes;
end

% ---- 파일 여러 개: 하나씩 읽어 잇는다
if iscell(file) || (isstring(file) && numel(file) > 1)
    file = cellstr(file);
    parts = cellfun(@(f) read_rinex_obs(f, opts), file(:)', 'UniformOutput', false);
    obs = obs_concat(parts);
    return;
end
file = char(file);

% ---- Hatanaka 압축이면 먼저 푼다
fid = fopen(file, 'r');
if fid < 0, error('read_rinex_obs:open', '파일을 열 수 없습니다: %s', file); end
first = fgetl(fid);
fclose(fid);
if contains(first, 'COMPACT RINEX FORMAT')
    [p, n] = fileparts(file);
    rnx = fullfile(p, [n '.rnx']);
    need = ~isfile(rnx);
    if ~need
        d_rnx = dir(rnx); d_crx = dir(file);
        need = d_rnx.datenum < d_crx.datenum;
    end
    if need
        fprintf('  Hatanaka 압축 해제: %s\n', rnx);
        crx2rnx(file, rnx);
    end
    obs = read_rinex_obs(rnx, opts);
    return;
end

txt = fileread(file);
L = regexp(txt, '\r?\n', 'split');
[hdr, i] = parse_header(L);
if hdr.type ~= 'O'
    error('read_rinex_obs:type', '관측 파일이 아닙니다(type=%c): %s', hdr.type, file);
end

% 시스템별: 요청 코드가 파일의 몇 번째 관측인지 (없으면 0)
colmap = struct();
for s = sys_sel
    if isfield(hdr.obs_types, s)
        [~, loc] = ismember(codes_of(s), hdr.obs_types.(s));
    else
        loc = zeros(1, K);
    end
    colmap.(s) = loc;
end

if hdr.version < 3
    B = body_v2(L, i, hdr, sys_sel, colmap, K, opts.progress);
else
    B = body_v3(L, i, sys_sel, colmap, K, opts.progress);
end

obs.file = file;
obs.header = hdr;
obs.codes = codes;
obs.systems = sys_sel;
obs.ep_week = B.ew(1:B.ne);
obs.ep_tow  = B.et(1:B.ne);
obs.ep_flag = B.ef(1:B.ne);
r = B.r;
obs.epoch_idx = B.ep(1:r);
obs.week = obs.ep_week(obs.epoch_idx);
obs.tow  = obs.ep_tow(obs.epoch_idx);
obs.sys  = B.sys(1:r);
obs.prn  = B.prn(1:r);
obs.sat  = sat_id(obs.sys, obs.prn);
obs.val  = B.val(1:r, :);
obs.lli  = B.lli(1:r, :);
obs.ssi  = B.ssi(1:r, :);
end

% ========================================================================
function [hdr, i] = parse_header(L)
ln = L{1};
hdr.version = str2double(ln(1:9));
hdr.type = ln(21);
hdr.sys = 'G';
if numel(ln) >= 41 && ln(41) ~= ' ', hdr.sys = ln(41); end
hdr.marker = '';
hdr.approx_xyz = nan(1, 3);
hdr.ant_delta_hen = zeros(1, 3);
hdr.interval = NaN;
hdr.rec_type = '';
hdr.ant_type = '';
hdr.time_first = [];
hdr.obs_types = struct();
hdr.types_v2 = {};
n_v2 = 0;
cur = '';
i = 2;
while i <= numel(L)
    ln = L{i};
    i = i + 1;
    if numel(ln) <= 60, continue; end
    lab = strtrim(ln(61:end));
    switch lab
        case 'MARKER NAME'
            hdr.marker = strtrim(ln(1:60));
        case 'APPROX POSITION XYZ'
            hdr.approx_xyz = sscanf(ln(1:42), '%f')';
        case 'ANTENNA: DELTA H/E/N'
            hdr.ant_delta_hen = sscanf(ln(1:42), '%f')';
        case 'INTERVAL'
            hdr.interval = sscanf(ln(1:10), '%f');
        case 'REC # / TYPE / VERS'
            hdr.rec_type = strtrim(ln(21:40));
        case 'ANT # / TYPE'
            hdr.ant_type = strtrim(ln(21:40));
        case 'TIME OF FIRST OBS'
            hdr.time_first = sscanf(ln(1:43), '%f')';
        case '# / TYPES OF OBSERV'                 % v2: I6, 9(4X,A2)
            if ~isempty(strtrim(ln(1:6))), n_v2 = str2double(ln(1:6)); end
            for k = 1:9
                a = 11 + 6 * (k - 1);
                if numel(hdr.types_v2) < n_v2 && a + 1 <= numel(ln)
                    tok = strtrim(ln(a:a + 1));
                    if ~isempty(tok), hdr.types_v2{end + 1} = tok; end
                end
            end
        case 'SYS / # / OBS TYPES'                 % v3: A1,2X,I3, 13(1X,A3)
            if ln(1) ~= ' '
                cur = ln(1);
                hdr.obs_types.(cur) = {};
            end
            for k = 1:13
                a = 8 + 4 * (k - 1);
                if a + 2 <= numel(ln)
                    tok = strtrim(ln(a:a + 2));
                    if ~isempty(tok), hdr.obs_types.(cur){end + 1} = tok; end
                end
            end
        case 'END OF HEADER'
            break;
    end
end
if hdr.version < 3
    for s = 'GRESJC'
        hdr.obs_types.(s) = cellfun(@(c) map_v2(c, s), hdr.types_v2, 'UniformOutput', false);
    end
end
end

function c3 = map_v2(c, sys)
switch sys
    case 'G'
        tbl = {'C1','C1C'; 'P1','C1W'; 'L1','L1C'; 'D1','D1C'; 'S1','S1C';
               'C2','C2X'; 'P2','C2W'; 'L2','L2W'; 'D2','D2W'; 'S2','S2W';
               'C5','C5X'; 'L5','L5X'; 'D5','D5X'; 'S5','S5X'};
    case 'R'
        tbl = {'C1','C1C'; 'P1','C1P'; 'L1','L1C'; 'D1','D1C'; 'S1','S1C';
               'C2','C2C'; 'P2','C2P'; 'L2','L2P'; 'D2','D2P'; 'S2','S2P'};
    otherwise
        tbl = cell(0, 2);
end
k = find(strcmp(tbl(:, 1), c), 1);
if isempty(k)
    c3 = [c 'X'];
else
    c3 = tbl{k, 2};
end
end

% ---------------- 행 저장소 (용량이 차면 두 배로 늘림)
function B = alloc_rows(K)
cap = 100000; ecap = 4096;
B.r = 0; B.cap = cap;
B.ep = zeros(cap, 1); B.sys = repmat(' ', cap, 1); B.prn = zeros(cap, 1);
B.val = nan(cap, K); B.lli = nan(cap, K); B.ssi = nan(cap, K);
B.ne = 0; B.ecap = ecap;
B.ew = zeros(ecap, 1); B.et = zeros(ecap, 1); B.ef = zeros(ecap, 1);
end

function B = add_row(B, ep, sys, prn)
if B.r == B.cap
    K = size(B.val, 2); c = B.cap;
    B.ep = [B.ep; zeros(c, 1)]; B.sys = [B.sys; repmat(' ', c, 1)]; B.prn = [B.prn; zeros(c, 1)];
    B.val = [B.val; nan(c, K)]; B.lli = [B.lli; nan(c, K)]; B.ssi = [B.ssi; nan(c, K)];
    B.cap = 2 * c;
end
B.r = B.r + 1;
B.ep(B.r) = ep; B.sys(B.r) = sys; B.prn(B.r) = prn;
end

function B = add_epoch(B, w, t, f)
if B.ne == B.ecap
    c = B.ecap;
    B.ew = [B.ew; zeros(c, 1)]; B.et = [B.et; zeros(c, 1)]; B.ef = [B.ef; zeros(c, 1)];
    B.ecap = 2 * c;
end
B.ne = B.ne + 1;
B.ew(B.ne) = w; B.et(B.ne) = t; B.ef(B.ne) = f;
end

function B = fill_fields(B, rec, loc, first_col)
% rec: 관측 문자열, 관측 c 는 first_col + 16(c-1) 부터 F14.3 + LLI(1) + SSI(1)
nd = numel(rec);
for q = 1:numel(loc)
    c = loc(q);
    if c == 0, continue; end
    a = first_col + 16 * (c - 1);
    if a > nd, continue; end
    B.val(B.r, q) = str2double(rec(a:min(a + 13, nd)));
    if a + 14 <= nd && rec(a + 14) ~= ' ', B.lli(B.r, q) = rec(a + 14) - '0'; end
    if a + 15 <= nd && rec(a + 15) ~= ' ', B.ssi(B.r, q) = rec(a + 15) - '0'; end
end
end

% ---------------- RINEX 3 본문
function B = body_v3(L, i, sys_sel, colmap, K, progress)
B = alloc_rows(K);
nL = numel(L);
while i <= nL
    ln = L{i};
    i = i + 1;
    if numel(ln) < 35 || ln(1) ~= '>', continue; end
    flag = str2double(ln(32));
    ns = str2double(ln(33:35));
    if flag >= 2                         % 2~5 이벤트, 6 사이클 슬립 레코드: ns 줄 건너뜀
        i = i + ns;
        continue;
    end
    [w, t] = cal2gpst(str2double(ln(3:6)), str2double(ln(8:9)), str2double(ln(11:12)), ...
                      str2double(ln(14:15)), str2double(ln(17:18)), str2double(ln(19:29)));
    B = add_epoch(B, w, t, flag);
    progress(i, nL);
    for k = 1:ns
        dl = L{i};
        i = i + 1;
        sys = dl(1);
        if ~any(sys == sys_sel), continue; end
        B = add_row(B, B.ne, sys, str2double(dl(2:3)));
        B = fill_fields(B, dl, colmap.(sys), 4);
    end
end
end

% ---------------- RINEX 2 본문
function B = body_v2(L, i, hdr, sys_sel, colmap, K, progress)
B = alloc_rows(K);
nL = numel(L);
nt = numel(hdr.types_v2);
nlps = ceil(nt / 5);                 % 위성당 관측 줄 수 (한 줄에 최대 5개)
def_sys = hdr.sys;
if ~any(def_sys == 'GRESJC'), def_sys = 'G'; end   % 'M'(혼합)에서 빈칸 = GPS
while i <= nL
    ln = L{i};
    i = i + 1;
    if numel(ln) < 32 || all(ln(1:32) == ' '), continue; end
    flag = str2double(ln(29));
    ns = str2double(ln(30:32));
    if isnan(flag) || isnan(ns), continue; end
    if flag >= 2 && flag <= 5
        i = i + ns;
        continue;
    end
    % 위성 목록: 33~68열에 12개씩, 넘치면 연속 줄(32칸 공백 + 위성)
    satstr = col_range(ln, 33, 68);
    for k = 2:ceil(ns / 12)
        satstr = [satstr col_range(L{i}, 33, 68)]; %#ok<AGROW>
        i = i + 1;
    end
    if flag == 6
        i = i + ns * nlps;
        continue;
    end
    yy = str2double(ln(2:3));
    y = yy + 2000 * (yy < 80) + 1900 * (yy >= 80);
    [w, t] = cal2gpst(y, str2double(ln(5:6)), str2double(ln(8:9)), ...
                      str2double(ln(11:12)), str2double(ln(14:15)), str2double(ln(16:26)));
    B = add_epoch(B, w, t, flag);
    progress(i, nL);
    for k = 1:ns
        id = satstr(3 * k - 2 : 3 * k);
        sys = id(1);
        if sys == ' ', sys = def_sys; end
        rec = '';
        for m = 1:nlps
            rec = [rec col_range(L{i}, 1, 80)]; %#ok<AGROW>
            i = i + 1;
        end
        if ~any(sys == sys_sel), continue; end
        B = add_row(B, B.ne, sys, str2double(id(2:3)));
        B = fill_fields(B, rec, colmap.(sys), 1);
    end
end
end

function s = col_range(ln, a, b)
% ln(a:b), 짧으면 공백으로 채움
ln = [ln blanks(max(0, b - numel(ln)))];
s = ln(a:b);
end
