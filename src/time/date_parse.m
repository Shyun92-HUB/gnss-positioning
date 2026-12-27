function [week, tow] = date_parse(t)
% DATE_PARSE  '2026-12-01' 꼴의 날짜를 그날 0 시(GPST)의 week, tow 로 바꾼다. 형식이 틀리거나 없는 날짜(2월 30일)면 NaN.
week = NaN; tow = NaN;
q = regexp(strtrim(t), '^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})$', 'tokens', 'once');
if isempty(q), return; end
v = str2double(q); if v(2) < 1 || v(2) > 12 || v(3) < 1, return; end
[w, s] = cal2gpst(v(1), v(2), v(3), 0, 0, 0);
if strcmp(date_text([w s], 0), sprintf('%04d-%02d-%02d', v)), week = w; tow = s; end
end
