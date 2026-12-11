function dop = compute_dop(az, el)
% COMPUTE_DOP  위성 배치로부터 DOP (정밀도 저하율)를 계산한다.
%
%   dop = compute_dop(az, el)    % [GDOP, PDOP, HDOP, VDOP], 위성 < 4 이면 NaN
%
% 수식: ENU 기하행렬 G 의 행 = [cos el sin az, cos el cos az, sin el, 1]
%       Q = (GᵀG)⁻¹,  GDOP = √tr(Q),  PDOP = √(Q11+Q22+Q33),
%       HDOP = √(Q11+Q22),  VDOP = √Q33
% 의미: 모든 의사거리 오차가 같은 σ 이고 독립이면 위치 오차 표준편차 ≈ σ × DOP.
%   위성이 하늘의 위쪽(반구)에만 있으므로 VDOP 가 HDOP 보다 크다 → 수직 오차가 크다.

az = az(:); el = el(:);
if numel(el) < 4
    dop = nan(1, 4);
    return;
end
G = [cos(el) .* sin(az), cos(el) .* cos(az), sin(el), ones(size(el))];
Q = inv(G' * G);
dop = sqrt([trace(Q), Q(1,1) + Q(2,2) + Q(3,3), Q(1,1) + Q(2,2), Q(3,3)]);
end
