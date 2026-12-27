function [bad, lines, note] = snr_mask(obs, sp, cfg, who)
% SNR_MASK  신호가 약한 관측을 가려낸다. SPP, DGNSS, RTK, PPP 의 이동국과 기준국이 모두 이 함수를 쓴다.
%
%   [bad, lines, note] = snr_mask(obs, sp, cfg, who)
%   입력: obs - read_rinex_obs 결과 (열 = 주파수 k 마다 [의사거리, SNR, 위상] = 3k−2, 3k−1, 3k)
%         sp  - signal_plan,  cfg.snr_mask_dbhz (첫 주파수), cfg.snr_mask2_dbhz (둘째 주파수) [dBHz], 0 = 끔
%         who - 안내 문구용 이름 ('이동국' | '기준국')
%   출력: bad   - M×1 논리: 이 epoch 에서 쓰지 않을 위성 (obs 의 행)
%         lines - 요약 문구 (cell, 끄면 빈 cell),  note - 마스크를 적용하지 못한 신호의 알림 (cell)
%
% 규칙:  bad = 어느 주파수든 (관측이 있고  S_k < 기준값_k)
%   - 기준값을 주파수마다 따로 둔다: GPS L2 P(Y) (C2W) 는 암호화된 코드를 반무코드 방식으로 추적해 L1 C/A 보다 SNR 이 낮게 기록된다.
%   - 한 주파수만 약해도 위성을 뺀다: 이중 주파수 RTK·PPP 는 두 주파수가 모두 있는 위성만 쓰므로 (IF 조합, 전리층 상태) 한쪽만 남겨도 쓸 곳이 없다.
%   - 그 신호의 SNR 이 파일에 하나도 없으면 약한지 알 수 없으므로 그 신호는 가리지 않고 알린다. 다른 관측에는 SNR 이 있는데
%     그 관측만 비어 있거나 0 이면 뺀다 (RTKLIB testsnr 도 0 을 기준값 미만으로 본다).
% 적용 (snr_drop): 사이클 슬립 검출 뒤에 의사거리·위상을 NaN 으로 바꾼다. 검출은 모든 관측으로 이어 가므로 잠깐 약해진 위성의
%   미지정수를 버리지 않고, 가려진 동안 생긴 슬립도 놓치지 않는다 (rtk_amb, run_ppp 는 보이지 않는 위성의 슬립도 재시작한다).
%   RTK 는 가려진 시간이 rtk.max_out_s 를 넘으면 다른 단절과 같이 미지정수를 재시작한다.

th = [cfg.snr_mask_dbhz, cfg.snr_mask2_dbhz];
bad = false(numel(obs.sat), 1); lines = {}; note = {};
if ~any(th(1:sp.nf) > 0), return; end
ss = sat_sys(obs.sat(:));
seen = false(size(bad)); t = cell(1, 0);
for k = 1:sp.nf
    P = obs.val(:, 3 * k - 2); q = obs.val(:, 3 * k - 1); L = obs.val(:, 3 * k);
    has = (isfinite(P) & P ~= 0) | (isfinite(L) & L ~= 0);
    seen = seen | has;
    if ~(th(k) > 0), continue; end
    t{end + 1} = sprintf('%s 주파수 %g dBHz', ternary(k == 1, '첫', '둘째'), th(k)); %#ok<AGROW>
    for s = sp.sys
        r = has & ss(:) == s;
        if ~any(r), continue; end
        if ~any(q(r) > 0)
            note{end + 1} = sprintf('%s 관측 파일에 %s %s 의 SNR 이 없어 이 신호에는 SNR 마스크를 적용하지 않았습니다.', who, s, sp.by.(s).codes{k}); %#ok<AGROW>
            continue;
        end
        bad = bad | (r & ~(q >= th(k)));
    end
end
lines = {sprintf('SNR 마스크 (%s): %s 관측의 %.1f%% 제외 (고도각 마스크 아래의 위성 포함)', strjoin(t, ', '), who, 100 * sum(bad) / max(1, sum(seen)))};
end

function s = ternary(t, a, b)
if t, s = a; else, s = b; end
end
