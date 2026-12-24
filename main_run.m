function [sol, res, aux, files] = main_run(cfg_file)
% MAIN_RUN  프로그램 진입점: 설정 파일 하나로 측위를 수행하고 결과 파일을 저장한다.
%
%   main_run('config/sejn_spp_lsq.json')
%   main_run('config/sejn_spp_ekf.json')
%   [sol, res, aux, files] = main_run(...)     % 결과를 작업공간에서 바로 쓰고 싶을 때
%
% 흐름: load_config → run_positioning → write_outputs → 요약 출력
% 결과: results/<name>_sol.csv, _res.csv, _meta.json (+ 선택 .pos)

root = setup_paths();
cfg = load_config(cfg_file, root);
sp = signal_plan(cfg);
fprintf('[main_run] %s : mode=%s, estimator=%s, 신호=%s (%s)\n', cfg_file, cfg.mode, cfg.estimator, sp.label, sp.mode);
t0 = tic;
[sol, res, aux] = run_positioning(cfg);
rt = toc(t0);
[files, meta] = write_outputs(sol, res, aux, cfg, rt);

L = summary_lines(meta, aux, files);
fprintf('  %s\n', L{:});
end
