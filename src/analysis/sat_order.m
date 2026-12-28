function [u, iu] = sat_order(sat)
% SAT_ORDER  중복을 뺀 위성 번호를 시스템은 G, E, J, C, R 순, 그 안에서는 번호 순으로 놓는다 (위성별 막대, 위성 목록, 사이클 슬립).
%
%   [u, iu] = sat_order(sat)      % sat = u(iu).  위성 번호 자체의 순서는 G, R, E, C, J (sat_id) 라 범례와 다르다
u = unique(sat(:));
[~, g] = ismember(sys_style(u, viz_style()), 'GEJCR');
[~, k] = sortrows([g(:), double(u)]); u = u(k);
[~, iu] = ismember(sat(:), u);
end
