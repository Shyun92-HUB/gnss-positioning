function [files, meta] = write_outputs(sol, res, aux, cfg, run_time_s)
% WRITE_OUTPUTS  설정(cfg.output)에 따라 결과 파일을 저장하고 실행 메타데이터를 만든다.
%
%   [files, meta] = write_outputs(sol, res, aux, cfg, run_time_s)
%   파일 (<dir>/<name>_*):
%     _sol.csv   epoch 별 해 (기본 분석 형식)            write_sol_csv
%     _res.csv   위성별 사후 잔차 (long 형식)              write_res_csv
%     _obs.csv   관측 상태 (SNR, 사이클 슬립): RTK 이동국·기준국, PPP 이동국, DGNSS 기준국 (output.res_csv 와 함께)  write_obs_csv
%     _meta.json 설정·입력·기준좌표·요약 통계 (재현성)     jsonencode
%     .pos       RTKLIB 호환 (선택, output.rtklib_pos)     write_pos
% 설계 이유: 결과 숫자(CSV)와 "그 숫자를 어떤 조건에서 얻었는가"(JSON)를 함께 남겨,
%   사이트에 올린 표·그림을 나중에 같은 조건으로 다시 만들 수 있게 한다.

o = cfg.output;
name = o.name;
if isempty(name)
    name = sprintf('%s_%s', lower(cfg.mode), lower(cfg.estimator));
end
outdir = o.dir;
if isempty(regexp(outdir, '^([A-Za-z]:[\\/]|[\\/])', 'once'))
    outdir = fullfile(cfg.root, outdir);
end
base = fullfile(outdir, name);
files = struct();
if o.sol_csv,    files.sol_csv = [base '_sol.csv'];   write_sol_csv(files.sol_csv, sol); end
if o.res_csv,    files.res_csv = [base '_res.csv'];   write_res_csv(files.res_csv, res, sol); end
if o.res_csv && isfield(res, 'obs_tab'), files.obs_csv = [base '_obs.csv']; write_obs_csv(files.obs_csv, res.obs_tab, sol); end
if o.rtklib_pos, files.pos = [base '.pos'];           write_pos(files.pos, sol, cfg, aux); end

meta = build_meta(sol, res, aux, cfg, run_time_s, files);
if o.meta_json
    files.meta_json = [base '_meta.json'];
    meta.files = rel_files(files, cfg.root);
    fid = fopen(files.meta_json, 'w');
    if fid < 0, error('write_outputs:open', '파일을 열 수 없습니다: %s', files.meta_json); end
    fwrite(fid, unicode2native(jsonencode(meta, 'PrettyPrint', true), 'UTF-8'));
    fclose(fid);
end
end

% ------------------------------------------------------------------------
function meta = build_meta(sol, res, aux, cfg, run_time_s, files)
meta.program = struct('name', 'GNSS_positioning_algorithm', 'language', 'MATLAB', ...
    'matlab_version', version, 'created_local', char(datetime('now', 'Format', 'yyyy-MM-dd''T''HH:mm:ss')));
c = rmfield(cfg, 'root');
meta.config = c;

h = aux.obs.header;
meta.inputs.obs = struct('file', {cfg.data.obs},'rinex_version', getf(h, 'version'), ...
    'marker', getf(h, 'marker'), 'receiver', getf(h, 'rec_type'), 'antenna', getf(h, 'ant_type'), ...
    'approx_xyz_m', getf(h, 'approx_xyz'), 'interval_s', getf(h, 'interval'), 'n_epoch', numel(sol.tow));
meta.inputs.nav = struct('file', {cfg.data.nav}, 'n_eph_gps', numel(aux.nav.eph.sat));

if any(strcmpi(cfg.mode, {'dgnss', 'rtk'})), meta.base = base_info(sol, aux.base, cfg); end

meta.notes = aux.avail.note;                    % 설정대로 처리하지 못한 것의 알림 (SNR 이 없는 신호의 마스크)

[ref, src] = get_reference(cfg, aux.obs, sol);
meta.reference = struct('xyz_m', ref, 'source', src);

S = interval_summary(struct(), sol, cfg);         % epoch 수, 위성 수, DOP, 고정률, 이상치 제거, PPP 추정값. GUI 의 분석 구간도 같은 함수로 계산한다
S.signal = struct('label', aux.sp.label, 'freq_mode', aux.sp.mode, 'codes', {aux.sp.codes}, ...
    'frac_ge4', aux.avail.frac_ge4, 'frac_ge5', aux.avail.frac_ge5, 'mean_used', aux.avail.mean_used, ...
    'sufficient', aux.avail.ok);
v = sol.valid;
[enu, ~, nees] = enu_errors(sol, ref);
if strcmpi(cfg.motion, 'kinematic'), enu(:) = NaN; nees(:) = NaN; end      % 이동 측위: 정답이 없어 정확도를 계산하지 않는다 (NaN)
S.enu_error_m = error_stats(enu);
if isfield(S, 'ar'), S.ar.enu_error_fix_m = error_stats(enu(fix_split(sol), :)); end      % RTK: 고정해만의 오차
if strcmpi(cfg.mode, 'ppp') && ~any(strcmp(src, {'solution_mean', 'first_position', 'rinex_header_approx'}))      % 수렴 시간: 입력한 이동국 기준 좌표가 있을 때만
    [q, t] = converge_time(sol, ref); S.ppp = struct('conv_10cm_h', q(1), 'conv_5cm_h', q(2), 'text', t);
end
S.enu_error_note = sprintf('reference = %s', src);
S.nees_pos_mean = mean(nees, 'omitnan');
if strcmpi(cfg.estimator, 'ekf')
    k = isfinite(sol.nis);
    S.nis_per_dof = sum(sol.nis(k)) / sum(sol.nis_dof(k));
    S.n_reinit = sum(sol.reinit);
    S.n_gated = sum(sol.nrej);
else
    k = v & isfinite(sol.ssr) & sol.dof > 0;
    S.ssr_per_dof = sum(sol.ssr(k)) / sum(sol.dof(k));
end
if isfield(res, 'excluded'), used = ~res.excluded; else, used = true(size(res.v)); end
S.residual_rms_m = sqrt(mean(res.v(used).^2));      % FDE 로 뺀 위성의 잔차는 제외
S.n_residuals = sum(used);
if isfield(res, 'obs_tab'), S.n_obs = numel(res.obs_tab.snr); end      % 불러올 때 _obs.csv 가 같은 실행의 것인지 확인
S.run_time_s = run_time_s;
meta.summary = S;
end

function B = base_info(sol, base, cfg)
% DGNSS·RTK 기준국: 파일, 좌표, 기선 길이(유효 해와의 거리의 중앙값), 실제로 적용된 전리층 보정
%   기준국 좌표의 오차는 이동국 위치에 그대로 더해진다. 다른 관측소의 좌표를 넣은 실수를 찾기 위해
%   관측 파일 헤더의 근사 좌표와 견주고, 100 m 넘게 다르면 note 를 남긴다 (base_xyz_check).
h = base.obs.header;
B = struct('file', {cfg.data.base_obs}, 'marker', getf(h, 'marker'), 'receiver', getf(h, 'rec_type'), 'antenna', getf(h, 'ant_type'), ...
    'xyz_m', base.xyz, 'label', cfg.data.base_label, 'approx_offset_m', NaN, 'baseline_m', NaN, 'iono', '', 'note', '');
d = vecnorm(sol.x(sol.valid, :) - base.xyz, 2, 2);
if ~isempty(d), B.baseline_m = median(d); end
d0 = cfg.dgnss.iono_auto_km * 1e3;
if strcmpi(cfg.mode, 'rtk')                     % 전리층 상태를 추정한 epoch 의 비율 (rtk.iono)
    B.iono = iono_text(sol);
elseif strcmpi(cfg.freq_mode, 'dual'),          B.iono = '무전리층 조합으로 소거';
elseif strcmpi(cfg.dgnss.iono, 'klobuchar'),    B.iono = 'Klobuchar 보정';
elseif strcmpi(cfg.dgnss.iono, 'none'),         B.iono = '보정 안 함';
elseif isempty(d),                              B.iono = '자동';
elseif all(d >= d0),                            B.iono = 'Klobuchar 보정 (자동)';
elseif all(d < d0),                             B.iono = '보정 안 함 (자동)';
else,                                           B.iono = sprintf('Klobuchar 보정 (자동, epoch 의 %.0f%%)', 100 * mean(d >= d0));
end
[B.approx_offset_m, B.note] = base_xyz_check(base.xyz, getf(h, 'approx_xyz'));
if mean(strcmp(sol.stat, 'no_base')) > 0.5
    B.note = strtrim(sprintf('%s 주의: 기준국 관측이 이동국과 같은 시각에 거의 없습니다. 두 파일의 날짜와 시간을 확인해 주세요.', B.note));
end
end

function v = getf(s, f)
if isfield(s, f), v = s.(f); else, v = []; end
end

function r = rel_files(files, root)
r = struct();
fn = fieldnames(files);
for k = 1:numel(fn)
    p = files.(fn{k});
    if startsWith(p, root), p = strrep(p(numel(root) + 2:end), '\', '/'); end
    r.(fn{k}) = p;
end
end
