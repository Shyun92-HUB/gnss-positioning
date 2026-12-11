function write_res_csv(file, res, sol)
% WRITE_RES_CSV  위성별 사후 잔차를 long 형식 CSV 로 저장한다 (한 행 = 한 epoch × 한 위성).
%
%   write_res_csv(file, res, sol)
%   열: time_gpst, week, tow_s, sat('G05'), el_deg, az_deg, v_m, sigma_m, vn
%       v_m     사후 잔차 v = P − h(x̂)  [m]
%       sigma_m 측정 모델 σ = √R_ii     [m]
%       vn      정규화 잔차 v/σ (가중치 모델이 맞는지, 위성·고도각별 이상을 보는 지표)
% 설계 이유: long 형식이라 위성 수가 epoch 마다 달라도 빈칸이 없고, 위성별·고도각별
%   그룹 통계(다중경로, P1-C1 편향 등)를 groupby 한 번으로 낼 수 있다.

ts = gpst_str(sol.week(res.epoch), sol.tow(res.epoch), 'iso');
ss = sat_str(res.sat);
d = fileparts(file);
if ~isempty(d) && ~isfolder(d), mkdir(d); end
fid = fopen(file, 'w');
if fid < 0, error('write_res_csv:open', '파일을 열 수 없습니다: %s', file); end
c = onCleanup(@() fclose(fid));
fprintf(fid, 'time_gpst,week,tow_s,sat,el_deg,az_deg,v_m,sigma_m,vn\n');
r2d = 180 / pi;
for k = 1:numel(res.v)
    e = res.epoch(k);
    fprintf(fid, '%s,%d,%.3f,%s,%.3f,%.3f,%.4f,%.4f,%.4f\n', ts{k}, sol.week(e), sol.tow(e), ss{k}, ...
        res.el(k) * r2d, res.az(k) * r2d, res.v(k), res.sigma(k), res.v(k) / res.sigma(k));
end
end
