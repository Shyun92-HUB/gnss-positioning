function [t, items] = gui_fit_codes(t, all_items, freq_mode, any_band)
% GUI_FIT_CODES  신호 코드 칸을 주파수 설정(단일/이중)과 측위 방식에 맞춘다.
%
%   [t, items] = gui_fit_codes(t, all_items, freq_mode, any_band)
%   입력: t - 지금 글자 (예 'C1C, C2W'),  all_items - gui_fields 의 items,  freq_mode - 'single' | 'dual'
%         any_band - 단일 주파수에서 첫 코드(L1, E1, B1I, G1)와 다른 대역도 고를 수 있는지.
%                    DGNSS 는 위성 쪽 코드 Bias(TGD)가 차분으로 없어져 어느 대역이든 된다. SPP 는 안 된다 (load_config)
%   출력: items - 고를 수 있는 목록: 단일이면 코드 하나, 이중이면 코드 두 개짜리만
%         t     - 단일: 첫 코드만 (signal_plan 이 실제로 쓰는 코드와 같음). 쓸 수 없는 대역의 코드면 목록의 첫 코드
%                 이중: 코드가 하나면 그 코드로 시작하는 첫 조합, 그런 조합이 없으면 첫 조합
%                 목록에 없는 코드(직접 입력)는 그대로 둔다 (확인할 때 오류로 안내)
two = contains(all_items, ',');
one = all_items(~two);
if strcmp(freq_mode, 'single')
    items = one;
    if ~any_band, items = one(cellfun(@(q) q(2) == all_items{1}(2), one)); end
    t = strtrim(regexprep(t, ',.*$', ''));
    if any(strcmpi(t, one)) && ~any(strcmpi(t, items)), t = items{1}; end
else
    items = all_items(two);
    if ~contains(t, ',')
        t = strtrim(t); k = find(startsWith(items, [upper(t) ',']), 1);
        if isempty(k) && any(strcmpi(t, one)), k = 1; end
        if ~isempty(k) && ~isempty(t), t = items{k}; end
    end
end
end
