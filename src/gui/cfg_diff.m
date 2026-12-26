function T = cfg_diff(a, b, d, F)
% CFG_DIFF  두 결과의 설정에서 값이 다른 항목만 고른다 (옵션을 바꿔 가며 처리한 결과를 비교할 때).
%
%   T = cfg_diff(a, b, d, F)
%   입력: a, b - 설정 (load_config 의 cfg, 또는 _meta.json 의 config),  d - 기본 설정 (load_config('')),  F - gui_fields
%   출력: T - n×3 cell: 이름, a 의 값, b 의 값 (화면 글자).  화면에 있는 항목이 먼저, 나머지는 설정 키 그대로
% 비교하지 않는 것: 결과에 영향이 없는 output, plot, 이동국 기준 좌표(화면의 값 하나를 A 와 B 에 함께 쓴다),
%   그리고 두 결과가 함께 쓰지 않는 묶음 (예: SPP 와 RTK 를 비교할 때 rtk.*, 쓰지 않는 위성 시스템의 신호).
% 예전 결과에는 나중에 생긴 설정이 없다. 상대가 기본값이면 같은 것으로 보고, 아니면 '기록 없음' 으로 적는다.
ka = leaves(a, ''); kb = leaves(b, '');
k = unique([{F.key}, ka, kb], 'stable');
skip = startsWith(k, {'output.', 'plot.', 'data.ref_', 'data.rtklib_pos', 'data.base_label', 'root'});
k = k(~skip);
sa = parts(a); sb = parts(b);
T = cell(0, 3);
for i = 1:numel(k)
    p = strsplit(k{i}, '.');
    if any(strcmp(k{i}, {'data.sp3', 'data.clk', 'data.bia'})) && ~(any(strcmp(sa, 'ppp')) && any(strcmp(sb, 'ppp'))), continue; end
    if startsWith(k{i}, {'rtk.slip_', 'rtk.max_out_s'}), p{1} = 'slip'; end         % RTK 와 PPP 가 함께 쓰는 묶음
    if any(strcmp(p{1}, {'slip', 'spp', 'dgnss', 'rtk', 'ppp', 'lsq', 'ekf'})) && numel(p) > 1 && ~(any(strcmp(sa, p{1})) && any(strcmp(sb, p{1}))), continue; end
    if strcmp(p{1}, 'signals') && ~(any(sys(a) == p{2}) && any(sys(b) == p{2})), continue; end
    if strcmp(k{i}, 'snr_mask2_dbhz') && ~any(strcmpi({a.freq_mode, b.freq_mode}, 'dual')), continue; end
    va = get(a, k{i}); vb = get(b, k{i}); v0 = get(d, k{i});
    if ischar(va) && ischar(vb) && strcmp(va, vb), continue; end
    if isequal(va, []) || isequal(vb, [])                  % 한쪽에만 있는 키
        q = va; if isequal(va, []), q = vb; end
        if strcmp(q, v0), continue; end
    end
    f = F(strcmp({F.key}, k{i}));
    nm = k{i}; if ~isempty(f), nm = f.label; end
    if strcmp(p{1}, 'signals'), nm = [nm ' 신호']; elseif strcmp(k{i}, 'systems'), nm = '위성 시스템'; end %#ok<AGROW>
    T(end + 1, :) = {nm, show(a, k{i}, f, va), show(b, k{i}, f, vb)}; %#ok<AGROW>
end
end

function k = leaves(s, pre)
k = {}; n = fieldnames(s)';
for i = 1:numel(n)
    v = s.(n{i});
    if isstruct(v) && isscalar(v), k = [k, leaves(v, [pre n{i} '.'])]; else, k{end + 1} = [pre n{i}]; end %#ok<AGROW>
end
end

function p = parts(c)              % 이 설정이 실제로 쓰는 묶음
m = lower(char(c.mode)); p = {m};
if any(strcmp(m, {'rtk', 'ppp'})) || strcmpi(c.estimator, 'ekf'), p{end + 1} = 'ekf'; else, p{end + 1} = 'lsq'; end
if any(strcmp(m, {'rtk', 'ppp'})), p{end + 1} = 'slip'; end
end

function s = sys(c)
s = sort([char(join(string(reshape(cellstr(c.systems), 1, [])), ''))]);
end

function t = get(s, key)           % 비교용 글자. JSON 을 거치며 바뀌는 모양(행·열, 글자·cell)을 맞춘다. 키가 없으면 []
p = strsplit(key, '.');
for i = 1:numel(p)
    if ~isstruct(s) || ~isfield(s, p{i}), t = []; return; end
    s = s.(p{i});
end
if strcmp(key, 'systems'), t = sort(char(join(string(reshape(cellstr(s), 1, [])), ''))); return; end
if ischar(s) || isstring(s), s = cellstr(s); end
if isempty(s) || (iscell(s) && all(cellfun(@isempty, s))), t = '""'; return; end
if islogical(s), s = double(s); end
if isscalar(s) && isnumeric(s), t = sprintf('%.12g', s); return; end
t = jsonencode(reshape(s, 1, []));
end

function t = show(c, key, f, v)    % 화면 글자
if isequal(v, []), t = '기록 없음'; return; end
if strcmp(v, '""'), t = '(없음)'; return; end
x = cfg_get(c, key);
if strcmp(key, 'systems')
    nm = struct('G', 'GPS', 'R', 'GLONASS', 'E', 'Galileo', 'C', 'BeiDou', 'J', 'QZSS'); q = arrayfun(@(s) nm.(s), v, 'UniformOutput', false); t = strjoin(q, ' + '); return;
end
if startsWith(key, 'data.') && ~isnumeric(x)               % 파일: 폴더를 뺀 이름
    [~, n, e] = cellfun(@fileparts, reshape(cellstr(x), 1, []), 'UniformOutput', false); t = strjoin(strcat(n, e), ', '); return;
end
if ~isempty(f) && any(strcmp(f.type, {'enum', 'bool'}))
    if strcmp(f.type, 'bool'), o = {'off', 'on'}; x = o{1 + logical(x)}; end
    m = strcmpi(f.vals, char(x)); if any(m), t = f.items{find(m, 1)}; return; end
end
if ~isempty(f) && any(strcmp(f.type, {'xyz', 'autonum', 'codes'})), t = gui_to_text(f.type, x); return; end
if islogical(x), o = {'사용 안 함', '사용'}; t = strjoin(o(1 + reshape(x, 1, [])), ', '); return; end
if isnumeric(x), t = strjoin(compose('%g', reshape(x, 1, [])), ', '); return; end
if iscellstr(x) || ischar(x), t = strjoin(reshape(cellstr(x), 1, []), ', '); return; end
t = v;
end
