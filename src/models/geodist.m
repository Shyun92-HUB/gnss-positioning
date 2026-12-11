function [rho, e] = geodist(rs, rr)
% GEODIST  위성-수신기 기하거리 (지구 자전 Sagnac 보정 포함)와 시선 단위벡터.
%
%   [rho, e] = geodist(rs, rr)
%   입력: rs - N×3 위성 위치 (송신 시각의 ECEF) [m]
%         rr - 1×3 수신기 위치 (수신 시각의 ECEF) [m]
%   출력: rho - N×1 기하거리 [m]
%         e   - N×3 수신기→위성 단위벡터 (측정 자코비안 H = [-e, 1] 에 사용)
%
% 수식:
%   rho = |rs - rr| + ωe (xs·yr - ys·xr) / c
%
% 유도: ECEF 는 회전 좌표계라서, 신호가 날아가는 τ(≈0.07 s) 동안 지구가 ωe·τ 만큼 돈다.
%   송신 시각의 ECEF 로 적힌 rs 를 수신 시각의 ECEF 로 바꾸려면 z 축 기준으로 -ωe·τ 회전:
%     rs' = Rz(ωe τ) rs ≈ rs + ωe τ [ys, -xs, 0]
%   |rs' - rr| 를 1차까지 전개하고 τ ≈ |rs - rr|/c 를 넣으면 위의 보정항이 나온다.
%   크기는 최대 약 ±40 m 로 SPP 에서도 반드시 필요하다. 생략된 2차 항은 1 mm 미만.
%   (RTKLIB geodist 와 같은 식)

d = rs - rr(:)';
r = sqrt(sum(d.^2, 2));
e = d ./ r;
C = gnss_const();
rho = r + C.omega_e * (rs(:,1) * rr(2) - rs(:,2) * rr(1)) / C.c;
end
