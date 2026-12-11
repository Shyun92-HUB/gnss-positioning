function [week, tow] = cal2gpst(y, mo, d, h, mi, s)
% CAL2GPST  GPS 시간계의 달력 시각을 GPS 주(week)와 주중 초(tow)로 바꾼다.
%
%   [week, tow] = cal2gpst(y, mo, d, h, mi, s)
%   입력: 연, 월, 일, 시, 분, 초 (GPST 기준, 배열 가능 — 같은 크기)
%   출력: week - GPS 주 번호 (1980-01-06 00:00 GPST 부터의 주, rollover 없음)
%         tow  - 주중 초 [s], 0 <= tow < 604800 (일요일 00:00 = 0)
%
% 수식:
%   days = D(y,mo,d) - D(1980,1,6)          (D: 그레고리력 날짜의 일련번호)
%   week = floor(days / 7)
%   tow  = (days - 7*week)*86400 + h*3600 + mi*60 + s
%
% 설계 이유:
%   - MATLAB 전용 datenum/datetime 대신 정수 산술 알고리즘(days_from_civil)을
%     써서 Python 으로 그대로 옮길 수 있고 결과도 같게 한다.
%   - 시간은 (week, tow) 쌍으로 들고 다닌다. 1980년 이후 누적 초(~1.4e9)를
%     double 하나로 쓰면 분해능이 ~2e-7 s 로 떨어지므로 tow 로 나눠 정밀도를 지킨다.
%   - 윤초는 다루지 않는다: RINEX 관측 시각이 이미 GPST 이기 때문.

C = gnss_const();
days = days_from_civil(y, mo, d) - days_from_civil(1980, 1, 6);
week = floor(days / 7);
tow  = (days - 7 * week) * C.sec_per_day + h * 3600 + mi * 60 + s;

% 시/분/초 입력이 한 주를 넘거나 음수일 때 정규화
carry = floor(tow / C.sec_per_week);
week = week + carry;
tow  = tow - carry * C.sec_per_week;
end

function n = days_from_civil(y, m, d)
% 그레고리력 (y,m,d) -> 0000-03-01 기준 일련 일수 (H. Hinnant 알고리즘, 정수 연산)
% 3월을 한 해의 시작으로 보면 윤일(2/29)이 해의 마지막에 오므로 계산이 단순해진다.
y = y - (m <= 2);
era = floor(y / 400);
yoe = y - era * 400;                                        % [0, 399]
mp  = mod(m + 9, 12);                                       % 3월=0 ... 2월=11
doy = floor((153 * mp + 2) / 5) + d - 1;                    % [0, 365]
doe = yoe * 365 + floor(yoe / 4) - floor(yoe / 100) + doy;  % [0, 146096]
n = era * 146097 + doe;
end
