function [sys, prn] = sat_sys(sat)
% SAT_SYS  내부 위성번호(정수)에서 시스템 문자와 PRN 을 구한다 (sat_id 의 역변환, 문자 배열판).
%
%   [sys, prn] = sat_sys(sat)
%   입력: sat - N×1 내부 위성번호
%   출력: sys - N×1 char ('G','R','E','C','J', 알 수 없으면 ' '),  prn - N×1 PRN (알 수 없으면 0)
%   구간: G 1-32, R 33-59, E 60-95, C 96-158, J 159-168  (sat_id 와 같은 표)
%
% 설계 이유: 궤도 상수(GM), 궤도력 선택 규칙, 신호 주파수가 시스템마다 다르므로 위성마다
%   시스템을 자주 묻는다. sat_str(문자열)보다 가볍고 벡터 비교(sys == 'E')가 쉬운 char 배열로 돌려준다.

sat = double(sat(:));
sys = repmat(' ', numel(sat), 1);
prn = zeros(numel(sat), 1);
table = {'G', 0, 32; 'R', 32, 59; 'E', 59, 95; 'C', 95, 158; 'J', 158, 168};
for k = 1:size(table, 1)
    in = sat > table{k, 2} & sat <= table{k, 3};
    sys(in) = table{k, 1};
    prn(in) = sat(in) - table{k, 2};
end
end
