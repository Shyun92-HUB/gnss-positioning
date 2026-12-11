function s = sat_str(sat)
% SAT_STR  내부 위성번호(정수)를 'G05' 같은 RINEX 표기 문자열로 바꾼다 (sat_id 의 역변환).
%
%   s = sat_str(sat)      % sat: N×1 정수 → s: N×1 cellstr ('' = 알 수 없음)
%   구간: G 1-32, R 33-59, E 60-95, C 96-158, J 159-168  (sat_id 와 같은 표)
% 설계 이유: 파일에는 사람이 읽고 다른 도구(RTKLIB, pandas)와 맞출 수 있는 'G05' 를 쓰고,
%   프로그램 내부에서는 배열 인덱스로 쓰기 좋은 정수를 쓴다.

table = {'G', 0, 32; 'R', 32, 59; 'E', 59, 95; 'C', 95, 158; 'J', 158, 168};
sat = double(sat(:));
s = repmat({''}, numel(sat), 1);
for k = 1:size(table, 1)
    idx = find(sat > table{k, 2} & sat <= table{k, 3});
    for j = idx'
        s{j} = sprintf('%s%02d', table{k, 1}, sat(j) - table{k, 2});
    end
end
end
