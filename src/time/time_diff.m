function dt = time_diff(week1, tow1, week2, tow2)
% TIME_DIFF  두 GPS 시각의 차 t1 - t2 [s].
%
%   dt = time_diff(week1, tow1, week2, tow2)
%
% 수식: dt = (week1 - week2)*604800 + (tow1 - tow2)
% 설계 이유: 주 경계(토요일 24시)를 넘는 시간차, 예컨대 궤도력 toe 가 다음 주에
%   속하는 경우에도 정확하게 계산하기 위해 항상 이 함수를 거친다.
%   주 차이와 초 차이를 따로 빼므로 큰 수끼리 빼서 생기는 정밀도 손실도 없다.

dt = (week1 - week2) * 604800 + (tow1 - tow2);
end
