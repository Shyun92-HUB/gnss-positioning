function [d, ex, ey, ez] = sat_ant_off(rs, rsun, pco)
% SAT_ANT_OFF  위성 안테나 위상중심 오프셋(PCO)을 ECEF 벡터로: 위상중심 = 질량중심 + d.
%
%   [d, ex, ey, ez] = sat_ant_off(rs, rsun, pco)
%   입력: rs   - N×3 위성 질량중심 ECEF [m]
%         rsun - 1×3 또는 N×3 태양 ECEF [m] (sun_pos_ecef)
%         pco  - N×3×nf 위성 고정 좌표 PCO [x y z] [m] (read_antex_sat 의 pco 를 위성·주파수별로 모은 것)
%   출력: d  - N×3×nf ECEF 오프셋 [m],  ex, ey, ez - N×3 위성 고정 좌표축 (ECEF 단위벡터)
%
% 공칭 자세 (IGS 규약, RTKLIB satantoff 와 같음):
%   e_z = −r_s/|r_s|                   (지구 중심 방향)
%   e_s = (r_sun − r_s)/|r_sun − r_s|   (태양 방향)
%   e_y = (e_z × e_s)/|e_z × e_s|       (태양 패널 회전축)
%   e_x = e_y × e_z                    (태양 쪽 반공간을 향함)
%   d_f = x_f e_x + y_f e_y + z_f e_z
% 한계: 식(eclipse)·정오/자정 회전(noon/midnight turn) 동안 실제 yaw 는 공칭과 다르다. GPS PCO 의 x, y 성분은
%   수 cm 이하라 영향이 작지만(z 성분은 yaw 와 무관), wind-up 에는 영향이 크다 → 해당 구간 위성은 결과 확인 필요.
% 이중 주파수 IF 조합의 오프셋: d_IF = α d_1 + β d_2,  α = f1²/(f1²−f2²), β = −f2²/(f1²−f2²)
%   IGS20 에서 GPS IIR·IIF 는 L1, L2 z 가 같지만 IIIA 는 다르다 (예 G01: L1 1.186, L2 0.682 m).
%   IIIA 의 IF 조합 z = 2.546·1.186 − 1.546·0.682 = 1.965 m → L1 값만 쓰면 0.78 m 틀린다 (test_sat_ant).
%   방송궤도(위상중심)와 비교: IF PCO 적용 후 반경 평균 −1.37 → 0.00 m, SISRE RMS 1.47 → 0.33 m.

N = size(rs, 1); nf = size(pco, 3);
if size(rsun, 1) == 1, rsun = repmat(rsun, N, 1); end
ez = -rs ./ vecnorm(rs, 2, 2);
es = (rsun - rs) ./ vecnorm(rsun - rs, 2, 2);
ey = cross(ez, es, 2); ey = ey ./ vecnorm(ey, 2, 2);
ex = cross(ey, ez, 2);
d = zeros(N, 3, nf);
for f = 1:nf
    d(:, :, f) = pco(:, 1, f) .* ex + pco(:, 2, f) .* ey + pco(:, 3, f) .* ez;
end
end
