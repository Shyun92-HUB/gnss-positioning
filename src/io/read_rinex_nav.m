function nav = read_rinex_nav(file, opts)
% READ_RINEX_NAV  RINEX 항법(방송궤도력) 파일에서 GPS 궤도력과 Klobuchar 계수를 읽는다.
%
%   nav = read_rinex_nav(file)
%   nav = read_rinex_nav(file, opts)    % opts.systems = 'G' (현재 GPS 만)
%
% 지원 버전: RINEX 2.x GPS 항법('N'), RINEX 3.0x 항법(GPS 전용 또는 혼합 'M').
%
% 출력: nav
%   .version, .file
%   .ion_alpha (1×4), .ion_beta (1×4)  Klobuchar 계수 (v2: ION ALPHA/BETA, v3: IONOSPHERIC CORR GPSA/GPSB)
%   .leap_sec
%   .eph : 궤도력 표 (struct of arrays, K×1 열 벡터들 — Python 에서는 dict of numpy arrays)
%       sat, prn, toc_week, toc_tow, af0, af1, af2, iode, crs, deln, M0, cuc, e, cus, sqrtA,
%       toe, cic, Omega0, cis, i0, crc, omega, OmegaDot, idot, code_l2, week, l2p,
%       sva, health, tgd, iodc, ttr, fit
%       (week = toe 의 GPS 주, toc 와 같은 주가 되도록 정렬됨)
%
% 레코드 형식 (IS-GPS-200 의 방송궤도력 매개변수, 8줄 × 최대 4개, D19.12):
%   0: PRN, toc(연월일시분초), af0, af1, af2
%   1: IODE, Crs, Δn, M0          2: Cuc, e, Cus, √A
%   3: toe, Cic, Ω0, Cis          4: i0, Crc, ω, Ω̇
%   5: IDOT, L2코드, GPS주, L2P    6: SV정확도(URA, m), 건강상태, TGD, IODC
%   7: 전송시각(ttr), 적합구간(fit)
%   v2 와 v3 는 열 위치만 1칸 다르다 (v3 는 'G01' 처럼 시스템 문자가 붙고 연도가 4자리).
%
% 설계 이유:
%   - 두 버전의 차이를 "열 오프셋(off)" 하나로 흡수해 레코드 해석 코드를 공유한다.
%   - 병합 BRDC 파일에는 같은 궤도력이 여러 번(다른 수신국에서 받은 사본) 들어 있으므로
%     (위성, 주, toe, IODE) 기준으로 중복을 제거한다.
%   - Fortran 'D' 지수 표기(0.1D-07)는 'E' 로 바꿔 읽는다.

if nargin < 2 || isempty(opts), opts = struct(); end
if ~isfield(opts, 'systems'), opts.systems = 'G'; end
if any(opts.systems ~= 'G')
    error('read_rinex_nav:sys', '현재는 GPS(G) 궤도력만 지원합니다.');
end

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

nav.version = ver;
nav.file = file;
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

% ---------------- 본문: GPS 레코드 시작 줄 찾기
if ver < 3
    off = 0;
    % v2: 첫 줄은 I2 PRN (2열이 숫자), 연속 줄은 3칸 공백으로 시작
    is_start = cellfun(@(s) numel(s) >= 22 && s(2) ~= ' ', L(i:end));
else
    off = 1;
    % v3: 레코드 첫 줄만 시스템 문자로 시작, 연속 줄은 공백으로 시작
    is_start = cellfun(@(s) numel(s) >= 23 && s(1) == 'G', L(i:end));
end
starts = find(is_start) + i - 1;

K = numel(starts);
V = nan(K, 31);
prn = zeros(K, 1);
toc_cal = zeros(K, 6);
nrec = 0;
for k = 1:K
    s = starts(k);
    if s + 7 > numel(L), break; end
    [v, p, tc] = parse_record(L(s:s + 7), off);
    nrec = nrec + 1;
    V(nrec, :) = v;
    prn(nrec) = p;
    toc_cal(nrec, :) = tc;
end
V = V(1:nrec, :); prn = prn(1:nrec); toc_cal = toc_cal(1:nrec, :);

% ---------------- 표 구성
[tw, tt] = cal2gpst(toc_cal(:,1), toc_cal(:,2), toc_cal(:,3), toc_cal(:,4), toc_cal(:,5), toc_cal(:,6));
names = {'af0','af1','af2','iode','crs','deln','M0','cuc','e','cus','sqrtA', ...
         'toe','cic','Omega0','cis','i0','crc','omega','OmegaDot','idot','code_l2', ...
         'week','l2p','sva','health','tgd','iodc','ttr','fit'};
eph.sat = sat_id('G', prn);
eph.prn = prn;
eph.toc_week = tw;
eph.toc_tow = tt;
for k = 1:numel(names)
    eph.(names{k}) = V(:, k);
end

% toe 주 정렬: 궤도력의 주 번호 필드가 toe 와 다른 주를 가리키는 경우(주 경계 근처) 보정
dt = time_diff(eph.week, eph.toe, eph.toc_week, eph.toc_tow);
eph.week = eph.week - (dt > 302400) + (dt < -302400);
eph.fit(isnan(eph.fit) | eph.fit == 0) = 4;   % 적합구간 미기재 = 4시간 (IS-GPS-200)

% 중복 제거 (위성, 주, toe, IODE) 후 위성·toc 순 정렬
key = [eph.sat, eph.week, eph.toe, eph.iode];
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
