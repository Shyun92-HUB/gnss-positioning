function av = signal_avail(obs, bobs, sp, nav, cfg, pos, progress)
% SIGNAL_AVAIL  선택한 신호(주파수)로 측위가 가능한지 측위 전에 판단한다.
%
%   av = signal_avail(obs, bobs, sp, nav, cfg, pos)
%   입력: obs  - 이동국 관측 (run_positioning 의 열 배치: 주파수 k 마다 [P_k, S_k, L_k] = 열 3k−2..3k)
%         bobs - 기준국 관측 (같은 열 배치), SPP 면 []
%         sp   - signal_plan 결과,  nav - 항법,  cfg - 설정
%         pos  - 고도각 계산 위치 (1×3 ECEF): DGNSS·RTK = 기준국 좌표, SPP = 헤더 근사 좌표 (NaN 이면 마스크 생략)
%         progress - (선택) epoch 마다 progress(j, 전체) 를 부른다 (진행 표시)
%   출력: av
%     .n_epoch           이동국 epoch 수
%     .n_used  (N×1)     epoch 별 "쓸 수 있는 위성 수": 고도각 ≥ 마스크, 궤도력 정상, 선택한 모든 주파수의
%                        의사거리(와 require_phase 이면 위상)가 이동국·기준국 양쪽에 있는 위성.
%                        SNR 마스크에 걸린 위성은 모든 주파수의 신호가 없는 것으로 센다
%     .n_vis   (N×1)     같은 조건에서 신호 조건만 뺀 위성 수 (양쪽에서 관측된 위성)
%     .frac_ge4, .frac_ge5   위성 ≥ 4 (해를 구할 수 있음), ≥ 5 (χ²/NIS 검사 가능) 인 epoch 비율
%     .mean_used, .min_used
%     .freq(k)  .code, .frac (보이는 위성·epoch 중 이 주파수 신호가 양쪽에 있는 비율), .n_sat (한 번이라도
%               신호가 있는 위성 수), .sat_missing (보이지만 이 신호가 한 번도 없는 위성 번호)
%     .ok   frac_ge4 ≥ cfg.signal_check.min_frac,   .lines  보고용 문자열 (cell)
%
% 판단 기준:
%   미지수가 4개(위치 3 + 시계 1)이므로 위성 ≥ 4 epoch 에서만 해가 나온다. ≥ 5 는 잔여 자유도가 있어
%   χ² (LSQ) / NIS (EKF) 검사로 이상치를 잡을 수 있다. 실제 측위에서는 이동국 고도각·이상치 검사가
%   더해지므로 이 값은 "상한" 이다 (측위 후 해 없음 epoch 수와 함께 본다).
% 설계 이유: 신호가 일부 위성에만 있으면(L2C: IIR-M 이후, L5: IIF 이후) 위성 수가 모자라는 epoch 가
%   많아진다. 측위를 다 돌린 뒤 해가 빈 이유를 찾는 대신, 먼저 신호 보유 현황을 보고 판단한다.

if nargin < 7, progress = @(varargin) []; end
C = gnss_const();
mask = cfg.elev_mask_deg * pi / 180;
need_phase = (strcmpi(cfg.mode, 'dgnss') && cfg.dgnss.require_phase) || strcmpi(cfg.mode, 'rtk');
use_mask = all(isfinite(pos)) && norm(pos) > 1;

[fr, lr, epr] = epoch_rows(obs);
if ~isempty(bobs)
    [fb, lb, epb] = epoch_rows(bobs);
    tb = (bobs.ep_week(epb) - obs.ep_week(1)) * 604800 + bobs.ep_tow(epb);
end
N = numel(obs.ep_tow);
av.n_epoch = N;
av.n_used = zeros(N, 1);
av.n_vis = zeros(N, 1);
nf = sp.nf;
cnt_vis = 0; cnt_sig = zeros(1, nf);
seen = false(1, C.max_sat); has = false(C.max_sat, nf);
for j = 1:numel(fr)
    progress(j, numel(fr));
    i = epr(j);
    r = fr(j):lr(j);
    sat = obs.sat(r);
    ok_sig = has_sig(obs.val(r, :), nf, need_phase);          % n×nf
    if isfield(obs, 'snr_bad'), ok_sig(obs.snr_bad(r), :) = false; end      % SNR 마스크 (snr_mask)
    if ~isempty(bobs)
        t = (obs.ep_week(i) - obs.ep_week(1)) * 604800 + obs.ep_tow(i);
        [age, kb] = min(abs(tb - t));
        if isempty(age) || age > cfg.dgnss.max_age_s, continue; end
        rb = fb(kb):lb(kb);
        [~, ia, ib] = intersect(sat, bobs.sat(rb), 'stable');
        sat = sat(ia);
        ok_sig = ok_sig(ia, :) & has_sig(bobs.val(rb(ib), :), nf, need_phase);
        if isfield(bobs, 'snr_bad'), ok_sig(bobs.snr_bad(rb(ib)), :) = false; end
        r = r(ia);
    end
    % 궤도력·고도각 (첫 주파수 의사거리로 송신 시각; 없으면 2만 km 거리로 근사)
    P = obs.val(r, 1);
    P(~isfinite(P) | P == 0) = 2.2e7;
    sv = sat_posclk(obs.ep_week(i), obs.ep_tow(i), sat, P, nav);
    vis = sv.ok;
    if use_mask
        [~, el] = sat_azel(sv.rs, pos);
        vis = vis & el >= mask;
    end
    av.n_vis(i) = sum(vis);
    av.n_used(i) = sum(vis & all(ok_sig, 2));
    cnt_vis = cnt_vis + sum(vis);
    cnt_sig = cnt_sig + sum(ok_sig(vis, :), 1);
    s = sat(vis);
    seen(s) = true;
    has(s, :) = has(s, :) | ok_sig(vis, :);
end
av.frac_ge4 = mean(av.n_used >= 4);
av.frac_ge5 = mean(av.n_used >= 5);
av.mean_used = mean(av.n_used);
av.min_used = min(av.n_used);
for k = 1:nf
    if isfield(sp, 'sys') && numel(sp.sys) > 1
        av.freq(k).code = strjoin(arrayfun(@(s) [s ':' sp.by.(s).codes{k}], sp.sys, 'UniformOutput', false), ' ');
    else
        av.freq(k).code = sp.codes{k};
    end
    av.freq(k).frac = cnt_sig(k) / max(cnt_vis, 1);
    av.freq(k).n_sat = sum(has(:, k));
    av.freq(k).sat_missing = find(seen(:) & ~has(:, k))';
end
av.ok = av.frac_ge4 >= cfg.signal_check.min_frac;

% ---- 보고 문장
L = {sprintf('신호 충분성 (%s, %s): 고도각 %g° 이상·양쪽 관측 위성 기준%s', sp.label, sp.mode, ...
    cfg.elev_mask_deg, ternary(need_phase, ', 위상 필요', ''))};
for k = 1:nf
    F = av.freq(k);
    L{end + 1} = sprintf('  %s: 보이는 위성·epoch 의 %.1f%% 에 신호, 위성 %d개 보유%s', F.code, 100 * F.frac, ...
        F.n_sat, ternary(isempty(F.sat_missing), '', sprintf(' (없음: %s)', strjoin(sat_str(F.sat_missing)', ' '))));
end
L{end + 1} = sprintf('  epoch 별 사용 가능 위성: 평균 %.1f, 최소 %d / ≥4개 %.1f%% (해 가능), ≥5개 %.1f%% (이상치 검사 가능)', ...
    av.mean_used, av.min_used, 100 * av.frac_ge4, 100 * av.frac_ge5);
L{end + 1} = sprintf('  판정: %s (기준 ≥4개 epoch %.0f%% 이상)', ternary(av.ok, '충분', '부족'), 100 * cfg.signal_check.min_frac);
av.lines = L;
end

% ------------------------------------------------------------------------
function ok = has_sig(val, nf, need_phase)
% 주파수별 신호 존재: 의사거리(열 3k−2), 위상(열 3k) 이 유한하고 0 이 아님
ok = false(size(val, 1), nf);
for k = 1:nf
    P = val(:, 3 * k - 2);
    ok(:, k) = isfinite(P) & P ~= 0;
    if need_phase
        L = val(:, 3 * k);
        ok(:, k) = ok(:, k) & isfinite(L) & L ~= 0;
    end
end
end

function [f, l, ep] = epoch_rows(o)
f = find([true; diff(o.epoch_idx) ~= 0]);
l = [f(2:end) - 1; numel(o.epoch_idx)];
ep = o.epoch_idx(f);
end

function s = ternary(t, a, b)
if t, s = a; else, s = b; end
end
