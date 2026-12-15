function phw = phase_windup(rs, rr, exs, eys, phw0)
% PHASE_WINDUP  반송파 위상 wind-up [cycle] (Wu et al. 1993, RTKLIB windupcorr 와 같은 식).
%
%   phw = phase_windup(rs, rr, exs, eys, phw0)
%   입력: rs - N×3 위성 ECEF [m],  rr - 1×3 수신기 ECEF [m]
%         exs, eys - N×3 위성 안테나 x, y 축 (sat_ant_off 의 공칭 자세 축)
%         phw0 - N×1 직전 epoch 값 [cycle] (처음이거나 끊겼으면 NaN)
%   출력: phw - N×1 누적 wind-up [cycle]  (위상 관측 모델에 +λ_f·phw [m] 로 들어감)
%
% 원리: GPS 신호는 우원편파라서 송·수신 안테나가 시선 방향 축으로 상대 회전하면 그 각도만큼 위상이 바뀐다.
%   k = (r_r − r_s)/|r_r − r_s|  (위성 → 수신기 단위벡터)
%   위성 유효 쌍극자:  d_s = x_s − k (k·x_s) − k × y_s
%   수신기 유효 쌍극자: d_r = x_r − k (k·x_r) + k × y_r     (x_r = 북, y_r = 서; 안테나 기준 방향이 북쪽)
%   Δφ = sign(k · (d_s × d_r)) · arccos(d_s·d_r / |d_s||d_r|) / 2π
%   φ = Δφ + round(φ_prev − Δφ)     (한 바퀴 넘어가는 누적을 이어 붙임)
% 크기: 대부분 ±0.5 cycle 이내로 천천히 변하지만, 위성 yaw 회전(정오·자정 회전, 식 구간)에서 빠르게 변한다.
%   IF 조합에서는 λ_IF·φ = c/(f1+f2)·φ ≈ 10.7 cm/cycle (α λ1 + β λ2 = c/(f1+f2)).
%   위성마다 다르므로 수신기 시계로 흡수되지 않고, 상수 부분만 모호정수에 흡수된다 → PPP 에서 수 cm 위치 오차 원인.
% RTK(짧은 기선)에서는 두 수신기가 거의 같아 차분으로 사라지므로 PPP 에서만 쓴다.

N = size(rs, 1);
if nargin < 5 || isempty(phw0), phw0 = nan(N, 1); end
llh = ecef2llh(rr(:)');
R = rot_ecef2enu(llh(1), llh(2));
xr = R(2, :); yr = -R(1, :);                               % 북, 서
k = rr(:)' - rs; k = k ./ vecnorm(k, 2, 2);
ds = exs - k .* sum(k .* exs, 2) - cross(k, eys, 2);
dr = xr - k .* (k * xr') + cross(k, repmat(yr, N, 1), 2);
c = sum(ds .* dr, 2) ./ vecnorm(ds, 2, 2) ./ vecnorm(dr, 2, 2);
c = min(max(c, -1), 1);
ph = acos(c) / (2 * pi);
s = sum(k .* cross(ds, dr, 2), 2);
ph(s < 0) = -ph(s < 0);
p0 = phw0(:); p0(isnan(p0)) = 0;
phw = ph + floor(p0 - ph + 0.5);
end
