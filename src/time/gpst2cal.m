function [y, mo, d, h, mi, s] = gpst2cal(week, tow)
% GPST2CAL  GPS 주/주중 초를 GPST 달력 시각으로 바꾼다 (cal2gpst 의 역변환).
%
%   [y, mo, d, h, mi, s] = gpst2cal(week, tow)
%   입력: week, tow (배열 가능)
%   출력: 연, 월, 일, 시, 분, 초 (초는 소수 포함)
%
% 수식: n = D(1980,1,6) + 7*week + floor(tow/86400) 를
%       civil_from_days(H. Hinnant) 로 연월일로 되돌린다.

C = gnss_const();
day_in_week = floor(tow / C.sec_per_day);
sod = tow - day_in_week * C.sec_per_day;               % 하루 중 초
n = days_from_civil(1980, 1, 6) + 7 * week + day_in_week;
[y, mo, d] = civil_from_days(n);

h  = floor(sod / 3600);
mi = floor((sod - h * 3600) / 60);
s  = sod - h * 3600 - mi * 60;
end

function n = days_from_civil(y, m, d)
y = y - (m <= 2);
era = floor(y / 400);
yoe = y - era * 400;
mp  = mod(m + 9, 12);
doy = floor((153 * mp + 2) / 5) + d - 1;
doe = yoe * 365 + floor(yoe / 4) - floor(yoe / 100) + doy;
n = era * 146097 + doe;
end

function [y, m, d] = civil_from_days(n)
era = floor(n / 146097);
doe = n - era * 146097;                                                     % [0, 146096]
yoe = floor((doe - floor(doe / 1460) + floor(doe / 36524) - floor(doe / 146096)) / 365);
y   = yoe + era * 400;
doy = doe - (365 * yoe + floor(yoe / 4) - floor(yoe / 100));                % [0, 365]
mp  = floor((5 * doy + 2) / 153);                                           % [0, 11]
d   = doy - floor((153 * mp + 2) / 5) + 1;
m   = mp + 3 - 12 * (mp >= 10);
y   = y + (m <= 2);
end
