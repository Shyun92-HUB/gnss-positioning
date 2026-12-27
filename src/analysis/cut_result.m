function R = cut_result(R, lim)
% CUT_RESULT  측위 결과에서 고른 구간의 epoch 만 남긴다 (GUI 의 분석 구간). 측위는 다시 하지 않는다.
%
%   R = cut_result(R, lim)
%   입력: R   - struct (sol, res, cfg, meta). 저장한 결과는 read_result
%         lim - [시작, 종료] 시간축의 원점부터 잰 시각 [s] (day_seconds, 양 끝 포함). 자정을 넘으면 86400 보다 크다
%   출력: sol, res, res.obs_tab 은 구간의 행만 남고 epoch 번호는 1 부터 다시 매긴다. meta.summary 는 구간의 값 (interval_summary)
%         sol.day0 - 자르기 전의 원점.  sol.cut - first: 구간이 자료의 첫 epoch 부터인지,  n_all: 전체 epoch 수,  k: 남긴 epoch (전체의 번호)
% 결과를 자르는 곳을 여기 하나로 두어, 그 뒤의 통계와 그림은 모두 같은 구간의 값이 된다.
% 필터의 해는 처음부터 이어서 계산한 값이다. 구간만 따로 측위한 결과가 아니다.
[t, day0] = day_seconds(R.sol); n = numel(t);
k = t >= lim(1) - 1e-3 & t <= lim(2) + 1e-3;                 % 1 ms: 시각의 반올림 오차
no = zeros(n, 1); no(k) = 1:sum(k);
s = R.sol;
for f = setdiff(fieldnames(s), {'isb_sys', 'day0'})'                % isb_sys 는 epoch 이 아니라 시스템의 목록
    v = s.(f{1}); if size(v, 1) == n, c = repmat({':'}, 1, ndims(v)); c{1} = k; s.(f{1}) = v(c{:}); end
end
s.day0 = day0; s.cut = struct('first', k(1), 'n_all', n, 'k', find(k));
r = rows(R.res, no);
if isfield(r, 'obs_tab'), r.obs_tab = rows(r.obs_tab, no); end
if ~isfield(s, 'excl')                                       % 저장한 결과에는 제외 목록이 없다: 잔차의 제외 표시로 만든다
    s.excl = cell(numel(s.tow), 1);
    for i = unique(reshape(r.epoch(r.excluded), 1, [])), s.excl{i} = reshape(unique(r.sat(r.epoch == i & r.excluded)), 1, []); end
end
R.sol = s; R.res = r;
R.meta.summary = interval_summary(R.meta.summary, s, R.cfg);
if isfield(R.meta, 'base') && any(s.valid) && isfield(R.meta.base, 'xyz_m') && numel(R.meta.base.xyz_m) == 3
    R.meta.base.baseline_m = median(vecnorm(s.x(s.valid, :) - reshape(R.meta.base.xyz_m, 1, 3), 2, 2));
    if isfield(s, 'ion_on'), R.meta.base.iono = iono_text(s); end
end
end

function r = rows(r, no)                                     % 행마다 값이 하나인 표에서 구간의 행만 남긴다
n = numel(r.epoch); k = no(r.epoch) > 0; e = no(r.epoch);
for f = fieldnames(r)'
    if strcmp(f{1}, 'obs_tab'), continue; end
    v = r.(f{1}); if size(v, 1) == n, r.(f{1}) = v(k, :); elseif isvector(v) && numel(v) == n, r.(f{1}) = v(k); end
end
r.epoch = reshape(e(k), size(r.epoch));
end
