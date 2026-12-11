function sat = sat_id(sys, prn)
% SAT_ID  위성 시스템 문자 + PRN 을 내부 위성번호(정수)로 바꾼다.
%
%   sat = sat_id(sys, prn)
%   입력: sys - 시스템 문자 ('G','R','E','C','J'), 스칼라 char 또는 N×1 char
%         prn - PRN 번호 (N×1)
%   출력: sat - 내부 위성번호 (N×1), 지원하지 않는 시스템/범위면 0
%
% 설계 이유: RTKLIB 와 같은 방식으로 모든 시스템의 위성을 1..MAXSAT 의 정수 하나로
%   표현하면 배열 인덱스로 바로 쓸 수 있고(위성별 상태, 궤도력 검색),
%   Python 으로 옮겨도 numpy 정수 배열로 그대로 유지된다.
%   1단계는 GPS 만 쓰지만 다중 GNSS 확장을 위해 구간을 미리 정해 둔다.
%     G: 1-32, R: 33-59, E: 60-95, C: 96-158, J: 159-168

sys = char(sys(:));
prn = double(prn(:));
if numel(sys) == 1 && numel(prn) > 1
    sys = repmat(sys, numel(prn), 1);
end

sat = zeros(numel(prn), 1);
%          시스템 최소PRN 최대PRN 오프셋
table = {  'G',   1,      32,     0;
           'R',   1,      27,     32;
           'E',   1,      36,     59;
           'C',   1,      63,     95;
           'J',   1,      10,     158 };
for k = 1:size(table, 1)
    idx = (sys == table{k,1}) & prn >= table{k,2} & prn <= table{k,3};
    sat(idx) = prn(idx) + table{k,4};
end
end
