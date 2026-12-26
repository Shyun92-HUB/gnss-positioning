function t = gui_to_text(type, v)
% GUI_TO_TEXT  설정 값 → 화면 글자 (gui_from_text 의 역변환). type 은 gui_fields 참고
switch type
    case 'file',  t = strjoin(reshape(cellstr(v), 1, []), '; ');
    case 'codes', t = strjoin(reshape(cellstr(v), 1, []), ', ');
    case 'xyz'
        if isempty(v), t = ''; else, t = sprintf('%.4f, %.4f, %.4f', v); end
    case 'autonum'
        if isnumeric(v), t = sprintf('%g', v); else, t = '자동'; end
    otherwise,    t = char(v);
end
end
