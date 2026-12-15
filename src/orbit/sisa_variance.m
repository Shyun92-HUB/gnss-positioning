function var = sisa_variance(sisa_m)
% SISA_VARIANCE  Galileo 궤도력의 SISA(Signal-In-Space Accuracy, RINEX 에 m 단위)를 궤도·시계 오차 분산 [m²]으로.
%
%   var = sisa_variance(sisa_m)
%
% RTKLIB 2.4.3 과 같은 두 단계 (rinex.c sisa_index → ephemeris.c var_uraeph):
%   1) m → SISA 지수 (Galileo OS SIS ICD 5.1.11)
%        0 ≤ v ≤ 0.5 : floor(v/0.01)            (지수   0~49, 1 cm 간격)
%        0.5 < v ≤ 1 : floor((v-0.5)/0.02) + 50 (지수  50~74, 2 cm 간격)
%        1 < v ≤ 2   : floor((v-1)/0.04) + 75   (지수  75~99, 4 cm 간격)
%        2 < v ≤ 6   : 아래 주의 참고            (지수 100~125, 16 cm 간격)
%        그 밖(음수, > 6 m, NAPA) : 255
%   2) 지수 → 공칭값 σ → 분산 σ²
%        ≤ 49: 0.01·i,  ≤ 74: 0.5 + 0.02·(i-50),  ≤ 99: 1 + 0.04·(i-75),  ≤ 125: 2 + 0.16·(i-100)
%        그 밖(NAPA, "정확도 예측 불가"): σ = 500 m (STD_GAL_NAPA) → 사실상 사용하지 않음
%
% 주의 (RTKLIB 과 맞추기 위한 동작): RTKLIB 2.4.3 의 2 m 초과 구간 식은
%   ((int)(v - 2.0) / 0.16) + 100 으로, 정수 변환이 나눗셈 "앞"에 있다. 그래서 정수 m 단위로 먼저 버림된다.
%   예) v = 3.12 m (자주 쓰이는 값) → ICD 대로면 지수 107 (σ 3.12 m), RTKLIB 은 106 (σ 2.96 m).
%   RTKLIB 과 결과를 맞추려고 같은 식을 쓴다. 분산 차이는 약 10% 로 가중치에만 작게 영향을 준다.
%
% 설계 이유: SISA 는 Galileo 의 궤도·시계 오차 예측값(1σ, URA 와 같은 역할)이다. GPS URA 표를 그대로 쓰면
%   3.12 m 가 URA 지수 1(3.4 m)로 바뀌어 다른 값이 되므로, 시스템별 함수를 따로 둔다.

v = double(sisa_m);
var = nan(size(v));
for k = 1:numel(v)
    x = v(k);
    if isnan(x) || x < 0 || x > 6
        i = 255;
    elseif x <= 0.5
        i = fix(x / 0.01);
    elseif x <= 1.0
        i = fix((x - 0.5) / 0.02) + 50;
    elseif x <= 2.0
        i = fix((x - 1.0) / 0.04) + 75;
    else
        i = fix(fix(x - 2.0) / 0.16) + 100;     % RTKLIB 2.4.3 식 그대로 (주의 참고)
    end
    if i <= 49
        s = i * 0.01;
    elseif i <= 74
        s = 0.5 + (i - 50) * 0.02;
    elseif i <= 99
        s = 1.0 + (i - 75) * 0.04;
    elseif i <= 125
        s = 2.0 + (i - 100) * 0.16;
    else
        s = 500.0;
    end
    var(k) = s^2;
end
end
