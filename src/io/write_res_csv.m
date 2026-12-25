function write_res_csv(file, res, sol)
% WRITE_RES_CSV  위성별 사후 잔차를 long 형식 CSV 로 저장한다 (한 행 = 한 epoch × 한 위성).
%
%   write_res_csv(file, res, sol)
%   열: time_gpst, week, tow_s, sat('G05'), el_deg, az_deg, v_m, sigma_m, vn
%       v_m     사후 잔차 v = P − h(x̂)  [m]
%       sigma_m 측정 모델 σ = √R_ii     [m]
%       vn      정규화 잔차 v/σ (가중치 모델이 맞는지, 위성·고도각별 이상을 보는 지표)
%       w       Baarda w-검정 통계량 (cfg.fde.method ≠ 'none' 일 때, 아니면 NaN)
%       excluded 1 = FDE 로 제외한 위성 (v_m 은 최종 해에서 계산한 잔차, w 는 제외할 때의 값)
%       snr_dbhz 신호 세기 (res.snr 이 있을 때만 쓰는 열, 관측 파일에 없으면 NaN)
%       type, freq (RTK·PPP 만) 1 = 위상, 2 = 코드 / 몇 번째 주파수.  이때 v_m, sigma_m 은 0.01 mm 까지 쓴다 (위상 잔차는 mm 크기)
%       ref     (RTK 만) 이중차분의 기준 위성 ('G05'). 기준 위성은 자기 잔차가 없어 이 열로만 알 수 있다
%       v_fix_m (RTK 만) 미지정수를 정수로 고정한 해의 잔차 [m]. 고정하지 못한 epoch 와 제외한 위성은 NaN.  v_m 은 실수해의 잔차
% 설계 이유: long 형식이라 위성 수가 epoch 마다 달라도 빈칸이 없고, 위성별·고도각별
%   그룹 통계(다중경로, P1-C1 편향 등)를 groupby 한 번으로 낼 수 있다.

ts = gpst_str(sol.week(res.epoch), sol.tow(res.epoch), 'iso');
ss = sat_str(res.sat);
d = fileparts(file);
if ~isempty(d) && ~isfolder(d), mkdir(d); end
fid = fopen(file, 'w');
if fid < 0, error('write_res_csv:open', '파일을 열 수 없습니다: %s', file); end
c = onCleanup(@() fclose(fid));
fprintf(fid, 'time_gpst,week,tow_s,sat,el_deg,az_deg,v_m,sigma_m,vn,w,excluded');
hs = isfield(res, 'snr');
if hs, fprintf(fid, ',snr_dbhz'); end
ht = isfield(res, 'type'); nd = 4 + ht;
if ht, fprintf(fid, ',type,freq'); end
hr = isfield(res, 'ref');
if hr, fprintf(fid, ',ref'); sr = sat_str(res.ref); end
hx = isfield(res, 'v_fix');
if hx, fprintf(fid, ',v_fix_m'); end
fprintf(fid, '\n');
r2d = 180 / pi;
nv = numel(res.v);
if isfield(res, 'w'), w = res.w; else, w = nan(nv, 1); end
if isfield(res, 'excluded'), ex = res.excluded; else, ex = false(nv, 1); end
for k = 1:nv
    e = res.epoch(k);
    fprintf(fid, '%s,%d,%.3f,%s,%.3f,%.3f,%.*f,%.*f,%.4f,%.4f,%d', ts{k}, sol.week(e), sol.tow(e), ss{k}, ...
        res.el(k) * r2d, res.az(k) * r2d, nd, res.v(k), nd, res.sigma(k), res.v(k) / res.sigma(k), w(k), ex(k));
    if hs, fprintf(fid, ',%.3f', res.snr(k)); end
    if ht, fprintf(fid, ',%d,%d', res.type(k), res.freq(k)); end
    if hr, fprintf(fid, ',%s', sr{k}); end
    if hx, fprintf(fid, ',%.5f', res.v_fix(k)); end
    fprintf(fid, '\n');
end
end
