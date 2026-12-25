function v = gui_from_text(type, t, label)
% GUI_FROM_TEXT  화면 글자 → 설정 값. 형식이 틀리면 화면 이름(label)을 넣은 오류를 낸다. type 은 gui_fields 참고
t = strtrim(char(t));
switch type
    case 'file'
        v = split_list(strrep(t, '\', '/'), ';');
    case 'codes'
        v = split_list(upper(t), ',');
        if isempty(v), error('gui:value', '%s: 관측 코드를 넣어 주세요 (예: C1C).', label); end
    case 'xyz'
        if isempty(t), v = []; return; end
        v = str2double(regexp(t, '[,\s]+', 'split'));
        if numel(v) ~= 3 || any(~isfinite(v))
            error('gui:value', '%s: 숫자 세 개를 쉼표로 나눠 넣어 주세요 (X, Y, Z).', label);
        end
        if norm(v) < 6e6      % 지구 반지름보다 훨씬 작음 → 위도·경도·높이를 넣은 경우
            error('gui:value', '%s: 지구 표면 근처의 좌표가 아닙니다. 위도·경도로 넣으려면 먼저 변환 버튼을 눌러 주세요.', label);
        end
    case 'autonum'
        if any(strcmpi(t, {'자동', 'auto'})), v = 'auto'; return; end
        v = str2double(t);
        if ~(isfinite(v) && v >= 0), error('gui:value', '%s: 0 이상의 숫자 또는 "자동" 을 넣어 주세요.', label); end
    otherwise
        v = t;
end
end

function v = split_list(t, sep)
% 하나면 char, 여러 개면 cell (설정 파일의 표기와 같음), 없으면 ''
v = strtrim(strsplit(t, sep));
v = v(~cellfun(@isempty, v));
if isempty(v), v = ''; elseif isscalar(v), v = v{1}; end
end
