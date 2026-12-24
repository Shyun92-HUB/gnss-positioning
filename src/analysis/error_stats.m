function S = error_stats(enu)
% ERROR_STATS  ENU 오차 통계 (평균, 표준편차, RMS, 95% 값, 최대) — E, N, U, 수평, 3D.
%
%   S = error_stats(enu)          % enu: N×3 (NaN 행은 제외)
%   S.<E|N|U|H|D3>.mean / std / rms / p95 / max,  S.n
%
% 정의:
%   RMS = √(mean e²)  (= √(평균² + 표준편차²): 편향과 산포를 모두 포함)
%   95% 값 = |e| 의 95 백분위수 (수평은 √(E²+N²), 3D 는 √(E²+N²+U²))
%   RMS 와 95% 는 분포 가정이 필요 없는 경험적 지표다. 가우시안이면 1차원 95% ≈ 1.96 σ.

ok = all(isfinite(enu), 2);
e = enu(ok, :);
S.n = sum(ok);
lab = {'E', 'N', 'U'};
for k = 1:3
    S.(lab{k}) = one(e(:, k));
end
S.H = one(sqrt(sum(e(:, 1:2).^2, 2)));
S.D3 = one(sqrt(sum(e.^2, 2)));
end

function s = one(x)
s.mean = mean(x);
s.std = std(x);
s.rms = sqrt(mean(x.^2));
s.p95 = pctl(abs(x), 95);
s.max = max([abs(x); NaN]);        % 유효한 해가 하나도 없으면 NaN (max([]) 는 빈 값이라 표를 만들 때 오류가 난다)
end
