function ant = read_antex(file, types)
% READ_ANTEX  ANTEX 1.4 파일에서 지정한 수신기 안테나의 위상중심 모델(PCO, 천정각별 PCV)을 읽는다.
%
%   ant = read_antex(file, types)
%   입력: file  - ANTEX 파일 경로 (예: data/antex/igs20.atx)
%         types - 셀 배열, 안테나 종류 (RINEX 'ANT # / TYPE' 21–40 열, 예: 'TRM59800.00     SCIS')
%   출력: ant(k) (types 순서) — type (정규화 'NAME RADOME'), found (논리),
%         code (1×m 셀, 'G01' 'G02' 'G05' …), pco (m×3 [N E U] m), zen (1×nz 천정각 deg), pcv (m×nz m),
%         method, date (보정 방법·날짜 문자열)
%
% ANTEX 구조 (수신기 안테나 한 항목):
%   START OF ANTENNA / TYPE / SERIAL NO (1–20 열 = 안테나 16 + 레이돔 4) / METH / DAZI / ZEN1 / ZEN2 / DZEN
%   주파수마다: START OF FREQUENCY (4–6 열 'G01') / NORTH / EAST / UP [mm] / NOAZI 행 [mm] / (방위각별 행) /
%               END OF FREQUENCY  …  END OF ANTENNA
% 읽는 것: PCO 와 NOAZI(방위각 평균) PCV. 방위각별 PCV 는 읽지 않는다 — RTKLIB 2.4.3 readantex 도
%   NOAZI 만 쓰므로 같은 조건으로 비교되고, 측지 안테나의 방위각 성분은 보통 1–2 mm 이하.
% 레이돔: RINEX 에서 레이돔이 비어 있으면 'NONE' 으로 본다 (ANTEX 관례, 레이돔 없는 보정값).
% 설계 이유: 62 MB 파일 전체를 구조체로 만들지 않고, 필요한 종류의 항목만 문자열 검색으로 찾아 읽는다.

txt = fileread(file);
ant = struct('type', {}, 'found', {}, 'code', {}, 'pco', {}, 'zen', {}, 'pcv', {}, 'method', {}, 'date', {});
for k = 1:numel(types)
    key = norm_type(types{k});
    a = struct('type', key, 'found', false, 'code', {{}}, 'pco', zeros(0, 3), 'zen', [], 'pcv', [], ...
        'method', '', 'date', '');
    tok = strsplit(key, ' ');
    pat = sprintf('\n%-16s%-4s', tok{1}, tok{2});           % TYPE / SERIAL NO 줄의 1–20 열
    for p = strfind(txt, pat)
        e = find(txt(p + 1:end) == newline, 1) + p;
        ln = txt(p + 1:e - 1);
        if ~contains(ln, 'TYPE / SERIAL NO'), continue; end
        q = strfind(txt(p:end), 'END OF ANTENNA');
        b = antex_block(txt(p + 1:p + q(1)));            % 항목 해석은 antex_block (위성용 read_antex_sat 와 공유)
        a.code = b.code; a.pco = b.pco; a.zen = b.zen; a.pcv = b.pcv; a.method = b.method; a.date = b.date;
        a.found = true;
        break;
    end
    ant(k) = a;
end
end

function key = norm_type(t)
tok = strsplit(strtrim(t));
if numel(tok) < 2, tok{2} = 'NONE'; end
key = [tok{1} ' ' tok{end}];
end
