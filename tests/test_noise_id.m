function test_noise_id()
% TEST_NOISE_ID  SEJN 하루 데이터로 의사거리 오차를 백색잡음과 위성별 편향으로 나눠 식별한다.
%   EKF 개선(위성별 편향 상태)의 파라미터(white_a/b, σ_b 배율, τ)를 데이터로 정하기 위한 근거.

fprintf('test_noise_id\n');
root = fileparts(fileparts(mfilename('fullpath')));
if ~isfile(fullfile(root, 'data', 'raw', 'daily', 'SEJN00KOR_R_20263350000_01D_30S_MO.crx'))
    fprintf('  [skip] 데이터 없음\n'); return;
end
cfg = load_config('config/sejn_spp_lsq.json', root);
ref = cfg.data.ref_xyz(:)';
E = identify_code_errors(cfg, ref);

fprintf('  고도각   | 백색잡음 σ_w  (n)      | 편향 σ_b(실측)  σ_b(모델)  비 | 잡음 σ(RTKLIB 모델)\n');
for b = 1:numel(E.el_mid)
    fprintf('  %5.1f°   | %6.3f m  (%6d)      | %6.2f m     %6.2f m   %4.2f | %6.2f m\n', E.el_mid(b), ...
        E.sig_w(b), E.n_w(b), E.sig_b(b), E.sig_b_model(b), E.sig_b(b) / E.sig_b_model(b), E.sig_n_model(b));
end
fprintf('  백색잡음 모델 맞춤: σ_w² = a² + b²/sin²el,  a = %.3f m, b = %.3f m  (사이클 슬립 제외 %d)\n', ...
    E.white_a, E.white_b, E.n_slip);
fprintf('  편향 자기상관 (%d 호, 2시간 이상):', E.n_arcs);
for L = [5 10 20 30 60 120] * 60
    fprintf('  %dm %.2f', L / 60, E.acf(E.acf_lag_s == L));
end
fprintf('\n  → 1/e 시정수 τ ≈ %.0f s (%.0f 분)\n', E.tau_s, E.tau_s / 60);

check(all(E.sig_w(isfinite(E.sig_w)) < 1), '백색잡음 σ_w < 1 m (NetR9 C/A 코드 수준)');
check(isfinite(E.tau_s) && E.tau_s > 300, '편향 시정수 > 5분 (시간상관 오차가 존재)');
end
