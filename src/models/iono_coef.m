function [a, b] = iono_coef(nav, ep)
% IONO_COEF  epoch 에 쓸 Klobuchar 계수. 방송궤도력 파일이 여러 날이면 그날 파일의 계수, 없으면 가장 가까운 날의 것.
%   [a, b] = iono_coef(nav, ep)       % nav: read_rinex_nav,  ep: week, tow
a = nav.ion_alpha; b = nav.ion_beta;
if ~isfield(nav, 'ion_tab') || size(nav.ion_tab, 1) < 2, return; end
d = floor(((ep.week - nav.ion_day(:, 1)) * 604800 + ep.tow - nav.ion_day(:, 2)) / 86400);      % 파일의 날에서 며칠 떨어졌는지
[~, i] = min(abs(d)); a = nav.ion_tab(i, 1:4); b = nav.ion_tab(i, 5:8);
end
