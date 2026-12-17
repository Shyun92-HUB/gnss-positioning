function [cdtr, Hclk, ok] = rcv_clock(x, sm, sat)
% RCV_CLOCK  위성마다 의사거리에 들어가는 수신기 시계 항과 그 자코비안 행을 만든다 (다중 GNSS 공통).
%
%   [cdtr, Hclk, ok] = rcv_clock(x, sm, sat)
%   입력: x - 상태,  sm - state_map 결과,  sat - n×1 위성번호
%   출력: cdtr (n×1) [m] - 시스템 s 위성: sum(x(sys_clk_cols(sm, s)))
%         Hclk (n×sm.n)  - 그 열들이 1 인 행 (측정 자코비안에 더한다)
%         ok   (n×1)     - 상태에 그 시스템의 시계가 있으면 true (없는 시스템 위성은 쓰지 않음)
%   GPS 만 쓰면 모든 위성이 cdtr = x(sm.clk), Hclk(:, sm.clk) = 1 로 예전과 같다.
% 설계 이유: SPP·DGNSS·PPP 측정 모델이 시계 항을 같은 규칙으로 만들게 한 곳에 모은다.

x = x(:);
sat = sat(:);
n = numel(sat);
cdtr = zeros(n, 1);
Hclk = zeros(n, sm.n);
share = ''; if isfield(sm, 'share'), share = sm.share; end
if ~isfield(sm, 'sys') || isempty(sm.sys) || (numel(sm.sys) == 1 && isempty(share))
    s0 = 'G'; if isfield(sm, 'sys') && ~isempty(sm.sys), s0 = sm.sys(1); end
    ok = sat_sys(sat) == s0;
    cdtr(:) = x(sm.clk);
    Hclk(:, sm.clk) = 1;
    return;
end
ssys = sat_sys(sat);
ok = false(n, 1);
for s = [sm.sys, share]          % share: GPS 시계를 같이 쓰는 시스템 (sys_clk_cols)
    m = ssys == s;
    if ~any(m), continue; end
    c = sys_clk_cols(sm, s);
    cdtr(m) = sum(x(c));
    Hclk(m, c) = 1;
    ok(m) = true;
end
end
