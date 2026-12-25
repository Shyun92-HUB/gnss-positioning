function write_obs_csv(file, q, sol)
% WRITE_OBS_CSV  관측 상태(SNR, 사이클 슬립)를 CSV 로 저장한다 (한 행 = 수신기 × epoch × 위성 × 주파수).
%
%   write_obs_csv(file, q, sol)       % q: res.obs_tab (obs_rows)
%   열: time_gpst, week, tow_s, rcv(1 이동국, 2 기준국), sat('G05'), freq(몇 번째 주파수), el_deg, az_deg, snr_dbhz(없으면 NaN), slip(0 없음, 1 LLI, 2 GF, 3 신호 끊김, 4 MW)
d = fileparts(file);
if ~isempty(d) && ~isfolder(d), mkdir(d); end
fid = fopen(file, 'w');
if fid < 0, error('write_obs_csv:open', '파일을 열 수 없습니다: %s', file); end
c = onCleanup(@() fclose(fid));
fprintf(fid, 'time_gpst,week,tow_s,rcv,sat,freq,el_deg,az_deg,snr_dbhz,slip\n');
if isempty(q.sat), return; end
ts = gpst_str(sol.week, sol.tow, 'iso');
D = [reshape(ts(q.epoch), 1, []); num2cell([sol.week(q.epoch), sol.tow(q.epoch), q.rcv]'); reshape(sat_str(q.sat), 1, []); ...
    num2cell([q.freq, q.el * 180 / pi, q.az * 180 / pi, q.snr, q.slip]')];
fprintf(fid, '%s,%d,%.3f,%d,%s,%d,%.3f,%.3f,%.3f,%d\n', D{:});
end
