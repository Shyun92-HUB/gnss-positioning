function test_coord()
% TEST_COORD  좌표 변환(ecef2llh, llh2ecef, rot_ecef2enu, ecef2enu, sat_azel) 검증

fprintf('test_coord\n');
d2r = pi / 180;

% 1) DAEJ 근사 좌표 (정밀값은 나중에 SINEX 에서 읽어 교체)
r_daej = [-3120042.0, 4084614.0, 3764026.0];
llh = ecef2llh(r_daej);
fprintf('  DAEJ 근사좌표 -> 위도 %.6f°, 경도 %.6f°, 타원체고 %.2f m\n', ...
    llh(1) / d2r, llh(2) / d2r, llh(3));
check(llh(1) / d2r > 36.3 && llh(1) / d2r < 36.5 && ...
      llh(2) / d2r > 127.3 && llh(2) / d2r < 127.5 && ...
      llh(3) > 50 && llh(3) < 200, 'DAEJ 위·경도·높이가 대전 부근(36.4°N, 127.4°E, ~100 m)');

% 2) LLH -> ECEF -> LLH 왕복 (극·적도·음의 높이·위성 고도 포함)
rng(2);
N = 2000;
llh0 = [(rand(N,1) * 180 - 90) * d2r, (rand(N,1) * 360 - 180) * d2r, rand(N,1) * 3e7 - 1000];
llh0(1,:) = [ 90 * d2r, 0, 100];     % 북극
llh0(2,:) = [-90 * d2r, 0, 100];     % 남극
llh0(3,:) = [0, 0, 0];               % 적도
r = llh2ecef(llh0);
llh1 = ecef2llh(r);
r1 = llh2ecef(llh1);
err_xyz = max(sqrt(sum((r1 - r).^2, 2)));
check(err_xyz < 1e-6, 'LLH->ECEF->LLH->ECEF 왕복 최대 위치오차 %.2e m (%d 점)', err_xyz, N);
err_h = max(abs(llh1(:,3) - llh0(:,3)));
check(err_h < 1e-6, '왕복 높이 최대오차 %.2e m', err_h);

% 3) 적도·본초자오선 위 점은 (a, 0, 0)
r = llh2ecef([0, 0, 0]);
check(abs(r(1) - 6378137) < 1e-9 && abs(r(2)) < 1e-9 && abs(r(3)) < 1e-9, ...
    '(0°,0°,0 m) -> (a, 0, 0)');

% 4) 회전행렬 직교성, 행렬식 +1
R = rot_ecef2enu(llh(1), llh(2));
check(norm(R * R' - eye(3)) < 1e-14 && abs(det(R) - 1) < 1e-14, ...
    'ENU 회전행렬 직교(R*R''=I), det=+1');

% 5) ENU 축 방향: 기준점에서 높이만 +10 m 바꾼 점은 U = +10
r_up = llh2ecef([llh(1), llh(2), llh(3) + 10]);
enu = ecef2enu(r_up, r_daej);
check(abs(enu(3) - 10) < 1e-6 && norm(enu(1:2)) < 1e-6, ...
    '높이 +10 m -> ENU = [%.1e, %.1e, %.6f]', enu(1), enu(2), enu(3));

% 6) 방위각/고도각: 천정 위성(el=90°), 정북 수평선 위성(az=0, el≈0), 정동 위성(az=90°)
up  = R(3,:); north = R(2,:); east = R(1,:);
rs = [r_daej + 2e7 * up;
      r_daej + 2e7 * north;
      r_daej + 2e7 * east];
[az, el] = sat_azel(rs, r_daej);
check(abs(el(1) - pi/2) < 1e-9, '천정 위성 고도각 %.6f°', el(1) / d2r);
check(abs(az(2)) < 1e-9 && abs(el(2)) < 1e-9, '정북 수평 위성 az=%.6f°, el=%.6f°', az(2)/d2r, el(2)/d2r);
check(abs(az(3) - pi/2) < 1e-9, '정동 위성 az=%.6f°', az(3) / d2r);

% 7) 수신기 위치 미정(원점)일 때 el = 90°
[~, el0] = sat_azel(rs, [0 0 0]);
check(all(el0 == pi/2), '수신기 위치 미정 시 고도각 90°로 처리');

% 8) sat_id
check(isequal(sat_id('G', [1; 32]), [1; 32]) && sat_id('G', 33) == 0 && sat_id('E', 1) == 60, ...
    'sat_id: G01=1, G32=32, G33=0(범위 밖), E01=60');
end
