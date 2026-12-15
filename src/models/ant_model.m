function d = ant_model(a, az, el)
% ANT_MODEL  수신기 안테나 보정량: 표지(마커) 기준 거리 모델에 더할 주파수별 값 [m].
%
%   d = ant_model(a, az, el)
%   입력: a  - 수신기 안테나 설정 (rtk_ant_setup):
%              off (nf×3 [E N U] m) = 주파수별 PCO + 안테나 높이 (RINEX ANTENNA: DELTA H/E/N)
%              zen (1×nz deg), pcv (nf×nz m) — 천정각별 PCV (빈 배열이면 PCV 미적용)
%         az, el - n×1 방위각·고도각 [rad]
%   출력: d (n×nf) — 모델값 ρ(마커) 에 더할 보정 [m]
%
% 식 (RTKLIB rtkcmn.c antmodel 과 같음):
%   e_enu = [sin az cos el, cos az cos el, sin el]       (수신기 → 위성 단위벡터, ENU)
%   d_f   = − e_enu · off_f + PCV_f(z),   z = 90° − el (천정각, 선형 보간, 격자 밖은 끝값)
%   위상중심이 마커보다 off_f 만큼 위성 쪽으로 있으면 실제 거리는 e·off_f 만큼 짧다 → 음수.
%   PCV 는 ANTEX 정의대로 그 방향 거리에 더한다.
% 주파수마다 값이 다르므로 (TRM59800 SCIS: L1 PCO_U 86.6 mm, L2 117.1 mm) 위상·코드 모델에 주파수별로 넣는다.

n = numel(el); nf = size(a.off, 1);
e = [sin(az(:)) .* cos(el(:)), cos(az(:)) .* cos(el(:)), sin(el(:))];
d = -e * a.off';
if ~isempty(a.pcv)
    z = 90 - el(:) * 180 / pi;
    z = min(max(z, a.zen(1)), a.zen(end));
    for f = 1:nf
        d(:, f) = d(:, f) + interp1(a.zen(:), a.pcv(f, :)', z, 'linear');
    end
end
d = reshape(d, n, nf);
end
