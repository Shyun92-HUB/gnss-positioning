function [x, P, info] = fde_lsq(fun, x0, lopt, fopt)
% FDE_LSQ  LSQ + 위성 단위 이상치 검출·제거 (FDE) + 품질 검사.
%
%   [x, P, info] = fde_lsq(fun, x0, lopt, fopt)
%   입력: fun  - 측정 모델 핸들 [v, H, R, mi] = fun(x)
%         x0   - 초기 상태
%         lopt - cfg.lsq (max_iter, tol_m, validate, chi2_alpha, max_gdop)
%         fopt - cfg.fde (method, alpha, power, trigger, max_exclude)
%   출력: x, P - 최종 해와 공분산 (제외 위성을 뺀 측정으로 구함)
%         info - lsq_solve 의 info 에 더해
%           .stat   'ok' | 'chi2' | 'gdop' | 'lack' | 'diverge'
%           .dop    [GDOP PDOP HDOP VDOP]
%           .excl   제외한 위성 (제외 순서),   .excl_w  제외할 때의 w (RAIM 은 NaN)
%           .w, .mdb, .r  최종 해에서 사용 위성별 w 통계량, MDB [m], 리던던시 (method 'none' 이면 빈 값)
%           .excl_model, .excl_v, .excl_sig   최종 해에서 계산한 제외 위성의 잔차 (분석용)
%           .n_solve LSQ 풀이 횟수
%
% 방법 (fopt.method):
%   'none'  : lsq_solve + 품질 검사 (기존과 같음)
%   'wtest' : Baarda data snooping (반복)
%       1) LSQ → w_i (wtest 'post')
%       2) 검사 조건: trigger = 'always' 이면 매 epoch, 'global' 이면 χ² 검사 실패 epoch 만
%       3) max|w_i| > k  이고  m − n ≥ 2 (빼고 나서도 리던던시 ≥ 1)  이고  제외 수 < max_exclude
%          → 그 위성을 빼고(직전 해를 초기값으로) 1) 로
%       4) 최종 해에 χ²·GDOP 검사 → 실패하면 무효 ('chi2'/'gdop')
%       m − n ≥ 2 조건: 리던던시가 1 이면 모든 |w_i| 가 같아져 어느 위성인지 식별할 수 없다.
%   'raim'  : RTKLIB pntpos raim_fde 와 같은 방식 (비교용)
%       품질 검사 실패이고 위성 ≥ 6 일 때만, 위성을 하나씩 빼고 다시 풀어
%       품질 검사를 통과한 해 중 √(vᵀWv / m) 가 가장 작은 해를 고른다. 한 개만 뺀다.
%
% 설계 이유:
%   - χ² 검사만 쓰면 위성 하나 때문에 epoch 전체를 버리고, 위성 수가 적을 때는 큰 오차가 해로
%     흡수되어 χ² 를 통과하기도 한다 (SEJN→CNJU 높이 오차 6.3 m). w-검정은 위성별로 판정한다.
%   - 한 번에 하나씩(가장 큰 |w|) 빼고 다시 푼다: 이상치 하나가 다른 위성의 잔차도 끌어당기므로
%     (잔차 공분산 Q_v 의 비대각 성분) 여러 개를 동시에 빼면 좋은 위성을 함께 뺄 수 있다.
%   - 측정 모델은 고치지 않는다 (exclude_model 래퍼) → SPP·DGNSS·이중 주파수에 공통.

method = lower(fopt.method);
[k, lambda0] = fde_param(fopt);

[x, P, info] = lsq_solve(fun, x0, lopt);
n_solve = 1;
excl = []; excl_w = [];
if info.converged
    [stat, dop, chi2_ok] = lsq_quality(info, lopt);
end

switch method
    case 'wtest'
        while info.converged
            if strcmpi(fopt.trigger, 'global') && chi2_ok, break; end
            if info.dof < 2 || numel(excl) >= fopt.max_exclude, break; end
            w = wtest(info.v, info.H, diag(info.sig.^2), P, 'post');
            [wmax, j] = max(abs(w));
            if wmax <= k, break; end
            excl_try = [excl, info.model.sat(j)];
            fun_ex = @(xx) exclude_model(fun, xx, excl_try);
            [x2, P2, info2] = lsq_solve(fun_ex, x, lopt);
            n_solve = n_solve + 1;
            if ~info2.converged, break; end          % 제외 후 수렴 실패 → 직전 해 유지
            excl = excl_try; excl_w(end + 1) = w(j); %#ok<AGROW>
            x = x2; P = P2; info = info2;
            [stat, dop, chi2_ok] = lsq_quality(info, lopt);
        end
    case 'raim'
        if info.converged
            stat_f = lsq_quality(info, lopt, true);
            if ~strcmp(stat_f, 'ok') && info.m >= 6
                best = inf;
                sats = info.model.sat;
                for j = 1:numel(sats)
                    fun_ex = @(xx) exclude_model(fun, xx, sats(j));
                    [x2, P2, info2] = lsq_solve(fun_ex, x0, lopt);
                    n_solve = n_solve + 1;
                    if ~info2.converged || info2.m < 5, continue; end
                    if ~strcmp(lsq_quality(info2, lopt, true), 'ok'), continue; end
                    rms = sqrt(info2.ssr / info2.m);
                    if rms < best
                        best = rms; xb = x2; Pb = P2; ib = info2; sb = sats(j);
                    end
                end
                if isfinite(best)
                    x = xb; P = Pb; info = ib; excl = sb; excl_w = NaN;
                    [stat, dop] = lsq_quality(info, lopt);
                end
            end
        end
    case 'none'
    otherwise
        error('fde_lsq:method', '지원하지 않는 fde.method: %s', fopt.method);
end

info.n_solve = n_solve;
info.excl = excl; info.excl_w = excl_w;
info.w = []; info.mdb = []; info.r = [];
info.excl_model = []; info.excl_v = []; info.excl_sig = [];
if ~info.converged
    info.stat = info.status;
    info.dop = nan(1, 4);
    return;
end
info.stat = stat;
info.dop = dop;
if ~strcmp(method, 'none') && info.dof > 0
    [info.w, info.mdb, info.r] = wtest(info.v, info.H, diag(info.sig.^2), P, 'post', lambda0);
end
if ~isempty(excl)
    % 제외 위성의 잔차를 최종 해에서 계산 (이 위성이 얼마나 어긋났는지 기록)
    [va, ~, Ra, ma] = fun(x);
    loc = find(ismember(ma.sat(:), excl(:)));
    info.excl_model = model_rows(ma, loc);
    info.excl_v = va(loc);
    info.excl_sig = sqrt(diag(Ra(loc, loc)));
end
end
