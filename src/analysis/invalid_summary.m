function [n, counts, text] = invalid_summary(sol)
% INVALID_SUMMARY  해가 구해지지 않은(무효) epoch 수와 이유별 개수.
%
%   [n, counts, text] = invalid_summary(sol)
%   출력: n      - 무효 epoch 수 (sol.valid == false)
%         counts - struct, 이유(sol.stat)별 개수. 빈 stat 은 'none'
%         text   - 표시용 문자열, 예 ' (위성 부족 lack 12, χ² chi2 20)'  (무효가 없으면 '')
% 이유 코드 (run_positioning): lack 위성 < 4, diverge 미수렴, no_base 기준국 없음, chi2·gdop LSQ 품질,
%   nis EKF NIS, gate_fail EKF 게이팅, init_* EKF 초기화 실패

names = struct('lack', '위성 부족', 'diverge', '미수렴', 'no_base', '기준국 없음', 'chi2', 'χ² 검사', ...
    'gdop', 'GDOP', 'nis', 'NIS 검사', 'gate_fail', '게이팅', 'none', '미처리');
bad = ~sol.valid;
n = sum(bad);
st = sol.stat(bad);
st(cellfun(@isempty, st)) = {'none'};
[u, ~, j] = unique(st);
c = accumarray(j(:), 1, [numel(u), 1]);
[c, o] = sort(c, 'descend'); u = u(o);
counts = struct();
parts = cell(1, numel(u));
for k = 1:numel(u)
    f = matlab.lang.makeValidName(u{k});
    counts.(f) = c(k);
    if isfield(names, f), lab = names.(f); elseif startsWith(u{k}, 'init_'), lab = 'EKF 초기화 실패'; else, lab = u{k}; end
    parts{k} = sprintf('%s %s %d', lab, u{k}, c(k));
end
if n > 0
    text = [' (' strjoin(parts, ', ') ')'];
else
    text = '';
end
end
