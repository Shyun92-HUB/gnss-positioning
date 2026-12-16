function [v, H, R, info] = meas_model_spp(x, sm, ep, sv, nav, cfg)
% MEAS_MODEL_SPP  단독측위(SPP) 의사거리 측정 모델: 상태 x 에서 잔차 v, 자코비안 H, 공분산 R 을 만든다.
%
%   [v, H, R, info] = meas_model_spp(x, sm, ep, sv, nav, cfg)
%   입력: x   - 상태 벡터 (n×1)
%         sm  - 상태 배치(state map): sm.pos (위치 3개 인덱스), sm.clk (c·dtr 인덱스), sm.n (상태 수)
%               예) LSQ: pos=1:3, clk=4, n=4 / EKF(PV): pos=1:3, clk=7, n=8
%         ep  - 한 epoch 관측: week, tow, sat (N×1), P (N×1 의사거리 [m]), snr (N×1, 선택)
%         sv  - sat_posclk 결과 (수신기 위치와 무관하므로 epoch 마다 한 번만 계산)
%         nav - 항법 데이터 (Klobuchar 계수),  cfg - 설정
%   출력: v    - m×1 잔차 = 관측 - 모델 [m] (사용된 위성만)
%         H    - m×n 자코비안 ∂h/∂x
%         R    - m×m 측정 공분산 (대각)
%         info - idx (ep 안의 행 번호), sat, az, el, var, iono, trop, rho
%
% 측정 방정식 (GPS L1 C/A):
%   P = ρ + c·dtr - c·(dts - TGD) + I + T + ε
%   ρ   : Sagnac 보정 기하거리 (geodist)
%   dts : 위성 시계 (다항식 + 상대론), TGD 는 L1 P(Y) 기준으로 옮기는 군지연
%   I,T : Klobuchar 전리층, Saastamoinen 대류권
%   v = P - h(x),  h(x) = ρ(r) + c·dtr - c·(dts - TGD) + I + T
%   H 의 한 행 = [ -eᵀ (위치),  1 (c·dtr),  0 (그 밖의 상태) ]   (e: 수신기→위성 단위벡터)
%   (∂ρ/∂r = -e. 대기지연의 위치 미분은 무시 — 영향이 매우 작음, RTKLIB 와 같음)
%
% 다중 GNSS (sm.sys, 예 'GE'): 시스템 s 위성의 시계 항은 sys_clk_cols(sm, s) 열들의 합이다.
%   LSQ: P = … + c·dtr_s (시스템별 시계),  EKF: P = … + c·dtr + ISB_s.  H 의 그 열들 = 1.
%   Galileo E1 의 TGD 자리에는 궤도력 시계 기준에 맞는 BGD 가 온다 (sat_posclk). E1 은 L1 과 같은 주파수라
%   Klobuchar 전리층·가중치는 GPS 와 같다 (RTKLIB pntpos 도 EFACT_GAL = 1).
%   BeiDou B1I: TGD 자리에 TGD1, 전리층은 (f_L1/f_B1I)² 배 (GPS Klobuchar 계수 사용, RTKLIB 과 같음).
%   GLONASS G1 (FDMA): 군지연 0, 전리층은 위성별 주파수로 (f_L1/f_G1k)² 배, 수신기 잡음 분산 efact_glo² 배.
%     채널마다 다른 수신기 코드 편향(IFB)은 모델하지 않는다 (ISB_R 가 평균만 흡수, RTKLIB 2.4.3 도 같음).
%
% 위성 사용 조건: 궤도력 정상(sv.ok), 의사거리 있음, 고도각 ≥ 마스크, SNR ≥ 마스크, 상태에 시스템이 있음.
%   위치를 아직 모를 때(LSQ 첫 반복, r≈0)는 고도각=90°, 대기지연=0 으로 모든 위성을 쓴다(RTKLIB 동일).
% 보정을 끄면('none') 모델 오차 분산은 RTKLIB 처럼 전리층 5 m, 대류권 3 m 로 둔다.
%
% 설계 이유: 측위 방식(SPP/RTK/PPP)마다 바뀌는 것은 이 "측정 모델" 뿐이다. 추정기(LSQ/EKF)는
%   v, H, R 만 받아 동작하므로, RTK·PPP 는 meas_model_rtk/ppp 를 추가하면 같은 틀에 들어간다.

C = gnss_const();
x = x(:);
rr = x(sm.pos)';
N = numel(ep.sat);
[cdtr, Hclk, sys_ok] = rcv_clock(x, sm, ep.sat);    % 위성별 수신기 시계 항 [m] 과 그 자코비안

if norm(rr) > 1
    llh = ecef2llh(rr);
else
    llh = [0, 0, -C.a_wgs84];          % 위치 미정: 대기 모델이 0 을 돌려주도록
end

if cfg.sagnac
    [rho, e] = geodist(sv.rs, rr);
else
    d = sv.rs - rr; rho = sqrt(sum(d.^2, 2)); e = d ./ rho;
end
[az, el] = sat_azel(sv.rs, rr);

switch lower(cfg.iono)
    case 'klobuchar'
        [I, vI] = iono_klobuchar(ep.tow, llh, az, el, nav.ion_alpha, nav.ion_beta);
    otherwise
        I = zeros(N, 1); vI = 5.0^2 * ones(N, 1);     % RTKLIB ERR_ION
end
% Klobuchar 는 L1 지연이다. 다른 주파수 신호(BeiDou B1I 1561.098 MHz)는 I·s, s = (f_L1/f)² 로 옮긴다
%   (전리층 1차 지연 ∝ 1/f²; B1I: s = 1.0184). 지연이 s 배이면 그 오차 분산은 s² 배다.
%   RTKLIB 2.4.3 pntpos 는 분산에도 s 를 한 번만 곱한다 (SEJN trace 로 확인) → nav_compat = "rtklib" 일 때만 그렇게 한다.
%   L1·E1 은 s = 1 이라 GPS·Galileo 결과는 그대로다.
if isfield(ep, 'sp') && isfield(ep.sp, 'by')
    [~, ~, isc] = signal_rows(ep.sp, ep.sat);
    isc(~isfinite(isc)) = 1;
    I = I .* isc;
    if isfield(cfg, 'nav_compat') && strcmpi(cfg.nav_compat, 'rtklib')
        vI = vI .* isc;
    else
        vI = vI .* isc.^2;
    end
end
switch lower(cfg.trop)
    case 'saastamoinen'
        [T, vT] = trop_saastamoinen(llh, el, cfg.trop_humidity);
    otherwise
        T = zeros(N, 1); vT = 3.0^2 * ones(N, 1);     % RTKLIB ERR_TROP
end

dts = sv.dts;
if cfg.sat_clock_tgd
    dts = dts - sv.tgd;
end

use = sv.ok & isfinite(ep.P(:)) & el >= cfg.elev_mask_deg * pi / 180 & sys_ok;
if isfield(ep, 'snr') && cfg.snr_mask_dbhz > 0
    use = use & ep.snr(:) >= cfg.snr_mask_dbhz;
end
k = find(use);

v = ep.P(k) - (rho(k) + cdtr(k) - C.c * dts(k) + I(k) + T(k));
H = zeros(numel(k), sm.n);
H(:, sm.pos) = -e(k, :);
H = H + Hclk(k, :);
efact = cfg.weight.efact_gps * ones(numel(k), 1);       % 시스템 오차 배율: GLONASS 만 efact_glo
if isfield(cfg.weight, 'efact_glo'), efact(sat_sys(ep.sat(k)) == 'R') = cfg.weight.efact_glo; end
[var, var_noise] = meas_variance(el(k), cfg.weight, sv.var(k), vI(k), vT(k), efact);
var_bias = var - var_noise;            % 궤도·시계(URA)·전리층·대류권·코드편향: 천천히 변하는 성분

% 위성별 편향 상태가 있으면 (EKF 개선 모델): P = h(x) + b_s + ε
%   v ← v - b_s,  H(:, b_s) = 1,  R 은 백색잡음 ε 만 (편향 분산은 상태의 과정잡음으로 이동)
if isfield(sm, 'bias') && ~isempty(sm.bias)
    jb = sm.bias(ep.sat(k));
    v = v - x(jb);
    H(sub2ind(size(H), (1:numel(k))', jb(:))) = 1;
    sb = cfg.ekf.sat_bias;
    var = sb.white_a^2 + sb.white_b^2 ./ sin(el(k)).^2;
end
R = diag(var);

info.idx = k;
info.sat = ep.sat(k);
info.az = az(k);
info.el = el(k);
info.var = var;
info.var_noise = var_noise;
info.var_bias = var_bias;
info.iono = I(k);
info.trop = T(k);
info.rho = rho(k);
end
