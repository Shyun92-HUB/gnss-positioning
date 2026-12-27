function [day0, overlap] = align_days(S)
% ALIGN_DAYS  결과 A, B 를 함께 그릴 시간축의 원점(0 시)과, 두 결과의 시간대가 겹치는지.
%   [day0, overlap] = align_days(S)       % S: {solA, solB} (없으면 []),  day0: 이른 쪽의 첫날 [week, tow]
% 겹치지 않으면 GUI 는 둘을 비교하지 않는다 (버전 1). 날짜가 다른 결과를 같은 시각끼리 놓으면 가로축과 분석 구간이 어느 날의 것인지 알기 어려워서다.
r = nan(2, 2); D = nan(2, 2);
for j = 1:2
    if isempty(S{j}), continue; end
    s = S{j}; w = s.week(1); D(j, :) = [w, floor(s.tow(1) / 86400) * 86400];
    r(j, :) = s.week([1 end]) * 604800 + s.tow([1 end]);
end
[~, j] = min(r(:, 1)); day0 = D(j, :);
overlap = any(isnan(r(:, 1))) || max(r(:, 1)) <= min(r(:, 2));
end
