function b = osb_at(pp, week, tow)
% OSB_AT  그 시각에 쓸 위성 코드 Bias (MAXSAT×nf) [m].
%   b = osb_at(pp, week, tow)      % pp: ppp_products (osb, osb_t0)
% 파일이 여러 날이면 이미 시작한 것 중 가장 늦게 시작한 파일의 값, 모두 뒤에 시작하면 가장 먼저 시작하는 파일의 값을 쓴다.
b = pp.osb; if size(b, 3) < 2, return; end
d = (week - pp.osb_t0(:, 1)) * 604800 + tow - pp.osb_t0(:, 2);
d(d < 0) = 1e12 - d(d < 0);
[~, i] = min(d); b = b(:, :, i);
end
