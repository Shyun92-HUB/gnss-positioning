function F = fde_summary(sol, cfg)
% FDE 요약: 제외가 있었던 epoch 수, 제외 위성 수 합계, 위성별 제외 횟수(많은 순)
F.method = cfg.fde.method;
if ~isfield(sol, 'excl'), sol.excl = cell(numel(sol.tow), 1); end
e = sol.excl(~cellfun(@isempty, sol.excl));
F.n_epoch = numel(e);
% RTK·PPP 의 제외 목록은 측정 행 번호 (sat + 1000·주파수, 코드면 + 10000) → 위성 번호로. 같은 epoch 의 같은 위성은 한 번만 센다
e = cellfun(@(q) unique(mod(reshape(q, 1, []), 1000), 'stable'), e, 'UniformOutput', false);
s = [e{:}];
F.n_excluded = numel(s);
F.text = '';
F.by_sat = struct();
if isempty(s), return; end
[u, ~, j] = unique(s);
c = accumarray(j(:), 1);
[c, o] = sort(c, 'descend'); u = u(o);
ss = sat_str(u);
parts = cell(1, numel(u));
for k = 1:numel(u)
    F.by_sat.(ss{k}) = c(k);
    parts{k} = sprintf('%s %d', ss{k}, c(k));
end
F.text = strjoin(parts, ', ');
end
