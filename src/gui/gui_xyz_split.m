function [p, ok] = gui_xyz_split(form, t)
% GUI_XYZ_SPLIT  "X, Y, Z" 글자 → 좌표 입력 칸 세 개 (gui_xyz_join 의 역변환)
%   출력: p - 1×3 cell 글자. form 은 gui_xyz_join, 각도 표기는 gui_angle_text 참고,  ok - 변환할 수 있는 좌표(또는 빈 값)인지
p = {'', '', ''}; ok = true;
if isempty(strtrim(t)), return; end
q = strtrim(strsplit(t, ','));
n = str2double(q);
ok = numel(n) == 3 && all(isfinite(n)) && norm(n) >= 6e6;
if ok && ~strcmp(form, 'xyz')
    g = ecef2llh(n);
    p = {gui_angle_text(form, g(1) * 180 / pi), gui_angle_text(form, g(2) * 180 / pi), sprintf('%.4f', g(3))};
else
    m = min(3, numel(q)); p(1:m) = q(1:m);
end
end
