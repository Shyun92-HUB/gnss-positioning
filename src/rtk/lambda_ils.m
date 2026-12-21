function [F, s, info, T, Ps] = lambda_ils(a, Q, m, p0)
% LAMBDA_ILS  정수 최소제곱(ILS) 모호정수 결정: LAMBDA 방법 (de Jonge & Tiberius 1996).
%
%   [F, s, info, T, Ps] = lambda_ils(a, Q, m, p0)
%   입력: a  - float 모호정수 (n×1) [cycle]
%         Q  - a 의 공분산 (n×n) [cycle²], 대칭 양의정부호
%         m  - 구할 후보 수 (기본 2: 최적해와 두 번째 해 → ratio 검정)
%         p0 - (선택) 부분 모호정수 결정(PAR)의 성공률 하한. 없거나 0 이면 전체 고정
%   출력: F    - 정수 후보 (k×m), 열 1 이 최적해 (s 가 작은 순). 고정하는 정수는 T·a 에 대한 것
%         s    - 후보별 가중 거리 s_j = (T a − F_j)ᵀ (T Q Tᵀ)⁻¹ (T a − F_j)  (1×m)
%         info - 0 정상, −1 Q 가 양의정부호가 아님, −2 탐색 반복 한도 초과,
%                −3 (PAR) 성공률 p0 를 만족하는 부분집합이 없음
%         T    - 고정하는 정수 조합 (k×n 정수 행렬). 전체 고정이면 단위행렬 (k = n)
%         Ps   - 고정한 부분(전체 고정이면 전체)의 bootstrapping 성공률
%   ratio 검정: s(2)/s(1) ≥ 3 (RTKLIB 기본 thresar) 이면 최적해를 받아들인다.
%
% 부분 모호정수 결정 (PAR, Teunissen et al. 1999; Verhagen 2005):
%   역상관 뒤 z = Zᵀa 의 조건부 분산 D_i (아래 2) 는 대체로 내림차순 → 뒤쪽 성분이 가장 정밀하다.
%   bootstrapping 성공률 (ILS 성공률의 하한, Teunissen 1999):
%       P_s(k..n) = Π_{i=k..n} ( 2Φ(1 / (2√D_i)) − 1 ) = Π erf( 1 / (2√(2 D_i)) )
%   P_s ≥ p0 를 만족하는 가장 긴 꼬리 z_k..z_n 만 고정한다.
%   Q = Lᵀ diag(D) L 에서 L 이 하삼각이므로 꼬리 블록의 공분산은 L(k:n,k:n)ᵀ diag(D(k:n)) L(k:n,k:n)
%   → 같은 L, D 의 꼬리만으로 탐색할 수 있다 (분해·역상관을 다시 할 필요 없음).
%   고정하는 것은 개별 DD 정수가 아니라 정수 조합 z_k..n = Z(:,k:n)ᵀ a (Z 는 unimodular 정수 행렬).
%   설계 이유: 분산이 큰 위성을 하나씩 빼는 방식보다 한 번의 역상관으로 끝나고 (계산량 ≈ 전체 고정),
%   부분집합을 경험적 ratio 가 아니라 모델 기반 성공률로 고른다.
%
% 문제: N̂ = argmin_{N ∈ Zⁿ} (a − N)ᵀ Q⁻¹ (a − N)
%   GNSS float 모호정수는 강하게 상관되어(Q 가 길쭉한 타원체) 직접 탐색하면 후보가 너무 많다.
%
% 알고리즘:
%   1) LᵀDL 분해: Q = Lᵀ diag(D) L  (L: 단위 하삼각, 마지막 행부터 분해)
%   2) 역상관(Z 변환, reduction): 정수 Gauss 변환과 순서 바꿈(permutation)으로
%      z = Zᵀa, Q_z = Zᵀ Q Z 의 상관을 줄이고 D 를 내림차순에 가깝게 만든다.
%      Z 는 정수 행렬이고 |det Z| = 1 (unimodular) → 정수 격자가 그대로 보존된다.
%   3) 탐색: 역상관된 z 공간에서 순차 조건부 최소제곱 (ẑ_k|K = z_k + Σ L(j,k)(ẑ_j − z̃_j)),
%      거리 Σ (ẑ_k|K − z̃_k)² / D_k 가 현재 m 번째 최소값보다 작은 가지만 탐색 (축소하는 타원체)
%   4) 되돌리기: F = Zᵀ⁻¹ E  (E: z 공간 정수 후보)
%
% 설계 이유: RTKLIB lambda.c (T. Takasu, BSD-2) 와 같은 순서로 옮겼다 → RTKLIB 과 같은 후보·ratio.
%   TU Delft 공식 LAMBDA 는 재배포 금지라 직접 구현하고, 받아 둔 경우 테스트에서 교차검증만 한다.
%   Python 이식: 0-기반 인덱스로 같은 루프 (numpy), 반올림은 floor(x + 0.5) 그대로.
% 참고: P. de Jonge, C. Tiberius (1996) The LAMBDA method for integer ambiguity estimation,
%       LGR Series 12, TU Delft;  P.J.G. Teunissen (1995) J. Geodesy 70:65-82;  RTKLIB lambda.c

if nargin < 3 || isempty(m), m = 2; end
if nargin < 4 || isempty(p0), p0 = 0; end
a = a(:);
n = numel(a);
F = zeros(n, m); s = inf(1, m); T = eye(n); Ps = NaN;
Q = (Q + Q') / 2;
[L, D, info] = ld_decomp(Q);
if info ~= 0, return; end
Z = eye(n);
[L, D, Z] = reduction(L, D, Z);
z = Z' * a;                                    % 역상관된 float 모호정수
pk = erf(1 ./ (2 * sqrt(2 * D)));              % 성분별 bootstrapping 성공률 2Φ(1/(2σ_i)) − 1
if p0 <= 0
    Ps = prod(pk);
    [E, s, info] = ils_search(L, D, z, m);
    if info ~= 0, return; end
    F = round(Z' \ E);                         % F = Zᵀ⁻¹ E (Z 가 unimodular 라 정수, 반올림은 수치 오차 제거)
    return
end
% PAR: 뒤에서부터 누적 성공률 cp(k) = Π_{i=k..n} pk(i) ≥ p0 인 가장 작은 k
cp = flipud(cumprod(flipud(pk)));
k = find(cp >= p0, 1, 'first');
if isempty(k), info = -3; F = zeros(0, m); T = zeros(0, n); return; end
idx = k:n;
Ps = cp(k);
[F, s, info] = ils_search(L(idx, idx), D(idx), z(idx), m);
T = round(Z(:, idx)');                         % z_k..n = Z(:,k:n)ᵀ a
end

% ------------------------------------------------------------------------
function [L, D, info] = ld_decomp(Q)
% Q = Lᵀ diag(D) L,  L 단위 하삼각. 마지막 행(i = n)부터 분해 (RTKLIB LD)
n = size(Q, 1);
A = Q; L = zeros(n); D = zeros(n, 1); info = 0;
for i = n:-1:1
    D(i) = A(i, i);
    if D(i) <= 0, info = -1; return; end
    sa = sqrt(D(i));
    L(i, 1:i) = A(i, 1:i) / sa;
    for j = 1:i - 1
        A(j, 1:j) = A(j, 1:j) - L(i, 1:j) * L(i, j);
    end
    L(i, 1:i) = L(i, 1:i) / L(i, i);
end
end

function [L, Z] = gauss(L, Z, i, j)
% 정수 Gauss 변환: L(i, j) 를 |·| ≤ 0.5 로 줄인다 (열 j 에서 열 i 의 μ 배를 뺌)
mu = floor(L(i, j) + 0.5);
if mu ~= 0
    L(i:end, j) = L(i:end, j) - mu * L(i:end, i);
    Z(:, j) = Z(:, j) - mu * Z(:, i);
end
end

function [L, D, Z] = perm(L, D, j, del, Z)
% 이웃한 두 성분 j, j+1 의 순서 바꿈: 조건부 분산 D 를 큰 것이 앞에 오도록
n = numel(D);
eta = D(j) / del;
lam = D(j + 1) * L(j + 1, j) / del;
D(j) = eta * D(j + 1);
D(j + 1) = del;
for k = 1:j - 1
    a0 = L(j, k); a1 = L(j + 1, k);
    L(j, k) = -L(j + 1, j) * a0 + a1;
    L(j + 1, k) = eta * a0 + lam * a1;
end
L(j + 1, j) = lam;
for k = j + 2:n
    t = L(k, j); L(k, j) = L(k, j + 1); L(k, j + 1) = t;
end
t = Z(:, j); Z(:, j) = Z(:, j + 1); Z(:, j + 1) = t;
end

function [L, D, Z] = reduction(L, D, Z)
% 역상관: Gauss 변환 + 순서 바꿈을 D(j) + L(j+1,j)² D(j+1) < D(j+1) 인 동안 반복
n = numel(D);
j = n - 1; k = n - 1;
while j >= 1
    if j <= k
        for i = j + 1:n
            [L, Z] = gauss(L, Z, i, j);
        end
    end
    del = D(j) + L(j + 1, j)^2 * D(j + 1);
    if del + 1e-6 < D(j + 1)
        [L, D, Z] = perm(L, D, j, del, Z);
        k = j; j = n - 1;
    else
        j = j - 1;
    end
end
end

function [zn, s, info] = ils_search(L, D, zs, m)
% 축소 타원체 탐색 (RTKLIB search). zs: 역상관 float, 결과 zn (n×m), s (1×m) 오름차순
n = numel(zs);
LOOPMAX = 10000;
S = zeros(n); dist = zeros(n, 1); zb = zeros(n, 1); z = zeros(n, 1); step = zeros(n, 1);
zn = zeros(n, m); s = inf(1, m);
nn = 0; imax = 1; maxdist = 1e99; info = 0;
k = n;
dist(k) = 0;
zb(k) = zs(k);
z(k) = floor(zb(k) + 0.5); y = zb(k) - z(k); step(k) = sgn(y);
for c = 1:LOOPMAX
    newdist = dist(k) + y^2 / D(k);
    if newdist < maxdist
        if k ~= 1
            k = k - 1;
            dist(k) = newdist;
            S(k, 1:k) = S(k + 1, 1:k) + (z(k + 1) - zb(k + 1)) * L(k + 1, 1:k);
            zb(k) = zs(k) + S(k, k);
            z(k) = floor(zb(k) + 0.5); y = zb(k) - z(k); step(k) = sgn(y);
        else
            if nn < m
                nn = nn + 1;
                if nn == 1 || newdist > s(imax), imax = nn; end
                zn(:, nn) = z; s(nn) = newdist;
            else
                if newdist < s(imax)
                    zn(:, imax) = z; s(imax) = newdist;
                    [~, imax] = max(s);
                end
                maxdist = s(imax);
            end
            z(1) = z(1) + step(1); y = zb(1) - z(1); step(1) = -step(1) - sgn(step(1));
        end
    else
        if k == n, break; end
        k = k + 1;
        z(k) = z(k) + step(k); y = zb(k) - z(k); step(k) = -step(k) - sgn(step(k));
    end
end
if c >= LOOPMAX, info = -2; end
[s, o] = sort(s);
zn = zn(:, o);
end

function v = sgn(x)
% RTKLIB SGN: x ≤ 0 이면 −1, 아니면 1
if x <= 0, v = -1; else, v = 1; end
end
