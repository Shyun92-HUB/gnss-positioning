function d = gui_angle_parse(t)
% GUI_ANGLE_PARSE  각도 글자 → 도(소수). 도와 도분초를 모두 읽는다.
%   36.522213381 / 36° 31' 19.96817" / 36 31 19.96817 / 36:31:19.96817 / 36도 31분 19.96817초
%   d = ±(도 + 분/60 + 초/3600). 음수(남위·서경)는 앞에 '-' 하나.  '-0 30 0' = -0.5°
% 읽을 수 없으면 오류: 분·초는 0 이상 60 미만, 소수는 마지막 숫자에만 쓸 수 있다
s = strtrim(regexprep(char(t), '[°º''"′″’”:도분초]', ' '));
neg = startsWith(s, '-');
q = strsplit(strtrim(regexprep(s, '^[-+]', '')));
ok = numel(q) <= 3 && all(~cellfun(@isempty, regexp(q, '^(\d+\.?\d*|\.\d+)$', 'once')));
if ok
    n = str2double(q);
    ok = all(n(2:end) < 60) && all(n(1:end - 1) == floor(n(1:end - 1)));
end
if ~ok
    error('gui:value', '각도를 읽을 수 없습니다: %s\n도(36.5222) 또는 도분초(36 31 19.968)로 넣어 주세요. 분과 초는 60보다 작아야 합니다.', char(t));
end
d = sum(n ./ 60 .^ (0:numel(n) - 1));
if neg, d = -d; end
end
