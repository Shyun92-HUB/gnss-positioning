function var = ura_variance(sva)
% URA_VARIANCE  방송궤도력의 SV accuracy(URA, RINEX 에 m 단위로 기록)를 궤도·시계 오차 분산 [m²]으로.
%
%   var = ura_variance(sva)
%
% RTKLIB 와 같은 방식: RINEX 의 m 값을 URA 지수로 바꾼 뒤(그 값 이상인 첫 표 값),
%   그 지수의 공칭 상한값의 제곱을 분산으로 쓴다.
%   URA 표(IS-GPS-200, 지수 0..14) = [2.4 3.4 4.85 6.85 9.65 13.65 24 48 96 192 384 768 1536 3072 6144] m
%   예) sva = 2.0 → 지수 0 → 2.4 m → 5.76 m²,  sva = 2.8 → 지수 1 → 3.4 m → 11.56 m²
%
% 설계 이유: URA 는 "신호공간 거리오차(SISRE)의 보수적 상한" 이다. 측정 가중치에 더해
%   궤도·시계 오차를 반영한다. 같은 궤도력이라도 생성 프로그램에 따라 2.0/2.8/2.83 m 로
%   다르게 적히므로(nav 교차검증에서 확인), 지수로 바꾸면 결과가 달라질 수 있다는 점에 주의.

tbl = [2.4 3.4 4.85 6.85 9.65 13.65 24 48 96 192 384 768 1536 3072 6144];
var = nan(size(sva));
for k = 1:numel(sva)
    j = find(tbl >= sva(k), 1);
    if isempty(j) || isnan(sva(k)) || sva(k) < 0
        var(k) = 6144^2;
    else
        var(k) = tbl(j)^2;
    end
end
end
