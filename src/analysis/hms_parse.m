function s = hms_parse(t)
% HMS_PARSE  시:분:초 (또는 시:분) 를 시각 [s] 로 바꾼다. 형식이 틀리면 NaN. 시는 24 이상도 된다 (자정을 넘긴 자료).
q = strsplit(strtrim(t), ':'); s = NaN;
if ~any(numel(q) == [2 3]) || any(cellfun(@isempty, regexp(q, '^\d+(\.\d+)?$', 'once'))), return; end
v = str2double(q); v(end + 1:3) = 0;
if all(v(1:2) == floor(v(1:2))) && v(2) < 60 && v(3) < 60, s = v(1) * 3600 + v(2) * 60 + v(3); end
end
