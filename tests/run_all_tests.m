function n_fail = run_all_tests(names)
% RUN_ALL_TESTS  tests/ 의 테스트 함수를 차례로 실행하고 결과를 요약한다.
%
%   run_all_tests()            % 등록된 전체 테스트
%   run_all_tests({'test_time'})% 일부만
%   출력: n_fail - 실패한 테스트 수
%
% 새 모듈을 만들 때마다 아래 목록에 테스트를 추가한다.

if nargin < 1
    names = {'test_time', 'test_coord', 'test_config', 'test_examples', 'test_rinex_nav', 'test_rinex_obs', 'test_orbit', 'test_models', ...
             'test_lsq_synthetic', 'test_spp_lsq_sejn', ...
             'test_ekf_synthetic', 'test_spp_ekf_sejn', 'test_io', 'test_analysis', 'test_rtklib_sejn', ...
             'test_noise_id', 'test_ekf_bias_synthetic', 'test_spp_ekf_bias_sejn', 'test_multistation', 'test_dgnss_basic', 'test_dgnss_rtklib', 'test_dgnss_iono', 'test_bancroft', 'test_dgnss_ekf', 'test_dgnss_dual', 'test_fde', 'test_lambda', 'test_slip', 'test_snr_mask', 'test_rtk_float', 'test_rtk_fix', 'test_antex', 'test_rtk_rtklib', 'test_obs_concat', 'test_rtk_1s', ...
             'test_peph', 'test_sat_ant', 'test_ppp_models', 'test_ppp', 'test_ppp_days', 'test_multi_gnss', 'test_beidou', 'test_glonass', 'test_dgnss_multi', 'test_rtk_multi', 'test_ant_zero_baseline', 'test_compare', 'test_gui', 'test_gui_rtk', 'test_gui_ppp', 'test_gui_days'};
end

n_fail = 0;
for k = 1:numel(names)
    try
        feval(names{k});
        fprintf('PASS  %s\n\n', names{k});
    catch e
        n_fail = n_fail + 1;
        fprintf(2, 'FAIL  %s\n  %s\n\n', names{k}, e.message);
    end
end
fprintf('=== %d / %d 테스트 통과 ===\n', numel(names) - n_fail, numel(names));
end
