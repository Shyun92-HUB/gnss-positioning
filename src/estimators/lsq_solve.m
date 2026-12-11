function [x, P, info] = lsq_solve(fun, x0, opt)
% LSQ_SOLVE  비선형 가중 최소제곱 (Gauss-Newton 반복).
%
%   [x, P, info] = lsq_solve(fun, x0, opt)
%   입력: fun - 측정 모델 핸들 [v, H, R, model_info] = fun(x)
%         x0  - 초기 상태 (n×1). SPP 에서는 직전 epoch 해 또는 0(지구 중심)
%         opt - cfg.lsq (max_iter, tol_m)
%   출력: x    - 추정 상태
%         P    - 추정 공분산 (HᵀWH)⁻¹,  W = R⁻¹
%         info - converged, iter, status('ok'|'lack'|'diverge'), v(사후 잔차), sig, H, model,
%                m(측정 수), dof(= m - n), ssr(= vᵀWv, 가중 잔차제곱합)
%
% 알고리즘:
%   반복: v = z - h(x),  H = ∂h/∂x |x
%         Δx = argmin ‖W^{1/2}(v - HΔx)‖² = (HᵀWH)⁻¹ HᵀW v
%         x ← x + Δx,  ‖Δx‖ < tol 이면 정지
%   수렴 후 최종 x 에서 잔차와 공분산을 다시 계산한다.
%
% 설계 이유:
%   - 정규방정식 (HᵀWH)⁻¹ 을 직접 풀지 않고, 각 행을 σ 로 나눈 뒤 MATLAB '\' (QR 분해)로 푼다.
%     조건수가 제곱되지 않아 수치적으로 안정하다 (Python: numpy.linalg.lstsq).
%   - 의사거리 측정식은 위치에 대해 비선형(거리)이지만, 위성까지 거리(2만 km)에 비해
%     초기 오차가 작아지면 2차 수렴에 가깝게 3~5 회 안에 수렴한다. 지구 중심 초기값에서도 수렴한다.
%   - P = (HᵀWH)⁻¹ 는 "R 이 맞다면" 추정오차의 공분산이다. 사후 분산계수(ssr/dof)로 스케일하지
%     않는다 → NEES 로 R 의 적절성을 따로 검증하기 위함 (RTKLIB 도 스케일하지 않음).

x = x0(:);
n = numel(x);
info.converged = false;
info.status = 'diverge';
for it = 1:opt.max_iter
    [v, H, R] = fun(x);
    if numel(v) < n
        info.status = 'lack';
        break;
    end
    sig = sqrt(diag(R));
    dx = (H ./ sig) \ (v ./ sig);
    x = x + dx;
    if norm(dx) < opt.tol_m
        info.converged = true;
        info.status = 'ok';
        break;
    end
end
info.iter = it;

[v, H, R, mi] = fun(x);
info.model = mi;
info.v = v;
info.H = H;
info.m = numel(v);
info.dof = info.m - n;
if info.m >= n
    sig = sqrt(diag(R));
    A = H ./ sig;
    P = inv(A' * A);
    info.sig = sig;
    info.ssr = sum((v ./ sig).^2);
else
    P = nan(n);
    info.sig = sqrt(diag(R));
    info.ssr = NaN;
    info.converged = false;
end
end
