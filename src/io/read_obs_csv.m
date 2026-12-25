function q = read_obs_csv(file, sol)
% READ_OBS_CSV  write_obs_csv 로 저장한 관측 상태를 res.obs_tab 구조로 다시 읽는다.
%
%   q = read_obs_csv(file, sol)       % sol: 같은 실행의 해 (epoch 번호를 시각으로 찾는다). 슬립 열이 없는 파일이면 []
fid = fopen(file, 'r');
if fid < 0, error('read_obs_csv:open', '파일을 열 수 없습니다: %s', file); end
c = onCleanup(@() fclose(fid));
q = [];
if ~contains(fgetl(fid), ',slip'), return; end
C = textscan(fid, '%*s%f%f%f%s%f%f%f%f%f', 'Delimiter', ',');
key = @(w, t) round((w * 604800 + t) * 1000);           % 1 ms 단위 정수 시각
[ok, ep] = ismember(key(C{1}, C{2}), key(sol.week, sol.tow));
if ~all(ok), error('read_obs_csv:epoch', 'SNR 파일의 시각이 해 파일에 없습니다 (서로 다른 실행의 파일): %s', file); end
[u, ~, iu] = unique(C{4});
id = cellfun(@(s) sat_id(s(1), str2double(s(2:end))), u);
q = struct('epoch', ep(:), 'sat', reshape(id(iu), [], 1), 'freq', C{5}, 'el', C{6} * pi / 180, 'az', C{7} * pi / 180, 'snr', C{8}, 'rcv', C{3}, 'slip', C{9});
end
