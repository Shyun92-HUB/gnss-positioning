function s = compare_urbannav(result, gt_file, lever)
% COMPARE_URBANNAV  저장한 측위 결과를 UrbanNav (홍콩이공대) 의 기준 궤적과 비교한다. 측위 프로그램과 별개인 확인용 함수다.
%
%   s = compare_urbannav('results/ex_urban_spp_meta.json')
%   gt_file - 기준 궤적 (UrbanNav_TST_GT_raw.txt),  lever - 기준점에서 본 GNSS 안테나의 위치 [앞, 위] [m]
%   s - .t [s, GPS 주 초], .err (n×3, ENU [m], 안테나 위치 차를 뺀 값), .raw (빼기 전), .n_epoch, .h_med, .h_rms, .h_p95, .u_rms
%
% 기준 궤적은 관성항법 장치(SPAN-CPT)의 위치라 GNSS 안테나와 떨어져 있다. 차가 돌면 그 방향도 돌므로 방위각 ψ (북에서 시계 방향)로 돌려 뺀다.
%   Δ = [a·sinψ, a·cosψ, b]   (a 앞, b 위)
% lever 기본값: 자료의 extrinsic.yaml 에서 "안테나 → IMU" (앞 0.86, 위 −0.31) 와 "IMU 와 SPAN" (위 0.14) 을 읽어
%   안테나가 SPAN 보다 뒤 0.86 m, 위 0.17 m 라고 해석했다. 손으로 잰 값(±0.1 m)이고 부호의 뜻도 문서에 분명하지 않다.
%   그래서 m 수준의 SPP·DGNSS 평가에만 쓰고, cm 수준의 정확도는 이 자료로 판단하지 않는다.
% 관측 시각은 정수 초에서 몇 ms 어긋나 있다. 10 m/s 로 달리면 6 ms 에 6 cm 이므로 기준 궤적을 관측 시각으로 보간한다.
root = fileparts(fileparts(mfilename('fullpath')));
if nargin < 2 || isempty(gt_file), gt_file = fullfile(root, 'data', 'raw', 'urbannav', 'UrbanNav_TST_GT_raw.txt'); end
if nargin < 3, lever = [-0.86, 0.17]; end
fid = fopen(gt_file); if fid < 0, error('compare_urbannav:open', '기준 궤적을 열 수 없습니다: %s', gt_file); end
G = textscan(fid, repmat('%f', 1, 20), 'HeaderLines', 2, 'MultipleDelimsAsOne', true, 'CollectOutput', true); fclose(fid); G = G{1};
R = read_result(result, root); sol = R.sol;
tg = G(:, 2) * 604800 + G(:, 3);
la = (G(:, 4) + G(:, 5) / 60 + G(:, 6) / 3600) * pi / 180; lo = (G(:, 7) + G(:, 8) / 60 + G(:, 9) / 3600) * pi / 180;      % 북위·동경 자료
X = zeros(numel(tg), 3);
for i = 1:numel(tg), X(i, :) = reshape(llh2ecef([la(i), lo(i), G(i, 10)]), 1, 3); end
t = sol.week(:) * 604800 + sol.tow(:);
k = sol.valid(:) & t >= tg(1) & t <= tg(end);
P = interp1(tg - tg(1), X, t(k) - tg(1), 'pchip');
psi = interp1(tg - tg(1), unwrap(G(:, 19) * pi / 180), t(k) - tg(1));
s.t = sol.tow(k);
s.raw = (sol.x(k, :) - P) * rot_ecef2enu(la(1), lo(1))';                  % 몇 km 안이라 첫 점의 ENU 축을 함께 쓴다
s.err = s.raw - [lever(1) * sin(psi), lever(1) * cos(psi), lever(2) * ones(sum(k), 1)];
H = sort(hypot(s.err(:, 1), s.err(:, 2)));
s.n_epoch = numel(t); s.h_med = median(H); s.h_rms = sqrt(mean(H .^ 2)); s.h_p95 = pctl(H, 95); s.u_rms = sqrt(mean(s.err(:, 3) .^ 2));
fprintf('%s: 해 %d / %d epoch, 수평 오차 중앙값 %.2f m, RMS %.2f m, 95%% %.2f m, 수직 RMS %.2f m\n', R.name, numel(H), s.n_epoch, s.h_med, s.h_rms, s.h_p95, s.u_rms);
end
