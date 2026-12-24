function s = cfg_set(s, key, v)
% CFG_SET  점으로 이은 키에 값을 넣는다. 중간 struct 가 없으면 만든다. 예: s = cfg_set(s, 'ekf.dynamics', 'pv')
p = strsplit(key, '.');
if isscalar(p)
    s.(p{1}) = v;
    return;
end
if ~isfield(s, p{1}) || ~isstruct(s.(p{1})), s.(p{1}) = struct(); end
s.(p{1}) = cfg_set(s.(p{1}), strjoin(p(2:end), '.'), v);
end
