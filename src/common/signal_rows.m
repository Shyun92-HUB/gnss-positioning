function [freq, coef, iono_scale, amp, known] = signal_rows(sp, sat)
% SIGNAL_ROWS  위성마다 그 시스템의 신호 계획 값(주파수, IF 계수, 전리층 배율)을 꺼낸다.
%
%   [freq, coef, iono_scale, amp, known] = signal_rows(sp, sat)
%   입력: sp - signal_plan 결과,  sat - n×1 내부 위성번호
%   출력: freq (n×nf) [Hz],  coef (n×nf),  iono_scale (n×1),  amp (n×1)
%         known (n×1 논리) - sp.sys 에 있는 시스템의 위성이면 true (아니면 값은 NaN)
%
% 설계 이유: 관측 표는 모든 시스템이 같은 열 배치(주파수 k 마다 [P, S, L])를 쓰지만, 그 열의 실제 주파수는
%   시스템마다 다르다 (예: 둘째 주파수 GPS L2 1227.60 MHz, Galileo E5b 1207.14 MHz). 측정 모델이 위성별 값을
%   이 함수 하나로 얻게 해서 시스템별 분기를 흩어 놓지 않는다.
%   GLONASS FDMA 는 같은 시스템 안에서도 위성마다 주파수가 달라 sp.glo_frq (27×1 채널, run_positioning 이
%   궤도력에서 채움) 로 위성별 값을 만든다.

sat = sat(:);
n = numel(sat);
nf = sp.nf;
freq = nan(n, nf); coef = nan(n, nf); iono_scale = nan(n, 1); amp = nan(n, 1);
known = false(n, 1);
ssys = sat_sys(sat);
for s = sp.sys
    m = ssys == s;
    if ~any(m), continue; end
    p = sp.by.(s);
    freq(m, :) = repmat(p.freq, sum(m), 1);
    coef(m, :) = repmat(p.coef, sum(m), 1);
    iono_scale(m) = p.iono_scale;
    amp(m) = p.amp;
    known(m) = true;
    % GLONASS FDMA: 위성별 채널 k 로 주파수를 다시 계산 (채널을 모르면 NaN → 그 위성은 못 씀)
    if s == 'R' && isfield(p, 'fdma') && any(p.fdma)
        C = gnss_const();
        if isfield(sp, 'glo_frq'), kch = sp.glo_frq(:); else, kch = nan(27, 1); end
        [~, prn] = sat_sys(sat(m));
        k = kch(prn);
        for b = find(p.fdma)
            if p.band(b) == '1', freq(m, b) = C.f_G1 + C.df_G1 * k; else, freq(m, b) = C.f_G2 + C.df_G2 * k; end
        end
        if nf == 1, iono_scale(m) = (C.f_L1 ./ freq(m, 1)).^2; end
    end
end
end
