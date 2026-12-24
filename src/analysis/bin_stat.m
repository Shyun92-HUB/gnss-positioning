function s = bin_stat(el, v, edge, stat)
% BIN_STAT  고도각 구간별 통계 (1 × 구간 수). el [°], v 값, edge 구간 경계, stat 'rms' | 'mean'. 표본이 5개보다 적으면 NaN
s = nan(1, numel(edge) - 1);
for k = 1:numel(s)
    x = v(el >= edge(k) & el < edge(k + 1));
    if numel(x) < 5, continue; end               % 표본이 너무 적은 구간은 비워 둔다
    if strcmp(stat, 'rms'), s(k) = sqrt(mean(x .^ 2)); else, s(k) = mean(x); end
end
end
