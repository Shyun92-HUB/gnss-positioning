function [t, p] = gui_xyz_join(form, p)
% GUI_XYZ_JOIN  좌표 입력 칸 세 개 → "X, Y, Z" 글자 (ECEF [m], 설정에 저장하는 형식)
%   form - 'xyz' (X, Y, Z [m]) | 'llh' (위도 [°], 경도 [°], 타원체고 [m]) | 'dms' (위도·경도를 도분초로)
%   입력 p - 1×3 cell 글자.  출력 p - 각도를 form 의 표기로 다듬은 글자 (도와 도분초는 어느 쪽에 넣어도 읽는다)
%   모두 비면 ''. 덜 채웠거나 숫자가 아닌 칸이 있으면 그대로 이어 둔다 (실행·저장할 때 gui_from_text 가 오류로 안내)
p = strtrim(p);
if all(cellfun(@isempty, p)), t = ''; return; end
if strcmp(form, 'xyz') || any(cellfun(@isempty, p)), t = strjoin(p, ', '); return; end
g = [gui_angle_parse(p{1}), gui_angle_parse(p{2}), str2double(p{3})];
if ~isfinite(g(3)), error('gui:value', '타원체고는 숫자(m)로 넣어 주세요: %s', p{3}); end
if abs(g(1)) > 90 || g(2) < -180 || g(2) > 360
    error('gui:value', '위도는 −90~90°, 경도는 −180~360° 여야 합니다.');
end
for k = 1:2
    if strcmp(form, 'dms') || ~isfinite(str2double(p{k})), p{k} = gui_angle_text(form, g(k)); end
end
t = sprintf('%.4f, %.4f, %.4f', llh2ecef([g(1:2) * pi / 180, g(3)]));
end
