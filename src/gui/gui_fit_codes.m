function [t, items] = gui_fit_codes(t, all_items, freq_mode)
% GUI_FIT_CODES  신호 코드 칸을 주파수 설정(단일/이중)에 맞춘다.
%
%   [t, items] = gui_fit_codes(t, all_items, freq_mode)
%   입력: t - 지금 글자 (예 'C1C, C2W'),  all_items - gui_fields 의 items,  freq_mode - 'single' | 'dual'
%   출력: items - 고를 수 있는 목록: 단일이면 코드 하나, 이중이면 코드 두 개짜리만
%         t     - 단일: 첫 코드만 (signal_plan 이 실제로 쓰는 코드와 같음)
%                 이중: 코드가 하나면 그 코드로 시작하는 첫 조합. 목록에 없으면 그대로 둔다 (확인할 때 오류로 안내)
two = contains(all_items, ',');
if strcmp(freq_mode, 'single')
    items = all_items(~two);
    t = strtrim(regexprep(t, ',.*$', ''));
else
    items = all_items(two);
    if ~contains(t, ',')
        k = find(startsWith(items, [upper(strtrim(t)) ',']), 1);
        if ~isempty(k) && ~isempty(strtrim(t)), t = items{k}; end
    end
end
end
