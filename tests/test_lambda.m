function test_lambda()
% TEST_LAMBDA  LAMBDA 정수 최소제곱(lambda_ils) 검증.
%
% 1) 정수 a, 작은 Q → 최적해 = a, s₁ = 0
% 2) 전수 탐색과 비교 (n = 2~4, 상관 0.9~0.999 의 길쭉한 Q 포함):
%    s ≤ s₂ 인 모든 정수 N 은 |a_i − N_i| ≤ √(s₂ Q_ii) 상자 안에 있으므로(타원체의 축 투영),
%    그 상자를 전부 계산한 최소 두 해와 LAMBDA 의 두 해가 같아야 한다.
% 3) s_j = (a − F_j)ᵀ Q⁻¹ (a − F_j) 와 일치, 정수 이동 불변: a + k → F + k
% 4) GNSS 와 비슷한 고차원(n = 16, 이중차분 L1/L2 8개 위성): 반올림·bootstrapping 보다 거리가 작거나 같음
% 5) (선택) TU Delft 공식 LAMBDA 가 external/ 에 있으면 같은 입력으로 교차검증

fprintf('test_lambda\n');
root = fileparts(fileparts(mfilename('fullpath')));
rng(5);

% ---- 1) 정수 입력
a = [3; -7; 12];
[F, s] = lambda_ils(a, 0.01 * eye(3) + 0.005, 2);
check(isequal(F(:, 1), a) && s(1) < 1e-20, '정수 float 입력 → 최적해 = 입력, s₁ = 0');

% ---- 2) 전수 탐색 비교
ntest = 0; nok = 0; maxds = 0; rhomax = 0; nbox_max = 0;
for n = 2:4
    for t = 1:40
        [Q, rho] = rand_cov(n, t);
        a = 20 * randn(n, 1);
        [F, s, info] = lambda_ils(a, Q, 2);
        r = ceil(sqrt(s(2) * 1.001 * diag(Q)));
        [Nb, sb, nbox] = brute(a, Q, r);
        ntest = ntest + 1;
        ok = info == 0 && isequal(F(:, 1), Nb(:, 1)) && abs(s(1) - sb(1)) < 1e-8 * max(1, sb(1)) && ...
             abs(s(2) - sb(2)) < 1e-8 * max(1, sb(2));
        nok = nok + ok;
        maxds = max(maxds, max(abs(s - sb)));
        rhomax = max(rhomax, rho); nbox_max = max(nbox_max, nbox);
    end
end
fprintf('  전수 탐색 비교: %d / %d 일치 (n = 2~4, 최대 상관 %.4f, 최대 상자 %d 점), |Δs| 최대 %.1e\n', ...
    nok, ntest, rhomax, nbox_max, maxds);
check(nok == ntest, 'LAMBDA 최적해·두 번째 해가 전수 탐색과 같음');

% ---- 3) s 정의와 정수 이동 불변
[Q, ~] = rand_cov(4, 7);
a = 5 * randn(4, 1);
[F, s] = lambda_ils(a, Q, 3);
sd = arrayfun(@(j) (a - F(:, j))' * (Q \ (a - F(:, j))), 1:3);
k = [3; -11; 250; 7];
[F2, s2] = lambda_ils(a + k, Q, 3);
fprintf('  s 직접 계산과 차 %.1e, 정수 이동 후 후보 차 %d, s 차 %.1e, s 오름차순 %d\n', ...
    max(abs(s - sd)), max(max(abs(F2 - F - k))), max(abs(s2 - s)), issorted(s));
check(max(abs(s - sd)) < 1e-9 && isequal(F2, F + k) && max(abs(s2 - s)) < 1e-6 && issorted(s), ...
    's = (a − F)ᵀQ⁻¹(a − F), a + k → F + k (정수 격자 불변), 후보는 s 오름차순');

% ---- 4) GNSS 형 고차원: 단기선 한 epoch 의 이중차분 L1/L2 float 모호정수 공분산 (합성 기하)
[Qn, an, Nt] = gnss_like_cov();
tic; [F, s, info] = lambda_ils(an, Qn, 2); tl = toc;
fprintf('  GNSS 형: 최적해 = 참값 %d, 반올림 = 참값 %d (float 은 참값 + 잡음 ~ N(0, Q))\n', ...
    isequal(F(:, 1), Nt), isequal(round(an), Nt));
Fr = round(an);
sr = (an - Fr)' * (Qn \ (an - Fr));
Fbs = bootstrap(an, Qn);
sbs = (an - Fbs)' * (Qn \ (an - Fbs));
c = Qn ./ sqrt(diag(Qn) * diag(Qn)');
fprintf('  GNSS 형 n = %d (상관 최대 %.4f, σ %.1f~%.1f cycle): s₁ %.2f, s₂ %.2f, ratio %.2f / 반올림 s %.1f / bootstrapping s %.2f (%.1f ms)\n', ...
    numel(an), max(abs(c(~eye(numel(an))))), sqrt(min(diag(Qn))), sqrt(max(diag(Qn))), s(1), s(2), s(2) / s(1), sr, sbs, 1e3 * tl);
check(info == 0 && s(1) <= sbs + 1e-9 && s(1) <= sr + 1e-9 && s(1) <= s(2), ...
    'GNSS 형 16차원: ILS 거리 ≤ bootstrapping ≤ ... (ILS 가 최적), 정상 종료');

% ---- 5) 공식 LAMBDA 교차검증 (있을 때만)
ext = fullfile(root, 'external');
f = dir(fullfile(ext, '**', 'LAMBDA.m'));
if isempty(f)
    fprintf('  [skip] external/ 에 TU Delft LAMBDA 없음 → 교차검증 생략\n');
else
    fprintf('  TU Delft LAMBDA: %s (교차검증은 받은 버전의 사용법 확인 후 추가)\n', f(1).folder);
end
end

% ========================================================================
function [Q, rho] = rand_cov(n, t)
% 무작위 공분산. 일부는 상관이 매우 큰 길쭉한 타원체 (GNSS float 모호정수와 비슷)
switch mod(t, 4)
    case 0                                    % 약한 상관
        A = randn(n); Q = A * A' / n + 0.1 * eye(n);
    case 1                                    % 상관 ~0.99
        u = randn(n, 1); Q = 4 * (u * u') + 0.05 * eye(n);
    case 2                                    % 상관 ~0.999, 작은 분산
        u = randn(n, 1); Q = 0.5 * (u * u') + 0.002 * eye(n) + 0.001 * diag(rand(n, 1));
    otherwise                                 % 두 방향으로 길쭉
        U = randn(n, 2); Q = U * diag([3, 0.5]) * U' + 0.02 * eye(n);
end
Q = (Q + Q') / 2;
C = Q ./ sqrt(diag(Q) * diag(Q)');
rho = max(abs(C(~eye(n))));
end

function [N, s, nbox] = brute(a, Q, r)
% 상자 [round(a) − r, round(a) + r] 안의 모든 정수점 거리 → 가장 작은 두 개
n = numel(a);
c = round(a);
g = cell(1, n);
for i = 1:n, g{i} = (c(i) - r(i)):(c(i) + r(i)); end
G = cell(1, n);
[G{:}] = ndgrid(g{:});
P = cell2mat(cellfun(@(x) x(:), G, 'uni', 0))';
nbox = size(P, 2);
dlt = a - P;
d = sum(dlt .* (Q \ dlt), 1);
[s, o] = sort(d);
N = P(:, o(1:2)); s = s(1:2);
end

function N = bootstrap(a, Q)
% 정수 bootstrapping (순차 조건부 반올림): 앞 성분을 고정한 조건부 추정을 반올림
n = numel(a);
N = zeros(n, 1);
ac = a; Qc = Q;
for i = 1:n
    N(i) = round(ac(i));
    if i < n
        g = Qc(i + 1:end, i) / Qc(i, i);
        ac(i + 1:end) = ac(i + 1:end) - g * (ac(i) - N(i));
        Qc(i + 1:end, i + 1:end) = Qc(i + 1:end, i + 1:end) - g * Qc(i, i + 1:end);
    end
end
end

function [Qn, an, Nt] = gnss_like_cov()
% 위성 9개(기준 1 + 이중차분 8) × L1/L2 한 epoch: 코드 σ 0.3 m, 위상 σ 3 mm, 위치 미지수 3
%   float 모호정수 공분산 = (위치를 소거한) 정규방정식의 모호정수 블록 역행렬 → 강한 상관
C = gnss_const();
lam = [C.lambda_L1, C.lambda_L2];
ns = 9;
az = linspace(0, 2 * pi, ns + 1)'; az = az(1:ns);
el = [80 60 50 40 35 30 25 20 15]' * pi / 180;
e = [cos(el) .* sin(az), cos(el) .* cos(az), sin(el)];
D = [-ones(ns - 1, 1), eye(ns - 1)];            % 기준 위성 1 과의 이중차분
Gd = D * (-e);                                  % 8×3
nd = ns - 1;
A = []; R = [];
for f = 1:2
    sp = 0.3 ./ sin(el); sf = 0.003 ./ sin(el);
    Ap = [Gd, zeros(nd, 2 * nd)];
    Af = [Gd, zeros(nd, 2 * nd)]; Af(:, 3 + (f - 1) * nd + (1:nd)) = lam(f) * eye(nd);
    A = [A; Ap; Af]; %#ok<AGROW>
    R = blkdiag(R, 2 * D * diag(sp.^2) * D', 2 * D * diag(sf.^2) * D');
end
Nmat = A' * (R \ A);
Qx = inv(Nmat);
Qn = Qx(4:end, 4:end);
Qn = (Qn + Qn') / 2;
Nt = round(100 * randn(2 * nd, 1));
an = Nt + chol(Qn)' * randn(2 * nd, 1);
end
