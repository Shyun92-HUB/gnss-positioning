function cols = sys_clk_cols(sm, s)
% SYS_CLK_COLS  시스템 s 위성의 의사거리에서 "수신기 시계" 로 들어가는 상태 열 (측정 행렬에서 1 이 되는 열).
%
%   cols = sys_clk_cols(sm, s)
%   입력: sm - state_map 결과,  s - 시스템 문자 ('G', 'E', …)
%   출력: cols - 상태 인덱스 (1×1 또는 1×2)
%     기준 시스템(sm.sys(1)) 또는 sm.sys 가 없으면 : sm.clk
%     LSQ (sm.sysclk) : 그 시스템의 시계 하나            → P = … + c·dtr_s
%     EKF (sm.isb)    : 기준 시계 + 그 시스템의 ISB       → P = … + c·dtr + ISB_s
%   따라서 측정 모델의 시계 항은 sum(x(cols)), 자코비안 행의 cols 열은 1 이다.
%
% 설계 이유: LSQ 와 EKF 의 시계 상태 배치가 달라도(state_map 머리말) 측정 모델은 이 함수 하나로
%   같은 코드를 쓴다. GPS 만 쓰면 언제나 sm.clk 하나라 예전 결과와 똑같다.
%   sm.share (선택): GPS 시계를 같이 쓰는 시스템 (예 'J', 설정 qzss_isb = false). 그 위성은 GPS 열을 쓴다.

if isfield(sm, 'share') && any(sm.share == s), s = 'G'; end
if ~isfield(sm, 'sys') || isempty(sm.sys) || s == sm.sys(1)
    cols = sm.clk;
    return;
end
j = find(sm.sys == s, 1);
if isempty(j)
    error('sys_clk_cols:sys', '상태에 시스템 %s 의 시계가 없습니다 (sm.sys = %s).', s, sm.sys);
end
if ~isempty(sm.sysclk)
    cols = sm.sysclk(j);
else
    cols = [sm.clk, sm.isb(j - 1)];
end
end
