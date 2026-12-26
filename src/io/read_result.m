function R = read_result(file, root)
% READ_RESULT  저장한 결과(<이름>_sol.csv, _res.csv, _meta.json)를 한 묶음으로 읽는다. 측위를 다시 하지 않고 그래프를 볼 때 쓴다.
%
%   R = read_result(file, root)      % file: 셋 중 아무 파일이나
%   출력: R.sol, .res, .meta, .cfg (실행 때의 설정), .files, .name
% 세 파일이 같은 실행의 것인지 유효 epoch 수와 잔차 수·RMS 로 확인한다. 출력 파일을 골라 저장하면 예전 실행의
% 파일이 같은 이름으로 남아 섞일 수 있기 때문이다. _obs.csv 는 없어도 되고, 있으면 res.obs_tab 로 읽는다.
base = regexprep(file, '_(sol\.csv|res\.csv|obs\.csv|meta\.json)$', '');
if strcmp(base, file), error('read_result:name', '_sol.csv, _res.csv, _meta.json 중 하나를 골라 주세요: %s', file); end
f = struct('sol_csv', [base '_sol.csv'], 'res_csv', [base '_res.csv'], 'meta_json', [base '_meta.json']);
p = struct2cell(f); miss = p(~cellfun(@isfile, p));
if ~isempty(miss)
    error('read_result:missing', '결과를 불러오려면 세 파일이 모두 있어야 합니다. 없는 파일:\n%s', strjoin(miss, newline));
end
m = jsondecode(fileread(f.meta_json, 'Encoding', 'UTF-8'));
sol = read_sol_csv(f.sol_csv);
res = read_res_csv(f.res_csv, sol);
if any(strcmpi(m.config.mode, {'rtk', 'ppp'})) && (~isfield(res, 'type') || (strcmpi(m.config.mode, 'rtk') && ~isfield(sol, 'ratio')))
    error('read_result:old', '예전 버전이 저장한 %s 결과라 코드·위상 구분과 미지정수 정보가 없습니다. 다시 실행해 저장하면 불러올 수 있습니다: %s', upper(m.config.mode), base);
end
s = m.summary; u = ~res.excluded;
if numel(sol.tow) ~= s.n_epoch || sum(sol.valid) ~= s.n_valid || sum(u) ~= s.n_residuals || ...
        (isfield(s, 'ar') && s.ar.n_fix ~= sum(sol.valid & sol.q == 1)) || (any(u) && abs(sqrt(mean(res.v(u) .^ 2)) - s.residual_rms_m) > 1e-3)
    error('read_result:mixed', '세 파일이 서로 다른 실행의 결과입니다. 세 파일을 모두 켜고 다시 실행해 주세요: %s', base);
end
q = [base '_obs.csv'];
if isfield(s, 'n_obs') && isfile(q)
    z = read_obs_csv(q, sol);
    if ~isempty(z), res.obs_tab = z; f.obs_csv = q; end
    if ~isempty(z) && numel(z.snr) ~= s.n_obs, error('read_result:mixed', '_obs.csv 가 다른 실행의 결과입니다. 다시 실행해 주세요: %s', base); end
end
if ~isfield(s, 'n_invalid'), m.summary.n_invalid = s.n_epoch - s.n_valid; end      % 예전 버전이 저장한 파일에 없는 항목
if ~isfield(s, 'invalid_text'), m.summary.invalid_text = ''; end
if ~isfield(s, 'fde')
    q = 'none'; if any(~u), q = '방법 기록 없음'; end
    m.summary.fde = struct('method', q, 'n_epoch', numel(unique(res.epoch(~u))), 'n_excluded', sum(~u), 'text', '');
end
m.summary.enu_error_m = null_to_nan(s.enu_error_m);
if isfield(s, 'enu_error_after_1h_m'), m.summary.enu_error_after_1h_m = null_to_nan(s.enu_error_after_1h_m); end
if isfield(s, 'ar'), m.summary.ar.enu_error_fix_m = null_to_nan(s.ar.enu_error_fix_m); end
m.reference.xyz_m = reshape(m.reference.xyz_m, 1, 3);
[~, name] = fileparts(base);
R = struct('sol', sol, 'res', res, 'cfg', m.config, 'meta', m, 'files', f, 'name', name);
R.cfg.root = root;
end

function E = null_to_nan(E)        % 통계의 JSON null (유효한 해 없음) → NaN
c = fieldnames(E);
for k = 1:numel(c)
    if ~isstruct(E.(c{k})), continue; end          % 표본 수 등
    q = fieldnames(E.(c{k}));
    for j = 1:numel(q), if isempty(E.(c{k}).(q{j})), E.(c{k}).(q{j}) = NaN; end, end
end
end
