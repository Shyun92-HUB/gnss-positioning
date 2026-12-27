function pc = read_rinex_clk(file)
% READ_RINEX_CLK  RINEX 시계 파일(2.x, 3.0x)에서 위성 시계(AS 레코드)를 읽는다 (G·R·E·C·J).
%
%   pc = read_rinex_clk(file)       % file: 경로 하나, 또는 여러 날이면 셀 배열 (순서 무관)
%   출력: pc.week, pc.tow (ne×1) - epoch 시각 (GPST),  pc.ts - 첫 epoch 기준 경과 시간 [s]
%         pc.clk (ne×MAXSAT) - 위성 시계 [s] (없으면 NaN). 둘째 차원 = 내부 위성번호 (sat_id; GPS 는 PRN 그대로)
%         pc.dt - 간격 [s],  pc.sys - 파일에 시계가 있는 시스템 문자열 (예 'GRE')
%         pc.ac (분석센터), pc.pcv (GPS 위성 안테나 모델, 'SYS / PCVS APPLIED'), pc.version
%
% 레코드 (RINEX CLK 3.04):  'AS G01       2026 12 01 00 00 00.000000  2    0.116284025406E-03  0.14E-11'
%   AS = 위성 시계, 위성 이름은 3.04 에서 9자리(4–12 열), 3.00 이하는 4자리(4–7 열) → 날짜 시작 열이 다르다.
%   값 개수 1~2: 시계 [s], (있으면) 시계 표준편차 [s].  AR(수신기 시계) 등 다른 레코드는 건너뛴다.
% 시계 기준: 위성 시계는 시스템마다 정해진 두 코드의 무전리층 조합 기준이다 (CODE OSB 헤더
%   SATELLITE_CLOCK_REFERENCE_OBSERVABLES: GPS C1W/C2W, Galileo C1C/C5Q, GLONASS C1P/C2P).
%   → 다른 코드를 쓰면 그 코드의 OSB 로 맞춘다 (방송 시계와 TGD 의 관계와 같은 문제).
% 여러 파일: 시각 순으로 잇고, 같은 시각은 뒤 날 파일의 값을 쓴다 (read_sp3 와 같음). 파일 사이가 비면 그 사이를 보간하지 않도록 NaN 행을 넣는다.
%   시계의 기준은 날마다 조금 달라 자정에 값이 튄다. 모든 위성에 공통인 부분은 수신기 시계가 흡수하고, 위성별 부분은 남는다.
% 설계 이유: 32 MB 파일이라 줄 단위 sscanf 대신 AS 줄만 골라 한 번에 textscan 으로 읽는다.

if iscell(file) || isstring(file)
    file = cellstr(file);
    if numel(file) > 1, pc = clk_concat(cellfun(@read_rinex_clk, file(:)', 'UniformOutput', false)); return; end
    file = file{1};
end
txt = fileread(file);
ih = strfind(txt, 'END OF HEADER');
if isempty(ih), error('read_rinex_clk:format', 'RINEX CLK 헤더 끝을 찾을 수 없습니다: %s', file); end
hdr = regexp(txt(1:ih), '\r?\n', 'split');
pc.version = sscanf(hdr{1}(1:9), '%f');
pc.ac = ''; pc.pcv = '';
for k = 1:numel(hdr)
    ln = hdr{k};
    if contains(ln, 'ANALYSIS CENTER'), pc.ac = strtrim(ln(1:3)); end
    if contains(ln, 'SYS / PCVS APPLIED') && ln(1) == 'G', pc.pcv = strtrim(ln(21:min(40, end))); end
    if contains(ln, 'TIME SYSTEM ID') && ~contains(ln, 'GPS')
        error('read_rinex_clk:time', 'CLK 시간계가 GPS 가 아닙니다: %s', strtrim(ln(1:60)));
    end
end
body = txt(ih:end);
L = regexp(body, '\r?\n', 'split');
L = L(startsWith(L, 'AS '));
if isempty(L), error('read_rinex_clk:empty', '위성 시계(AS) 레코드가 없습니다: %s', file); end
M = char(L);
prn = (M(:, 5) - '0') * 10 + (M(:, 6) - '0');
sat = sat_id(M(:, 4), prn);                  % 'G01' → 1, 'E01' → 60, 지원 밖 시스템은 0
keep = sat > 0;
M = M(keep, :); sat = sat(keep);
if isempty(sat), error('read_rinex_clk:empty', '지원하는 시스템의 위성 시계가 없습니다: %s', file); end
pc.sys = unique(M(:, 4))';
if pc.version >= 3.04, c0 = 14; else, c0 = 9; end
C = textscan(strjoin(cellstr(M(:, c0:end)), newline), '%f %f %f %f %f %f %f %f %*[^\n]');
[w, t] = cal2gpst(C{1}, C{2}, C{3}, C{4}, C{5}, C{6});
w0 = min(w); tt = (w - w0) * 604800 + t;
[ut, ~, ie] = unique(round(tt, 3));
pc.clk = nan(numel(ut), gnss_const().max_sat);
pc.clk(sub2ind(size(pc.clk), ie, sat(:))) = C{8};
t0 = ut(1);
pc.week = w0 + floor((ut) / 604800); pc.tow = ut - (pc.week - w0) * 604800;
pc.ts = ut - t0;
pc.dt = median(diff(pc.ts));
end

function pc = clk_concat(p)
t0 = cellfun(@(q) time_diff(q.week(1), q.tow(1), p{1}.week(1), p{1}.tow(1)), p);
[t0, i] = sort(t0); p = p(i); pc = p{1}; T = t0(1) + pc.ts; X = pc.clk;
for k = 2:numel(p)
    t = t0(k) + p{k}.ts; j = T < t(1) - 1e-3; T = T(j); X = X(j, :);
    if ~isempty(T) && t(1) - T(end) > 1.5 * max(pc.dt, p{k}.dt), T(end + 1) = T(end) + pc.dt; X(end + 1, :) = NaN; end %#ok<AGROW>
    T = [T; t]; X = [X; p{k}.clk]; %#ok<AGROW>
end
pc.clk = X; pc.ts = T - T(1);
a = pc.week(1) * 604800 + pc.tow(1) + pc.ts; pc.week = floor(a / 604800); pc.tow = a - pc.week * 604800;
pc.dt = median(diff(pc.ts));
pc.sys = unique(cell2mat(cellfun(@(q) q.sys, p, 'UniformOutput', false)));
pc.ac = strjoin(unique(cellfun(@(q) q.ac, p, 'UniformOutput', false), 'stable'), '+');
end
