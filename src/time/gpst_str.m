function s = gpst_str(week, tow, style)
% GPST_STR  (week, tow) 를 GPST 달력 문자열로 바꾼다 (밀리초까지).
%
%   s = gpst_str(week, tow, style)     % N×1 cellstr
%   style: 'iso'    → '2026-12-01T00:00:00.000'  (CSV: pandas.to_datetime 이 바로 읽음)
%          'rtklib' → '2026/12/01 00:00:00.000'  (RTKLIB .pos 의 GPST 열)
% 주의: 표기는 GPST 이며 UTC 가 아니다 (2026 년 기준 GPST = UTC + 18 s).
% 반올림: tow 를 먼저 ms 로 반올림해서 59.9996 s 가 '60.000' 으로 찍히는 것을 막는다.

if nargin < 3, style = 'iso'; end
tow = round(tow(:) * 1000) / 1000;
week = week(:) + floor(tow / 604800);
tow = tow - floor(tow / 604800) * 604800;
[y, mo, d, h, mi, sec] = gpst2cal(week, tow);
if strcmpi(style, 'rtklib')
    f = '%04d/%02d/%02d %02d:%02d:%06.3f';
else
    f = '%04d-%02d-%02dT%02d:%02d:%06.3f';
end
s = cell(numel(tow), 1);
for k = 1:numel(tow)
    s{k} = sprintf(f, y(k), mo(k), d(k), h(k), mi(k), sec(k));
end
end
