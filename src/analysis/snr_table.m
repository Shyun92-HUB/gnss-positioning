function r = snr_table(res, f, rcv, mode)
% SNR_TABLE  고른 주파수와 수신기의 SNR 을 그래프 함수가 받는 잔차 모양(epoch, sat, el, az, snr, excluded)으로 만든다.
%
%   r = snr_table(res, f, rcv, mode)
%   입력: f - 몇 번째 주파수,  rcv - 1 이동국(기본), 2 기준국,  mode - 측위 방식 (값이 없는 이유를 적을 때만 쓴다)
%   res.obs_tab (obs_rows): RTK 는 이동국과 기준국, PPP 는 이동국, DGNSS 는 기준국의 SNR.  SPP·DGNSS 의 이동국은 잔차에 붙은 res.snr
%   값이 없으면 r.note 에 그 이유를 적는다 (관측 파일에 없는 것과 저장하지 않은 것은 사용자가 할 일이 다르다)
if nargin < 3, rcv = 1; end
if nargin < 4, mode = ''; end
z = zeros(0, 1);
r = struct('epoch', z, 'sat', z, 'el', z, 'az', z, 'snr', z, 'excluded', false(0, 1), 'note', '');
if rcv == 1 && f == 1 && isfield(res, 'snr')
    for n = {'epoch', 'sat', 'el', 'az', 'snr', 'excluded'}, r.(n{1}) = res.(n{1}); end
elseif isfield(res, 'obs_tab')
    q = res.obs_tab; k = q.freq == f & q.rcv == rcv & isfinite(q.snr);
    r.epoch = q.epoch(k); r.sat = q.sat(k); r.el = q.el(k); r.az = q.az(k); r.snr = q.snr(k); r.excluded = false(sum(k), 1);
end
if isfield(res, 'obs_tab'), r.obs_tab = res.obs_tab; end      % 슬립 표시용 (mark_slips)
if any(isfinite(r.snr)), return; end
who = {'이동국', '기준국'};
if rcv == 2 && any(strcmpi(mode, {'spp', 'ppp'})), r.note = [upper(mode) ' 는 기준국을 쓰지 않습니다.'];
elseif f > 1 && isfield(res, 'snr'), r.note = 'SPP 와 DGNSS 는 첫 주파수의 SNR 만 저장합니다.';
elseif isfield(res, 'obs_tab') || (rcv == 1 && isfield(res, 'snr')), r.note = [who{rcv} ' 관측 파일에 이 주파수의 SNR 이 없습니다.'];
else, r.note = [who{rcv} ' SNR 을 저장하지 않던 때의 결과입니다. 다시 실행하면 볼 수 있습니다.'];
end
end
