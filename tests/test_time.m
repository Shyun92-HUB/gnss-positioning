function test_time()
% TEST_TIME  시간 변환(cal2gpst, gpst2cal, time_diff) 검증
%
% 기준값: GPS 주 번호 두 번째 롤오버(1024주 × 2 = 2048주)가
%         2019-04-07 00:00:00 GPST 에 시작했다는 공개된 사실을 사용한다.

fprintf('test_time\n');

% 1) GPS 시간 원점
[w, t] = cal2gpst(1980, 1, 6, 0, 0, 0);
check(w == 0 && t == 0, 'GPS 원점 1980-01-06 -> week 0, tow 0');

% 2) 두 번째 주 롤오버
[w, t] = cal2gpst(2019, 4, 7, 0, 0, 0);
check(w == 2048 && t == 0, '2019-04-07 00:00 -> week %d, tow %g (기대 2048, 0)', w, t);
[w, t] = cal2gpst(2019, 4, 6, 23, 59, 59);
check(w == 2047 && t == 604799, '2019-04-06 23:59:59 -> week %d, tow %g (기대 2047, 604799)', w, t);

% 3) 윤년 2월 29일 왕복
[w, t] = cal2gpst(2024, 2, 29, 12, 34, 56.789);
[y, mo, d, h, mi, s] = gpst2cal(w, t);
check(y == 2024 && mo == 2 && d == 29 && h == 12 && mi == 34 && abs(s - 56.789) < 1e-9, ...
    '윤일 왕복: 2024-02-29 12:34:56.789 -> (%d, %.3f) -> %04d-%02d-%02d %02d:%02d:%06.3f', ...
    w, t, y, mo, d, h, mi, s);

% 4) 오늘 날짜(작업일) 확인용 출력
[w, t] = cal2gpst(2026, 12, 11, 0, 0, 0);
fprintf('  (참고) 2026-12-11 00:00 GPST = week %d, tow %d (금요일 → tow = 5*86400 = 432000)\n', w, t);
check(t == 5 * 86400, '2026-12-11 은 금요일 (tow = 432000)');

% 5) 무작위 1000개 왕복 (1980~2099)
rng(1);
N = 1000;
w0 = randi([0, 6000], N, 1);
t0 = rand(N, 1) * 604800;
[y, mo, d, h, mi, s] = gpst2cal(w0, t0);
[w1, t1] = cal2gpst(y, mo, d, h, mi, s);
err = abs(time_diff(w1, t1, w0, t0));
check(max(err) < 1e-6, '무작위 %d 개 왕복 최대오차 %.2e s', N, max(err));

% 6) 주 경계를 넘는 시간차
dt = time_diff(2048, 10, 2047, 604790);
check(dt == 20, '주 경계 시간차: (2048,10) - (2047,604790) = %g s', dt);
end
