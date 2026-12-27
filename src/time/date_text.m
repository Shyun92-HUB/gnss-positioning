function t = date_text(day0, s)
% DATE_TEXT  원점 day0 = [week, tow] 에서 s 초 뒤의 날짜 (예: '2026-12-01', GPST)
t = gpst_str(day0(1), day0(2) + s, 'iso'); t = t{1}(1:10);
end
