function ps = read_sp3(files)
% READ_SP3  SP3-c/d 정밀궤도 파일(여러 날 이어 붙이기 가능)에서 위성 위치·시계를 읽는다 (모든 시스템).
%
%   ps = read_sp3(files)
%   입력: files - 파일 경로 (문자열 하나 또는 셀 배열; 날짜 순서 무관)
%   출력: ps.week, ps.tow (ne×1) - epoch 시각 (GPST)
%         ps.ts  (ne×1) - 첫 epoch 기준 경과 시간 [s] (보간용, time_diff 로 계산해 주 경계 안전)
%         ps.pos (ne×MAXSAT×3) - 위성 질량중심(CoM) ECEF 위치 [m], 없으면 NaN. 둘째 차원 = 내부 위성번호(sat_id)
%         ps.clk (ne×MAXSAT)   - 위성 시계 [s], 없으면 NaN
%         (GPS 는 sat = PRN 이라 예전처럼 ps.pos(:, prn, :) 로 쓸 수 있다. Galileo E01 은 sat 60)
%         ps.dt  - 간격 [s],  ps.agency, ps.frame (헤더의 기관·좌표계 문자열), ps.files
%
% SP3 형식 (IGS SP3-d):
%   1행 '#dP2026 12  1 ...  289 d+D   IGc20 FIT AIUB'  : 위치만(P)/속도 포함(V), epoch 수, 좌표계(IGc20), 기관
%   '%c G  cc GPS ...' : 시간계 (GPS 인지 확인)
%   '*  2026 12  1  0  0  0.00000000' : epoch
%   'PG01  15579.031138  69.404260  21510.171713  116.284009' : X Y Z [km], 시계 [μs]
%     결측: 위치 0.000000, 시계 999999.999999
% 위치는 위성 질량중심(CoM)이다 (방송궤도는 위성 안테나 위상중심 APC 기준) → 위성 PCO 를 따로 더해야 한다.
% 여러 파일의 같은 시각(앞 파일 24:00 = 다음 파일 00:00)은 뒤 파일 값을 쓴다
%   (각 날짜 파일이 자기 날짜 시작 부분에서 더 중심에 가까운 장호(arc) 해이기 때문, CODE 3일 장호의 가운데 날).
% 설계 이유: 날짜 경계 부근 보간(차수 10, 앞뒤 5 epoch 필요)을 위해 앞뒤 날 파일을 함께 읽는다.

if ischar(files) || isstring(files), files = cellstr(files); end
W = []; T = []; Pos = []; Clk = []; src = [];
ps.agency = ''; ps.frame = '';
for k = 1:numel(files)
    txt = fileread(files{k});
    L = regexp(txt, '\r?\n', 'split');
    h1 = L{1};
    if numel(h1) < 60 || h1(1) ~= '#'
        error('read_sp3:format', 'SP3 파일이 아닙니다: %s', files{k});
    end
    ps.frame = strtrim(h1(47:51)); ps.agency = strtrim(h1(57:min(60, end)));
    tl = L(startsWith(L, '%c'));
    if ~isempty(tl) && numel(tl{1}) >= 13 && ~strcmp(strtrim(tl{1}(10:12)), 'GPS')
        error('read_sp3:time', 'SP3 시간계가 GPS 가 아닙니다 (%s): %s', strtrim(tl{1}(10:12)), files{k});
    end
    ie = find(startsWith(L, '*  '));
    ne = numel(ie);
    ep = zeros(ne, 6);
    for j = 1:ne, ep(j, :) = sscanf(L{ie(j)}(3:end), '%f', 6)'; end
    [w, t] = cal2gpst(ep(:, 1), ep(:, 2), ep(:, 3), ep(:, 4), ep(:, 5), ep(:, 6));
    MS = gnss_const().max_sat;
    pos = nan(ne, MS, 3); clk = nan(ne, MS);
    ip = find(startsWith(L, 'P') & cellfun(@numel, L) >= 46);
    ei = discretize(ip, [ie, numel(L) + 1]);           % 각 P 행이 속한 epoch
    for j = 1:numel(ip)
        ln = L{ip(j)};
        s = sat_id(ln(2), str2double(ln(3:4)));          % 'PG01' → 1, 'PE01' → 60, 지원 밖이면 0
        if s < 1 || isnan(ei(j)), continue; end
        v = sscanf(ln(5:min(60, end)), '%f', 4);
        if numel(v) >= 3 && any(v(1:3) ~= 0), pos(ei(j), s, :) = v(1:3) * 1e3; end
        if numel(v) >= 4 && abs(v(4)) < 999999, clk(ei(j), s) = v(4) * 1e-6; end
    end
    W = [W; w]; T = [T; t]; Pos = cat(1, Pos, pos); Clk = [Clk; clk]; src = [src; k * ones(ne, 1)]; %#ok<AGROW>
end
% 시각 정렬, 중복은 뒤(나중 파일) 값
tt = (W - W(1)) * 604800 + T;
[tt, ia] = sort(tt + 1e-6 * src);                       % 같은 시각이면 파일 순서대로
tt = round(tt, 3);
keep = [tt(1:end - 1) ~= tt(2:end); true];             % 마지막(=뒤 파일) 것만 남김
ia = ia(keep);
ps.week = W(ia); ps.tow = T(ia);
ps.ts = time_diff(ps.week, ps.tow, ps.week(1), ps.tow(1));
ps.pos = Pos(ia, :, :); ps.clk = Clk(ia, :);
d = diff(ps.ts); ps.dt = median(d);
ps.files = files;
end
