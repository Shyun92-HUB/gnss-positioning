function v = cfg_get(s, key)
% CFG_GET  점으로 이은 키의 설정 값. 예: cfg_get(cfg, 'ekf.dynamics'). 없으면 []
p = strsplit(key, '.');
v = s;
for k = 1:numel(p)
    if ~isstruct(v) || ~isfield(v, p{k}), v = []; return; end
    v = v.(p{k});
end
end
