function test_config()
% TEST_CONFIG  설정 읽기(load_config): 기본값 로드, 사용자 파일 병합, 잘못된 값 거부

fprintf('test_config\n');
root = fileparts(fileparts(mfilename('fullpath')));

cfg = load_config('');
check(strcmp(cfg.estimator, 'lsq') && cfg.elev_mask_deg == 15 && cfg.ekf.min_sats == 4, ...
    '기본값: estimator=%s, elev_mask=%g°, ekf.min_sats=%d (위성 < 4 이면 해 없음)', cfg.estimator, cfg.elev_mask_deg, cfg.ekf.min_sats);
check(strcmp(cfg.freq_mode, 'single') && strcmp(cfg.signals.G, 'C1C') && cfg.signal_check.min_frac == 0.9 && ...
    strcmp(cfg.signal_check.on_fail, 'warn') && cfg.dgnss.if_var_factor == 3, ...
    '기본값: freq_mode=single, signals.G=C1C, signal_check 0.9/warn, dgnss.if_var_factor=3');
check(strcmp(cfg.fde.method, 'wtest') && strcmp(cfg.fde.trigger, 'always') && cfg.fde.alpha == 0.001 && cfg.fde.max_exclude == 2, ...
    '기본값: fde.method=wtest, trigger=always, alpha=0.001, max_exclude=2');
c2 = load_config('config/sejn_spp_lsq.json', root);
check(strcmp(c2.fde.method, 'none'), 'RTKLIB 비교 기준 SPP 설정(sejn_spp_lsq)은 fde.method=none (RTKLIB RAIM off 와 같은 조건)');

% 임시 사용자 설정: 일부 키만 덮어쓰기 (중첩 struct 병합 확인)
tmp = [tempname '.json'];
fid = fopen(tmp, 'w');
fprintf(fid, '{"estimator":"ekf","ekf":{"dynamics":"static","min_sats":5}}');
fclose(fid);
cfg = load_config(tmp, root);
check(strcmp(cfg.estimator, 'ekf') && strcmp(cfg.ekf.dynamics, 'static') && ...
      cfg.ekf.min_sats == 5 && cfg.ekf.gate_sigma == 5, ...
    '병합: 바꾼 키(estimator, ekf.dynamics, ekf.min_sats)만 바뀌고 ekf.gate_sigma=%g 유지', cfg.ekf.gate_sigma);

% 잘못된 옵션은 에러
fid = fopen(tmp, 'w');
fprintf(fid, '{"estimator":"ukf"}');
fclose(fid);
threw = false;
try
    load_config(tmp, root);
catch e
    threw = strcmp(e.identifier, 'load_config:badValue');
    fprintf('  (에러 메시지) %s\n', e.message);
end
delete(tmp);
check(threw, '지원하지 않는 estimator="ukf" 는 에러로 거부');

% SEJN 검증 설정 파일: RTKLIB 기본 가중치(0.003 m), 첫 EKF 실행은 white 시계
cl = load_config('config/sejn_spp_lsq.json', root);
ce = load_config('config/sejn_spp_ekf.json', root);
check(cl.weight.a == 0.003 && cl.weight.b == 0.003 && cl.weight.eratio == 100 && ...
      ce.weight.a == 0.003 && ce.weight.b == 0.003, ...
    '예시 설정 가중치 a=b=0.003 m, eratio=100 (RTKLIB 기본값과 동일)');
check(strcmp(ce.estimator, 'ekf') && strcmp(ce.ekf.clock_model, 'white') && ce.ekf.h0 == 2e-19, ...
    'sejn_spp_ekf: clock_model=white, 나머지 ekf 키는 기본값 유지(h0=%g)', ce.ekf.h0);
% 이동·정지와 기준 좌표
f = [tempname '.json']; fid = fopen(f, 'w'); fprintf(fid, '{"motion":"kinematic","ekf":{"dynamics":"static"}}'); fclose(fid);
ck = load_config(f, root); delete(f); cs = load_config('', root);
check(strcmp(cs.motion, 'static') && strcmp(ck.ekf.dynamics, 'pv') && strcmp(ck.rtk.dynamics, 'kinematic') && strcmp(ck.ppp.dynamics, 'kinematic'), ...
    '이동 측위면 세 추정기의 이동 모델이 모두 이동으로 고정');
sol = struct('x', [6378137 0 0; 6378139 4 0; 0 0 0], 'valid', [true; true; false]);
[r1, s1] = get_reference(cl, [], sol); cl.data.ref_type = 'mean'; [r2, s2] = get_reference(cl, [], sol); cl.motion = 'kinematic'; [r3, s3] = get_reference(cl, [], sol);
check(isequal(r1, cl.data.ref_xyz(:)') && ~strcmp(s1, 'solution_mean') && isequal(r2, [6378138 2 0]) && strcmp(s2, 'solution_mean') && isequal(r3, sol.x(1, :)) && strcmp(s3, 'first_position'), ...
    '기준 좌표: 입력한 좌표 / 유효한 해의 평균 / 첫 위치 (무효 해는 빼고)');
end
