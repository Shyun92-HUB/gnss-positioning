function [s, k] = sys_order(s)
% SYS_ORDER  시스템 글자를 화면에 보이는 순서 G, E, J, C, R 로 놓는다 (설정 창의 체크 상자, 범례와 같은 순서).
%
%   [s, k] = sys_order(s)      % s: 'GCE' 또는 {'G', 'C', 'E'} → 'GEC',  k: 원래 자리 (s = s0(k))
% 보이는 순서만 정한다. 설정의 systems 는 첫 시스템이 수신기 시계의 기준이라 바꾸지 않는다.
s = [cellstr(reshape(s, 1, [])), {''}]; s = [s{:}];
[~, g] = ismember(s, 'GEJCR'); [~, k] = sort(g); s = s(k);
end
