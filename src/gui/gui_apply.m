function user = gui_apply(user, F, w, w0)
% GUI_APPLY  화면에서 바꾼 값만 사용자 설정에 반영한다.
%
%   user = gui_apply(user, F, w, w0)
%   입력: user  - 연 설정 파일의 내용 (jsondecode 그대로, 새 설정이면 빈 struct)
%         F     - gui_fields,  w, w0 - 지금 / 설정을 연 직후의 화면 값:
%                 .val{k} (F(k) 의 값: enum·문자형은 글자, num 은 숫자, flag 는 참/거짓),  .systems (예 'GE')
%   출력: user  - JSON 으로 저장할 설정
% 설계 이유:
%   - 바꾸지 않은 키는 쓰지 않는다 → 설정 파일이 짧게 남고, 화면에 없는 고급 설정과 좌표의 원래 자릿수가 보존된다.
%   - 이동국 기준 좌표를 바꾸면 출처(ref_label)도 지운다. 남겨 두면 새 좌표가 옛 출처로 결과에 기록된다. 기준국 좌표(base_label)도 같다.
%   - 지금 방식에서 보이지 않거나 잠긴 칸의 형식 오류는 넘어간다 (예: 기준국 좌표를 쓰다 말고 SPP 로 바꾼 경우. 고칠 칸이 화면에 없다).
mode = w.val{strcmp({F.key}, 'mode')};
noref = strcmp(w.val{strcmp({F.key}, 'motion')}, 'kinematic') || strcmp(w.val{strcmp({F.key}, 'data.ref_type')}, 'mean');      % 이동국 기준 좌표 칸이 잠겨 있음
for k = 1:numel(F)
    % 새로 켠 시스템의 코드는 화면에 보이는 값을 쓴다 (주파수 설정에 맞춰 바꿔 보여 준 값이 파일·기본값과 다를 수 있음)
    s = F(k).key(end);
    newsys = strcmp(F(k).type, 'codes') && any(w.systems == s) && ~any(w0.systems == s);
    if isequal(w.val{k}, w0.val{k}) && ~newsys, continue; end
    v = w.val{k};
    if strcmp(F(k).type, 'bool')
        v = strcmp(v, 'on');
    elseif ~any(strcmp(F(k).type, {'enum', 'num', 'flag'}))
        try
            v = gui_from_text(F(k).type, v, F(k).label);
        catch e
            hid = ~isempty(F(k).modes) && ~any(strcmp(mode, F(k).modes));
            if ~hid && ~(noref && strcmp(F(k).key, 'data.ref_xyz')), rethrow(e); end
            continue;
        end
    end
    user = cfg_set(user, F(k).key, v);
    if strcmp(F(k).key, 'data.ref_xyz'), user = cfg_set(user, 'data.ref_label', ''); end
    if strcmp(F(k).key, 'data.base_xyz'), user = cfg_set(user, 'data.base_label', ''); end
end
if ~strcmp(w.systems, w0.systems)
    if isempty(w.systems), error('gui:value', '위성 시스템을 하나 이상 골라 주세요.'); end
    user.systems = num2cell(w.systems);
end
end
