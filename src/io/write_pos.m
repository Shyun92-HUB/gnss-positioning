function write_pos(file, sol, cfg, aux)
% WRITE_POS  RTKLIB .pos 호환 형식(위경도, GPST 달력 시각)으로 해를 내보낸다 (선택 출력).
%
%   write_pos(file, sol, cfg, aux)
%   용도: RTKPLOT 등 RTKLIB 도구로 보거나, RTKLIB 결과와 같은 형식으로 나란히 볼 때만.
%         분석의 기본 형식은 *_sol.csv (write_sol_csv) 이다.
%
% 형식 (RTKLIB 2.4.3 outpos, solopt: time=GPST yyyy/mm/dd, pos=llh(deg), sep=' '):
%   GPST  lat(deg) lon(deg) height(m)  Q  ns  sdn sde sdu sdne sdeu sdun  age ratio
%   - Q: 5 = single (이 프로그램의 SPP), 0 인 epoch 는 RTKLIB 처럼 쓰지 않는다.
%   - sdne 등은 RTKLIB 의 "부호 붙인 제곱근": sqvar(c) = sign(c)·√|c|  (공분산 c_ne 의 부호 보존)
%   - ENU 공분산은 해 위치의 국지 좌표계 기준 (RTKLIB 와 같음).
%   - age, ratio 는 SPP 에서 의미가 없어 0.

N = numel(sol.tow);
d = fileparts(file);
if ~isempty(d) && ~isfolder(d), mkdir(d); end
fid = fopen(file, 'w');
if fid < 0, error('write_pos:open', '파일을 열 수 없습니다: %s', file); end
c = onCleanup(@() fclose(fid));

v = find(sol.valid & all(isfinite(sol.x), 2));
ts = gpst_str(sol.week, sol.tow, 'rtklib');
fprintf(fid, '%% program   : GNSS_positioning_algorithm (MATLAB), estimator=%s\n', upper(cfg.estimator));
fo = cellstr(cfg.data.obs);                   % 시간별 파일 목록이면 줄마다 하나
for k = 1:numel(fo)
    [~, nf, ne] = fileparts(fo{k});
    fprintf(fid, '%% inp file  : %s\n', [nf ne]);
end
[~, nf, ne] = fileparts(cfg.data.nav);
fprintf(fid, '%% inp file  : %s\n', [nf ne]);
if N > 0
    fprintf(fid, '%% obs start : %s GPST (week%04d %8.1fs)\n', ts{1}, sol.week(1), sol.tow(1));
    fprintf(fid, '%% obs end   : %s GPST (week%04d %8.1fs)\n', ts{end}, sol.week(end), sol.tow(end));
end
fprintf(fid, '%% pos mode  : Single\n');
fprintf(fid, '%% freqs     : L1\n');
fprintf(fid, '%% elev mask : %.1f deg\n', cfg.elev_mask_deg);
fprintf(fid, '%% ionos opt : %s\n', ternary(strcmpi(cfg.iono, 'klobuchar'), 'Broadcast', 'OFF'));
fprintf(fid, '%% tropo opt : %s\n', ternary(strcmpi(cfg.trop, 'saastamoinen'), 'Saastamoinen', 'OFF'));
fprintf(fid, '%% ephemeris : Broadcast\n');
fprintf(fid, '%% navi sys  : GPS\n');
fprintf(fid, '%% ref pos   : %s\n', ref_text(cfg, aux, sol));
fprintf(fid, '%%\n');
fprintf(fid, '%% (lat/lon/height=WGS84/ellipsoidal,Q=1:fix,2:float,3:sbas,4:dgps,5:single,6:ppp,ns=# of satellites)\n');
fprintf(fid, '%%  GPST                  latitude(deg) longitude(deg)  height(m)   Q  ns   sdn(m)   sde(m)   sdu(m)  sdne(m)  sdeu(m)  sdun(m) age(s)  ratio\n');

for k = v'
    llh = ecef2llh(sol.x(k, :));
    R = rot_ecef2enu(llh(1), llh(2));
    P = R * reshape(sol.Pxyz(k, :, :), 3, 3) * R';          % [e n u]
    fprintf(fid, '%s %14.9f %14.9f %10.4f %3d %3d %8.4f %8.4f %8.4f %8.4f %8.4f %8.4f %6.2f %6.1f\n', ...
        ts{k}, llh(1) * 180 / pi, llh(2) * 180 / pi, llh(3), sol.q(k), sol.ns(k), ...
        sqrt(P(2, 2)), sqrt(P(1, 1)), sqrt(P(3, 3)), sqvar(P(1, 2)), sqvar(P(1, 3)), sqvar(P(2, 3)), 0, 0);
end
end

function s = sqvar(c)
s = sign(c) * sqrt(abs(c));
end

function s = ternary(t, a, b)
if t, s = a; else, s = b; end
end

function s = ref_text(cfg, aux, sol)
if nargin < 2 || isempty(aux)
    s = 'none'; return;
end
[ref, src] = get_reference(cfg, aux.obs, sol);
s = sprintf('%.4f %.4f %.4f (%s)', ref, src);
end
