function L = summary_lines(meta, aux, files)
% SUMMARY_LINES  실행 결과 요약 문구 (cell 행). 명령줄(main_run)과 GUI(gnss_gui)가 같은 문구를 쓴다.
%   L = summary_lines(meta, aux, files)      % meta, files: write_outputs 의 출력
S = meta.summary;
L = reshape(aux.avail.lines, 1, []);
L{end + 1} = sprintf('epoch %d, 유효 %d (%.1f%%), 위성 평균 %.1f, 처리 %.1f s', ...
    S.n_epoch, S.n_valid, S.availability_pct, S.ns_mean, S.run_time_s);
if isfield(S, 'ar')               % RTK
    L{end + 1} = sprintf('고정해 %d epoch (%.1f%%), 실수해 %d epoch (%.1f%%)', S.ar.n_fix, S.ar.fix_pct, S.ar.n_float, S.ar.float_pct);
    L{end + 1} = sprintf('고정 후 잔차 검사로 거부 %d epoch, 재시작한 미지정수 %d개', S.ar.n_rejected, S.ar.n_reset);
end
if isfield(meta, 'base')          % DGNSS, RTK
    B = meta.base; t = '';
    if ~isempty(B.baseline_m) && isfinite(B.baseline_m), t = sprintf('기선 %.1f km, ', B.baseline_m / 1e3); end
    L{end + 1} = sprintf('기준국 %s: %s전리층 %s', char(B.marker), t, B.iono);
    if ~isempty(B.note), L{end + 1} = B.note; end
end
L{end + 1} = sprintf('해 없음(무효) %d epoch%s', S.n_invalid, S.invalid_text);
if ~strcmpi(S.fde.method, 'none')
    t = sprintf('위성 단위 이상치 제거(%s): %d epoch 에서 위성 %d개 제외', S.fde.method, S.fde.n_epoch, S.fde.n_excluded);
    if ~isempty(S.fde.text), t = sprintf('%s (%s)', t, S.fde.text); end
    L{end + 1} = t;
end
E = S.enu_error_m;
% 사용자가 넣은 좌표의 출처 이름은 적지 않는다: 어디서 온 값인지 프로그램은 알 수 없다
q = '';
if strcmp(meta.reference.source, 'solution_mean'), q = '(측위해의 평균)'; elseif strcmp(meta.reference.source, 'rinex_header_approx'), q = '(RINEX 헤더의 근사값)'; end
if strcmp(meta.reference.source, 'first_position')
    L{end + 1} = '이동 측위: 정확도를 계산하지 않음';
else
    L{end + 1} = sprintf('이동국 기준 좌표%s 대비 RMS: E %.2f  N %.2f  U %.2f  수평 %.2f m, 수평 95%% %.2f m', ...
    q, E.E.rms, E.N.rms, E.U.rms, E.H.rms, E.H.p95);
    if isfield(S, 'enu_error_after_1h_m')      % PPP
        E = S.enu_error_after_1h_m;
        L{end + 1} = sprintf('처음 1시간을 뺀 RMS: E %.3f  N %.3f  U %.3f  수평 %.3f m, 수평 95%% %.3f m', E.E.rms, E.N.rms, E.U.rms, E.H.rms, E.H.p95);
    end
    if isfield(S, 'ar') && S.ar.n_fix > 0
        E = S.ar.enu_error_fix_m;
        L{end + 1} = sprintf('고정해만의 RMS: E %.3f  N %.3f  U %.3f  수평 %.3f m, 수평 95%% %.3f m', E.E.rms, E.N.rms, E.U.rms, E.H.rms, E.H.p95);
    end
end
if isfield(S, 'ppp'), L{end + 1} = S.ppp.text; end
if isfield(S, 'ppp_est'), L = [L, reshape(cellstr(S.ppp_est), 1, [])]; end      % PPP 가 추정한 상태
fn = fieldnames(files);
for k = 1:numel(fn), L{end + 1} = ['→ ' files.(fn{k})]; end %#ok<AGROW>
end
