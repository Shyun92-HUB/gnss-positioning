function S = interval_summary(S, sol, cfg)
% INTERVAL_SUMMARY  해의 구간에 따라 달라지는 요약 값: 저장할 때(write_outputs)와 GUI 의 분석 구간(cut_result)이 함께 쓴다.
%
%   S = interval_summary(S, sol, cfg)      % S: 채워 넣을 meta.summary (처음이면 struct())
%   채우는 값: n_epoch, n_valid, availability_pct, stat_counts, n_invalid, invalid_counts, invalid_text, ns_mean, dop_mean,
%             ar (RTK: 고정해·실수해의 수와 비율), fde (이상치 제거), ppp_est (PPP 추정 상태의 문구)
%   수렴 시간과 처리 시간은 처음부터 잰 값이라 여기서 바꾸지 않는다.
S.n_epoch = numel(sol.tow);
S.n_valid = sum(sol.valid);
S.availability_pct = 100 * S.n_valid / max(1, S.n_epoch);
st = sol.stat; st(cellfun(@isempty, st)) = {'none'};
u = unique(st); S.stat_counts = struct();
for k = 1:numel(u)
    S.stat_counts.(matlab.lang.makeValidName(u{k})) = sum(strcmp(st, u{k}));
end
[S.n_invalid, S.invalid_counts, S.invalid_text] = invalid_summary(sol);
v = sol.valid;
S.ns_mean = mean(sol.ns(v));
S.dop_mean = struct('gdop', mean(sol.dop(v, 1), 'omitnan'), 'pdop', mean(sol.dop(v, 2), 'omitnan'), ...
    'hdop', mean(sol.dop(v, 3), 'omitnan'), 'vdop', mean(sol.dop(v, 4), 'omitnan'));
if strcmpi(cfg.mode, 'rtk')                     % 비율은 전체 epoch 기준
    nx = sum(fix_split(sol)); nl = S.n_valid - nx; if ~isfield(S, 'ar'), S.ar = struct(); end
    S.ar.n_fix = nx; S.ar.fix_pct = 100 * nx / max(1, S.n_epoch); S.ar.n_float = nl; S.ar.float_pct = 100 * nl / max(1, S.n_epoch);
    S.ar.n_rejected = sum(sol.n_fixrej); S.ar.n_reset = sum(sol.n_reset);
end
m = ''; if isfield(S, 'fde'), m = S.fde.method; end      % 방법을 저장하지 않은 예전 결과는 read_result 가 적은 문구를 지킨다
S.fde = fde_summary(sol, cfg); if ~isempty(m), S.fde.method = m; end
if strcmpi(cfg.mode, 'ppp'), S.ppp_est = ppp_est_lines(sol, cfg, getfield(signal_plan(cfg), 'sys')); end
end
