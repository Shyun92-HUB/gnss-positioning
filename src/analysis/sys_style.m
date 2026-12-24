function [s, name, color] = sys_style(sat, S)
% SYS_STYLE  위성번호 → 시스템 글자, 이름, 색. 시스템의 색은 어느 그림에서나 같다 (있는 시스템 수와 무관).
%   s - N×1 char,  name·color - 'GEJCR' 순서의 이름(cell)과 색(5×3)
name = {'GPS', 'Galileo', 'QZSS', 'BeiDou', 'GLONASS'};
color = S.series(1:5, :);
c = sat_str(sat);
s = repmat(' ', numel(c), 1);
for k = 1:numel(c), if ~isempty(c{k}), s(k) = c{k}(1); end, end
end
