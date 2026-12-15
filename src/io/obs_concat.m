function obs = obs_concat(parts)
% OBS_CONCAT  같은 관측소의 연속된 관측 파일(예: 시간별 1 s 파일)을 하나의 obs 로 잇는다.
%
%   obs = obs_concat(parts)
%   입력: parts - read_rinex_obs 결과의 셀 배열 (시간 순서와 무관, 안에서 정렬)
%   출력: obs   - read_rinex_obs 와 같은 구조. header 는 가장 이른 파일의 것,
%                 .file 은 파일 이름 셀 배열, .n_dup 은 앞 파일과 겹쳐 버린 epoch 수
%
% 규칙:
%   1) 파일을 첫 epoch 시각 순으로 정렬한다.
%   2) 앞 파일의 마지막 epoch 이하인 epoch 는 버린다 (시간별 파일 경계의 중복 epoch).
%      t = (week − week₀)·604800 + tow 로 비교한다 (주 경계에서도 단조 증가).
%   3) 행의 epoch_idx 는 이어 붙인 epoch 목록 기준으로 다시 매긴다.
%   4) 관측소·안테나·관측 종류·요청 코드가 다르면 오류: 다른 관측소를 실수로 섞는 것을 막는다.
%      안테나 높이·종류가 다르면 같은 이름이라도 위치 기준이 달라지므로 오류로 본다.
%
% 설계 이유: 측위 루프는 obs 하나만 받는다. 파일 단위 처리를 루프 밖에서 끝내면 SPP·DGNSS·RTK·PPP
%   어느 모드도 고칠 필요가 없다. Python 이식: 같은 규칙으로 DataFrame concat + 시각 필터.

n = numel(parts);
if n == 1, obs = parts{1}; obs.n_dup = 0; return; end

% ---- 1) 시간 순 정렬
w0 = min(cellfun(@(o) o.ep_week(1), parts));
t1 = cellfun(@(o) (o.ep_week(1) - w0) * 604800 + o.ep_tow(1), parts);
[~, ord] = sort(t1);
parts = parts(ord);

% ---- 4) 일관성 검사
h0 = parts{1}.header;
for k = 2:n
    h = parts{k}.header;
    if ~strcmp(h.marker, h0.marker) || ~strcmp(h.ant_type, h0.ant_type) || ...
            any(abs(h.ant_delta_hen - h0.ant_delta_hen) > 1e-4) || ~isequal(parts{k}.codes, parts{1}.codes)
        error('obs_concat:mismatch', '이어 붙일 파일의 관측소·안테나·코드가 다릅니다: %s ↔ %s', ...
            parts{1}.file, parts{k}.file);
    end
    if isfield(h, 'types_v2') && ~isequal(h.types_v2, h0.types_v2)
        error('obs_concat:mismatch', '관측 종류 목록이 다릅니다: %s ↔ %s', parts{1}.file, parts{k}.file);
    end
end

% ---- 2), 3) epoch 이어 붙이기
obs = parts{1};
obs.file = cellfun(@(o) o.file, parts, 'UniformOutput', false);
row_f = {'week', 'tow', 'sys', 'prn', 'sat', 'val', 'lli', 'ssi'};
t_last = (obs.ep_week(end) - w0) * 604800 + obs.ep_tow(end);
n_dup = 0;
for k = 2:n
    o = parts{k};
    te = (o.ep_week - w0) * 604800 + o.ep_tow;
    keep_ep = te > t_last + 1e-6;               % 앞 파일과 겹치는 epoch 버림
    n_dup = n_dup + sum(~keep_ep);
    new_idx = zeros(numel(te), 1);
    new_idx(keep_ep) = numel(obs.ep_tow) + (1:sum(keep_ep))';
    obs.ep_week = [obs.ep_week; o.ep_week(keep_ep)];
    obs.ep_tow  = [obs.ep_tow;  o.ep_tow(keep_ep)];
    obs.ep_flag = [obs.ep_flag; o.ep_flag(keep_ep)];
    kr = keep_ep(o.epoch_idx);                  % 남는 epoch 의 행
    obs.epoch_idx = [obs.epoch_idx; new_idx(o.epoch_idx(kr))];
    for f = row_f
        obs.(f{1}) = [obs.(f{1}); o.(f{1})(kr, :)];
    end
    if any(keep_ep), t_last = max(te(keep_ep)); end
end
obs.n_dup = n_dup;
end
