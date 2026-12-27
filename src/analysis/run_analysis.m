function out = run_analysis(cfg_files, opts)
% RUN_ANALYSIS  저장된 결과(CSV)를 읽어 분석 그림·통계표를 만든다 (측위를 다시 돌리지 않음).
%
%   out = run_analysis({'config/sejn_spp_lsq.json', 'config/sejn_spp_ekf.json'})
%   out = run_analysis(cfg_files, opts)
%   opts.rtklib_pos - RTKLIB .pos 경로 (기본: 첫 설정의 data.rtklib_pos, 파일이 있을 때만 사용)
%   opts.fig_dir    - 그림 폴더 (기본: 첫 설정의 output.figures)
%   opts.tag        - 파일 이름 접두어 (기본: 첫 설정의 관측소 이름 소문자, 예 'sejn')
%
% 입력 결과: results/<name>_sol.csv, _meta.json (없으면 main_run 으로 먼저 생성)
% 출력 (fig_dir):
%   <tag>_enu_timeseries.png   ENU 오차, 위성 수, DOP 시계열 (RTKLIB 있으면 겹침)
%   <tag>_error_hist.png       E/N/U 히스토그램 + RMS/95%
%   <tag>_horiz_scatter.png    수평 산점도 + 추정/실제 95% 오차타원
%   <tag>_consistency.png      NEES·NIS 시계열 + χ² 경계
%   <tag>_rtklib_diff.png      내 해 − RTKLIB (RTKLIB 있을 때)
%   <tag>_stats.csv            방식 × 성분 통계표 (사이트 표용)
% 이동국 기준 좌표: 첫 결과의 meta.json 의 reference (출처를 그림 제목에 표시).

if nargin < 2, opts = struct(); end
root = setup_paths();
cfg0 = load_config(cfg_files{1}, root);
fig_dir = getopt(opts, 'fig_dir', abs_path(root, cfg0.output.figures));
if ~isfolder(fig_dir), mkdir(fig_dir); end
S = viz_style();

sets = struct('name', {}, 'sol', {}, 'color', {}, 'kind', {});
for k = 1:numel(cfg_files)
    cfg = load_config(cfg_files{k}, root);
    base = fullfile(abs_path(root, cfg.output.dir), cfg.output.name);
    if ~isfile([base '_sol.csv']) || ~isfile([base '_meta.json'])
        fprintf('[run_analysis] %s 결과가 없어 먼저 실행합니다.\n', cfg_files{k});
        main_run(cfg_files{k});
    end
    meta = jsondecode(fileread([base '_meta.json'], 'Encoding', 'UTF-8'));
    if k == 1, meta0 = meta; end
    sets(k).name = set_label(cfg);
    sets(k).sol = read_sol_csv([base '_sol.csv']);
    sets(k).color = S.series(k, :);
    sets(k).kind = lower(cfg.estimator);
end
ref = meta0.reference.xyz_m(:)';
src = meta0.reference.source;
if strcmp(src, 'first_position'), error('run_analysis:kinematic', '이동 측위 결과는 이동국 기준 좌표가 없어 정확도 분석을 할 수 없습니다: %s', cfg_files{1}); end
if strcmp(src, 'rinex_header_approx'), ref_note = 'RINEX 헤더 근사좌표 (임시, 정밀좌표 아님)';
elseif strcmp(src, 'solution_mean'), ref_note = '측위해의 평균 좌표 (흩어짐만 보임)';
elseif strcmp(src, 'config'), ref_note = '설정 ref_xyz';
else, ref_note = src; end
marker = meta0.inputs.obs.marker;
tag = getopt(opts, 'tag', lower(marker));
sol1 = sets(1).sol;
info.w0 = sol1.week(1);
info.tow0 = floor(sol1.tow(1) / 86400) * 86400;
day = gpst_str(info.w0, info.tow0, 'iso'); day = day{1}(1:10);
nd = 1; for k = 1:numel(sets), q = sets(k).sol; nd = max(nd, ceil((time_diff(q.week(end), q.tow(end), info.w0, info.tow0) + 1) / 86400)); end
if nd > 1                                  % 여러 날: 가로축을 마지막 날까지 (time_axis)
    d = arrayfun(@(q) date_text([info.w0 info.tow0], q * 86400), 0:nd, 'UniformOutput', false);
    info.tlim = [0 24 * nd]; info.days = cellfun(@(q) q(6:10), d, 'UniformOutput', false);
    day = sprintf('%s ~ %s', day, d{nd}(6:10));
end
info.title = sprintf('%s %s · GPS L1 C/A SPP', marker, day);
info.ref_note = ref_note;
info.xlabel = sprintf('GPST 시각 [h] (%s)', day);

% RTKLIB
rt_file = getopt(opts, 'rtklib_pos', abs_path(root, cfg0.data.rtklib_pos));
have_rt = ~isempty(rt_file) && isfile(rt_file);
mine = sets;
if have_rt
    rt = read_rtklib_pos(rt_file);
    k = numel(sets) + 1;
    sets(k).name = 'RTKLIB'; sets(k).sol = rt; sets(k).color = S.series(min(k, 8), :); sets(k).kind = 'rtklib';
    sets(k).sol.ns = double(rt.ns);
end

f = @(n) fullfile(fig_dir, sprintf('%s_%s', tag, n));
out.files = {};
plot_enu_timeseries(sets, ref, info, f('enu_timeseries.png')); out.files{end + 1} = f('enu_timeseries.png');
T = plot_error_hist(sets, ref, info, f('error_hist.png'));       out.files{end + 1} = f('error_hist.png');
out.ellipse = plot_horiz_scatter(sets, ref, info, f('horiz_scatter.png')); out.files{end + 1} = f('horiz_scatter.png');
out.consistency = plot_consistency(mine, ref, info, f('consistency.png'));  out.files{end + 1} = f('consistency.png');
if have_rt
    for s = 1:numel(mine)
        out.rtklib(s) = compare_rtklib(mine(s).sol, rt, ref);
    end
    % 구현 검증 그림은 같은 알고리즘(LSQ)만: EKF − RTKLIB 은 필터 효과라 수 m 이고 축을 가린다
    il = find(strcmp({mine.kind}, 'lsq'));
    if ~isempty(il)
        plot_rtklib_diff(out.rtklib(il), mine(il), info, f('rtklib_diff.png')); out.files{end + 1} = f('rtklib_diff.png');
    end
else
    out.rtklib = [];
    fprintf('[run_analysis] RTKLIB 결과 없음 (%s) → RTKLIB 비교 생략\n', rt_file);
end

% 통계표 CSV
out.stats = T;
fs = f('stats.csv');
fid = fopen(fs, 'w');
fprintf(fid, 'set,comp,n,mean_m,std_m,rms_m,p95_m,max_m,reference\n');
for i = 1:size(T, 1)
    fprintf(fid, '"%s",%s,%d,%.4f,%.4f,%.4f,%.4f,%.4f,%s\n', T{i, :}, src);
end
fclose(fid);
out.files{end + 1} = fs;
out.sets = sets; out.ref = ref; out.info = info;
end

% ------------------------------------------------------------------------
function s = set_label(cfg)
if strcmpi(cfg.estimator, 'lsq')
    s = 'LSQ';
else
    s = sprintf('EKF (%s, %s)', cfg.ekf.dynamics, cfg.ekf.clock_model);
end
end

function v = getopt(o, f, d)
if isfield(o, f), v = o.(f); else, v = d; end
end

function p = abs_path(root, p)
if ~isempty(p) && isempty(regexp(p, '^([A-Za-z]:[\\/]|[\\/])', 'once'))
    p = fullfile(root, p);
end
end
