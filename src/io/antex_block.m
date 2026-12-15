function a = antex_block(blk)
% ANTEX_BLOCK  ANTEX 1.4 안테나 항목 하나(START OF ANTENNA ~ END OF ANTENNA 사이 문자열)를 해석한다.
%
%   a = antex_block(blk)
%   출력: type (1–20 열, 공백 하나로 정리, 예 'TRM59800.00 SCIS' / 'BLOCK IIF'), serial (21–40 열, 위성은 'G01'),
%         svn (41–50 열, 위성 'G063'), method, date,
%         valid_from, valid_until (1×6 [y mo d h mi s], 없으면 []),
%         zen (1×nz deg: 수신기 = 천정각, 위성 = 천저각), code (1×m 셀 'G01' …),
%         pco (m×3 [m]: 수신기 = [N E U], 위성 = 위성 고정 좌표 [x y z]),  pcv (m×nz [m], NOAZI 행)
% 위성 항목은 'NORTH / EAST / UP' 라벨을 그대로 쓰지만 값은 위성 고정 좌표 x, y, z 이다 (ANTEX 1.4 규약).
% 방위각별 PCV 행은 읽지 않는다 (RTKLIB 2.4.3 readantex 도 NOAZI 만 사용).
% read_antex (수신기)와 read_antex_sat (위성)이 함께 쓴다.

L = regexp(blk, '\r?\n', 'split');
a = struct('type', '', 'serial', '', 'svn', '', 'method', '', 'date', '', 'valid_from', [], 'valid_until', [], ...
    'zen', [], 'code', {{}}, 'pco', zeros(0, 3), 'pcv', []);
cur = 0;
for i = 1:numel(L)
    ln = L{i};
    if numel(ln) < 61, lab = ''; else, lab = strtrim(ln(61:end)); end
    switch lab
        case 'TYPE / SERIAL NO'
            a.type = strjoin(strsplit(strtrim(ln(1:20))), ' ');
            a.serial = strtrim(ln(21:40)); a.svn = strtrim(ln(41:50));
        case 'METH / BY / # / DATE'
            a.method = strtrim(ln(1:20)); a.date = strtrim(ln(51:60));
        case 'ZEN1 / ZEN2 / DZEN'
            z = sscanf(ln(3:20), '%f');
            a.zen = z(1):z(3):z(2);
        case 'VALID FROM'
            a.valid_from = sscanf(ln(1:43), '%f')';
        case 'VALID UNTIL'
            a.valid_until = sscanf(ln(1:43), '%f')';
        case 'START OF FREQUENCY'
            cur = cur + 1;
            a.code{cur} = strtrim(ln(4:6));
            a.pcv(cur, :) = zeros(1, numel(a.zen));
        case 'NORTH / EAST / UP'
            a.pco(cur, :) = sscanf(ln(1:30), '%f')' / 1e3;
        otherwise
            if cur > 0 && numel(ln) > 8 && strcmp(strtrim(ln(1:8)), 'NOAZI')
                v = sscanf(ln(9:end), '%f')' / 1e3;
                a.pcv(cur, 1:numel(v)) = v;
            end
    end
end
end
