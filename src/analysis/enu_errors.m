function [enu, Penu, nees] = enu_errors(sol, ref)
% ENU_ERRORS  추정 위치의 이동국 기준 좌표 대비 ENU 오차, ENU 공분산, 위치 NEES.
%
%   [enu, Penu, nees] = enu_errors(sol, ref)
%   입력: sol - run_positioning 결과 (x, Pxyz, valid),  ref - 1×3 기준 ECEF [m]
%   출력: enu  - N×3 [E N U] 오차 [m] (무효 epoch 는 NaN)
%         Penu - N×3×3 ENU 공분산 = R Pxyz Rᵀ
%         nees - N×1 위치 NEES = eᵀ P⁻¹ e  (자유도 3, 좌표계 회전에 불변)
%
% 설계 이유: NEES 는 "참값 대비 오차" 와 "필터가 스스로 말하는 불확실성(P)" 의 비율이다.
%   모델(Q, R)이 맞으면 χ²(3) 분포를 따르므로 평균 ≈ 3 이 되어야 한다.
%   이동국 기준 좌표의 오차(cm 수준)는 SPP 오차(m 수준)에 비해 무시할 수 있다.

ref = ref(:)';
llh = ecef2llh(ref);
R = rot_ecef2enu(llh(1), llh(2));
N = numel(sol.tow);
enu = nan(N, 3); Penu = nan(N, 3, 3); nees = nan(N, 1);
v = find(sol.valid & all(isfinite(sol.x), 2));
enu(v, :) = (sol.x(v, :) - ref) * R';
for k = v'
    Pp = reshape(sol.Pxyz(k, :, :), 3, 3);
    Pe = R * Pp * R';
    Penu(k, :, :) = Pe;
    e = enu(k, :)';
    nees(k) = e' * (Pe \ e);
end
end
