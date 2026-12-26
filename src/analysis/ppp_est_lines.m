function L = ppp_est_lines(sol, cfg, sys)
% PPP_EST_LINES  PPP 가 위치와 함께 추정한 상태의 요약 문구 (cell 행): 천정 대류권 지연, 수신기 시계, 시스템 간 Bias, 미지정수.
%
%   L = ppp_est_lines(sol, cfg, sys)      % sol: run_ppp 의 해, sys: 사용 시스템 (첫째가 시계의 기준).  값의 계산은 ppp_est
% Bias 는 두 가지다. 섞이지 않게 함께 적는다.
%   위성 코드 Bias  : 위성·신호마다 다른 값. Bias product (data.bia) 로 보정하고 추정하지 않는다.
%   시스템 간 Bias  : 수신기의 시스템별 지연 차와 위성 시계 기준의 차. 수신기마다 달라 product 로 알 수 없어 상태로 추정한다.
C = gnss_const(); [~, nm] = sys_style([], viz_style());
name = @(s) nm{'GEJCR' == s};
e = ppp_est(sol); w = ''; if e.skip, w = ', 처음 1시간 제외'; end
L = {sprintf('위치와 함께 추정한 상태 (평균 ± 표준편차%s)', w)};
L{end + 1} = sprintf('  천정 대류권 지연 %.3f ± %.3f m (이 중 추정한 습윤지연 %.3f m)', e.ztd, e.zwd(1));
a = e.clk / C.c; u = {'ns', 1e9}; if abs(a(1)) > 1e-3, u = {'ms', 1e3}; elseif abs(a(1)) > 1e-6, u = {'µs', 1e6}; end
L{end + 1} = sprintf('  수신기 시계 (%s 기준) %.3f ± %.3f %s', name(sys(1)), a * u{2}, u{1});
for j = 1:size(e.isb, 1)
    L{end + 1} = sprintf('  시스템 간 Bias (%s − %s) %.3f ± %.3f m (%.2f ns)', name(sol.isb_sys(j)), name(sys(1)), e.isb(j, :), e.isb(j, 1) / C.c * 1e9); %#ok<AGROW>
end
L{end + 1} = '  미지정수 (실수해): 위성마다 하나씩 추정';
o = cfg.ppp.osb; if ~ischar(o), q = {'off', 'on'}; o = q{1 + logical(o)}; end
q = 'Bias product 로 보정'; if strcmpi(o, 'off') || isempty(cfg.data.bia), q = '보정 안 함'; end
L{end + 1} = sprintf('위성 코드 Bias: %s (추정하지 않음)', q);
end
