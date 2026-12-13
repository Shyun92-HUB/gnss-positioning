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

fprintf('  %s\n', aux.avail.lines{:});
S = meta.summary;
fprintf('  epoch %d, 유효 %d (%.1f%%), 위성 평균 %.1f, 처리 %.1f s\n', ...
    S.n_epoch, S.n_valid, S.availability_pct, S.ns_mean, rt);
fprintf('  해 없음(무효) %d epoch%s\n', S.n_invalid, S.invalid_text);
if ~strcmpi(S.fde.method, 'none')
    fprintf('  위성 단위 이상치 제거(%s): %d epoch 에서 위성 %d개 제외', S.fde.method, S.fde.n_epoch, S.fde.n_excluded);
    if ~isempty(S.fde.text), fprintf(' (%s)', S.fde.text); end
    fprintf('\n');
end
E = S.enu_error_m;
fprintf('  기준(%s) 대비 RMS: E %.2f  N %.2f  U %.2f  수평 %.2f m, 수평 95%% %.2f m\n', ...
    meta.reference.source, E.E.rms, E.N.rms, E.U.rms, E.H.rms, E.H.p95);
fn = fieldnames(files);
for k = 1:numel(fn)
    fprintf('  → %s\n', files.(fn{k}));
end
end
