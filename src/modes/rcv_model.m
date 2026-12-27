function [c, e, az, el] = rcv_model(sv, k, r, known, ep, nav, cfg, trop, use_iono, iono_scale)
% RCV_MODEL  한 수신기 쪽의 위성별 모델값 c = ρ − c·dts + T + I 와 시선벡터·방위각·고도각.
%
%   [c, e, az, el] = rcv_model(sv, k, r, known, ep, nav, cfg, trop, use_iono, iono_scale)
%   입력: sv - sat_posclk 결과,  k - sv 안의 행,  r - 수신기 ECEF (1×3)
%         known - 위치를 아는가 (false: LSQ 첫 반복, r ≈ 0 → 대기 보정 없이 기하거리만)
%         ep (week, tow),  nav (Klobuchar 계수),  cfg (sagnac, trop_humidity)
%         trop - 'nmf_hydro' (천정 건조 지연 × NMF 건조 매핑) | 'saastamoinen' | 'none'
%         use_iono, iono_scale - Klobuchar(L1) × iono_scale 적용 여부·배율 ((f_L1/f)², 전리층 ∝ 1/f²)
%                     iono_scale 은 스칼라 또는 위성별 n×1 (다중 GNSS: BeiDou B1I, GLONASS 채널마다 다름)
%   출력: c (n×1) [m], e (n×3) 수신기 → 위성 단위벡터, az, el [rad]
%
% 차분 측위(DGNSS, RTK) 의 이동국·기준국 양쪽에 같은 식을 쓰기 위해 분리했다
% (meas_model_dgnss, meas_model_rtk 가 공유).

C = gnss_const();
rs = sv.rs(k, :);
n = numel(k);
if ~known
    % 위치 미정 (LSQ 첫 반복, r = 0): 기하거리 |rs|, 대기 0, 고도각 90° 로 두고 다음 반복에서 갱신
    rho = sqrt(sum(rs.^2, 2));
    c = rho - C.c * sv.dts(k);
    e = rs ./ rho;
    az = zeros(n, 1); el = pi / 2 * ones(n, 1);
    return;
end
if cfg.sagnac
    [rho, e] = geodist(rs, r);
else
    d = rs - r; rho = sqrt(sum(d.^2, 2)); e = d ./ rho;
end
[az, el] = sat_azel(rs, r);
llh = ecef2llh(r);
switch lower(trop)
    case 'nmf_hydro'
        zhd = trop_saastamoinen(llh, pi / 2, 0);
        T = zhd * trop_nmf(ep.week, ep.tow, llh, el);
    case 'saastamoinen'
        T = trop_saastamoinen(llh, el, cfg.trop_humidity);
    otherwise
        T = zeros(n, 1);
end
if use_iono
    [ia, ib] = iono_coef(nav, ep);
    I = iono_scale(:) .* iono_klobuchar(ep.tow, llh, az, el, ia, ib);
else
    I = zeros(n, 1);
end
c = rho - C.c * sv.dts(k) + T + I;
end
