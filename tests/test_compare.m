function test_compare()
% TEST_COMPARE  compare_results: 답을 아는 가상의 해로 공통 epoch, 통계, 위치 차이, 주의 문구를 확인한다.
ref = [-3110081.533, 4082094.098, 3775023.595];
llh = ecef2llh(ref); R = rot_ecef2enu(llh(1), llh(2));
n = 100;
a = make(ref, R, repmat([1 0 0], n, 1), 0:n - 1);              % A: 동쪽 1 m, epoch 0~99
b = make(ref, R, repmat([0 2 0], n, 1), 50:149);               % B: 북쪽 2 m, epoch 50~149
b.sol.valid(1:10) = false;                                     % B 의 50~59 는 해 없음 → 공통 40개
C = compare_results(a, b);
check(size(C.d, 1) == 40 && max(abs(C.d - [1 -2 0]), [], 'all') < 1e-6, '공통 epoch 40개의 위치 차이 A − B = (1, −2, 0) m');
check(abs(C.R(1).stat.E.rms - 1) < 1e-6 && abs(C.R(2).stat.N.rms - 2) < 1e-6 && C.R(1).stat.n == 40 && C.R(2).stat.n == 40, 'RMS 는 공통 epoch 으로만 계산');
check(abs(C.R(2).avail - 90) < 1e-9 && contains([C.note{:}], '40 epoch'), '유효율은 각자의 전체 epoch 기준, 공통 epoch 수를 알림');
c = b; c.ref = ref + [0.5 0 0];                                % 같은 관측소, 기준 좌표만 0.5 m 다름
D = compare_results(a, c);
check(isequaln(D.R(2).enu, C.R(2).enu) && contains([D.note{:}], 'A 의 좌표로 통일'), '기준 좌표가 조금 다르면 A 의 좌표로 통일');
f = make(ref + [20000 0 0], R, zeros(n, 3), 0:n - 1); f.ref = ref + [20000 0 0];
D = compare_results(a, f);
check(isempty(D.t) && D.R(2).stat.H.rms < 1e-6 && contains([D.note{:}], '관측소가 다름'), '다른 관측소: 각자의 기준으로 계산, 위치 차이는 내지 않음');
g = make(ref, R, repmat([0 0 3], n, 1), 86400 / 30 + (0:n - 1));      % 다음 날
D = compare_results(a, g);
check(isempty(D.t) && D.R(2).stat.n == n && abs(D.R(2).t(1)) < 1e-9 && ~strcmp(D.R(1).day, D.R(2).day), '다른 날짜: 각자의 전체 epoch, 시간축은 그날 0시부터');
f = figure('Visible', 'off'); done = onCleanup(@() close(f));
b.sol.dop = repmat([4 3 1 2.5], n, 1); C = compare_results(a, b);
draw_compare(f, C, 'time', plot_opts(), 'PH'); l = findobj(f, 'Type', 'line', 'DisplayName', 'HDOP', '-function', @(q) numel(q.XData) > 1);      % 점 하나짜리는 범례용
check(numel(l) == 2 && any(arrayfun(@(q) max(q.YData) == 1, l)) && isempty(findobj(f, 'Type', 'line', 'DisplayName', 'VDOP')), 'DOP: 고른 종류만 두 결과 모두 그림');
clf(f); draw_compare(f, C, 'time', plot_opts(), ''); clf(f); draw_compare(f, C, 'side', plot_opts()); m = numel(findobj(f, 'Type', 'axes'));
clf(f); draw_compare(f, C, 'overlay', plot_opts()); p = findobj(f, 'Type', 'scatter');
check(m == 2 && isscalar(findobj(f, 'Type', 'axes')) && numel(p) == 2 && numel(p(1).XData) == 40, '산점도: 한 축에 두 결과의 공통 epoch 40개씩, 나란히는 두 축');
D = compare_results(a, []);
check(isscalar(D.R) && D.R.stat.n == n && isempty(D.note), '결과 하나만');
end

function s = make(ref, R, enu, i)
n = numel(i);
sol = struct('week', 2447 * ones(n, 1), 'tow', 172800 + 30 * i(:), 'x', ref + enu * R, 'Pxyz', permute(repmat(eye(3), 1, 1, n), [3 1 2]), ...
    'ns', 8 * ones(n, 1), 'valid', true(n, 1), 'dop', 2 * ones(n, 4));
s = struct('name', 'x', 'sol', sol, 'ref', ref);
end
