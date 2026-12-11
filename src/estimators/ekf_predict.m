function [x, P] = ekf_predict(x, P, F, Q)
% EKF_PREDICT  시간 갱신 (예측).
%
%   [x, P] = ekf_predict(x, P, F, Q)
%   수식: x⁻ = F x⁺,   P⁻ = F P⁺ Fᵀ + Q
%   (동역학이 선형이므로 EKF 지만 예측 단계는 일반 칼만 필터와 같다)
%   수치 오차로 대칭성이 깨지지 않도록 (P + Pᵀ)/2 로 맞춘다.

x = F * x;
P = F * P * F' + Q;
P = (P + P') / 2;
end
