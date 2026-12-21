function d = ant_model(a, az, el, ssys)
% ANT_MODEL  수신기 안테나 보정량: 표지(마커) 기준 거리 모델에 더할 주파수별 값 [m].
%
%   d = ant_model(a, az, el)          % 모든 위성에 a 의 첫 시스템 값 (단일 시스템, PPP)
%   d = ant_model(a, az, el, ssys)    % 위성마다 자기 시스템 값 (다중 GNSS RTK)
%   입력: a  - 수신기 안테나 설정 (rtk_ant_setup):
%              off (nf×3×ns [E N U] m) = 시스템별·주파수별 PCO + 안테나 높이 (RINEX ANTENNA: DELTA H/E/N)
%              zen (1×nz deg), pcv (nf×nz×ns m) — 천정각별 PCV (빈 배열이면 PCV 미적용)
%              sys (시스템 문자열, off·pcv 의 3번째 차원 순서; ssys 를 줄 때 필요)
%         az, el - n×1 방위각·고도각 [rad]
%         ssys   - n×1 위성 시스템 문자 (sat_sys), 선택
%   출력: d (n×nf) — 모델값 ρ(마커) 에 더할 보정 [m]
%
% 식 (RTKLIB rtkcmn.c antmodel 과 같음):
%   e_enu = [sin az cos el, cos az cos el, sin el]       (수신기 → 위성 단위벡터, ENU)
%   d_f   = − e_enu · off_{s,f} + PCV_{s,f}(z),   z = 90° − el (천정각, 선형 보간, 격자 밖은 끝값)
%   위상중심이 마커보다 off 만큼 위성 쪽으로 있으면 실제 거리는 e·off 만큼 짧다 → 음수.
%   PCV 는 ANTEX 정의대로 그 방향 거리에 더한다.
% 주파수마다 값이 다르고 (TRM59800 SCIS: G01 PCO_U 86.6 mm, G02 117.1 mm), 같은 대역 번호라도 시스템마다
%   ANTEX 항목이 따로 있으므로 (G01, E01, C02 …) 위성 s 의 시스템 페이지를 고른다.

n = numel(el); nf = size(a.off, 1); ns = size(a.off, 3);
e = [sin(az(:)) .* cos(el(:)), cos(az(:)) .* cos(el(:)), sin(el(:))];
if nargin < 4 || isempty(ssys) || ns == 1
    pg = ones(n, 1);
else
    [ok, pg] = ismember(ssys(:), a.sys);
    if ~all(ok)
        error('ant_model:sys', '안테나 보정에 없는 시스템의 위성이 있습니다: %s', unique(ssys(~ok))');
    end
end
d = zeros(n, nf);
z = 90 - el(:) * 180 / pi;
if ~isempty(a.pcv), z = min(max(z, a.zen(1)), a.zen(end)); end
for p = unique(pg(:))'
    r = pg == p;
    d(r, :) = -e(r, :) * a.off(:, :, p)';
    if ~isempty(a.pcv)
        for f = 1:nf
            d(r, f) = d(r, f) + interp1(a.zen(:), a.pcv(f, :, p)', z(r), 'linear');
        end
    end
end
end
