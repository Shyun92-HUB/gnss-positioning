function d = dark_color(c)
% DARK_COLOR  색 c 의 어두운 짝. 같은 대상의 둘째 상태(지는 중)나 요약 선을 그릴 때 쓴다.
S = viz_style();
k = find(all(abs(S.series(1:2, :) - c) < 1e-9, 2), 1);
if isempty(k), d = 0.5 * c; else, d = S.strong(k, :); end
end
