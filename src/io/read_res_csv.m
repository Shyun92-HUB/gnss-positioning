function res = read_res_csv(file, sol)
% READ_RES_CSV  write_res_csv 로 저장한 위성별 잔차를 res 구조로 다시 읽는다.
%
%   res = read_res_csv(file, sol)       % sol: 같은 실행의 해 (epoch 번호를 시각으로 찾는다)
%   출력: res - epoch, sat, el, az [rad], v, sigma [m], w, excluded, (있으면) snr [dBHz], type (1 위상 2 코드), freq, ref (기준 위성), v_fix (고정해의 잔차)  (열벡터, run_positioning 의 res 와 같음)
fid = fopen(file, 'r');
if fid < 0, error('read_res_csv:open', '파일을 열 수 없습니다: %s', file); end
c = onCleanup(@() fclose(fid));
hdr = strsplit(strtrim(fgetl(fid)), ',');
fmt = repmat({'%f'}, 1, numel(hdr));
fmt(strcmp(hdr, 'time_gpst')) = {'%*s'};
fmt(ismember(hdr, {'sat', 'ref'})) = {'%s'};
C = textscan(fid, strjoin(fmt, ''), 'Delimiter', ',', 'EmptyValue', NaN);
hdr(strcmp(hdr, 'time_gpst')) = [];
for k = 1:numel(hdr), col.(hdr{k}) = C{k}; end
key = @(w, t) round((w * 604800 + t) * 1000);           % 1 ms 단위 정수 시각
[ok, res.epoch] = ismember(key(col.week, col.tow_s), key(sol.week, sol.tow));
if ~all(ok), error('read_res_csv:epoch', '잔차 파일의 시각이 해 파일에 없습니다 (서로 다른 실행의 파일): %s', file); end
res.sat = to_id(col.sat);
res.el = col.el_deg * pi / 180; res.az = col.az_deg * pi / 180;
res.v = col.v_m; res.sigma = col.sigma_m;
n = numel(res.v);
if isfield(col, 'w'), res.w = col.w; else, res.w = nan(n, 1); end                          % 이전 파일 호환
if isfield(col, 'excluded'), res.excluded = col.excluded ~= 0; else, res.excluded = false(n, 1); end
if isfield(col, 'snr_dbhz'), res.snr = col.snr_dbhz; end
if isfield(col, 'type'), res.type = col.type; res.freq = col.freq; end
if isfield(col, 'ref'), res.ref = to_id(col.ref); end
if isfield(col, 'v_fix_m'), res.v_fix = col.v_fix_m; end
end

function s = to_id(c)
[u, ~, iu] = unique(c);
id = cellfun(@(q) sat_id(q(1), str2double(q(2:end))), u);
s = reshape(id(iu), [], 1);
end
