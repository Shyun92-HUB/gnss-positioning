function plot_enu_timeseries(sets, ref, info, file)
% PLOT_ENU_TIMESERIES  ENU 오차(방식별 겹침), 사용 위성 수, DOP 시계열.
%
%   plot_enu_timeseries(sets, ref, info, file)
%   sets - 구조체 배열: name, sol, color   (sol 은 run_positioning / read_sol_csv / read_rtklib_pos)
%   ref  - 기준 ECEF 1×3,  info - title, ref_note, w0, tow0 (시간축 원점),  file - 저장 PNG
% 오차 = 추정 위치 − 이동국 기준 좌표 를 기준점 국지 ENU 로 회전 (enu_errors).
% 축 범위는 세 성분이 같은 단위로 비교되도록 성분별로 따로 두되 0 선을 표시한다.

S = viz_style();
f = figure('Visible', 'off', 'Color', 'w', 'Position', [0 0 1200 1050]);
tl = draw_enu_timeseries(f, sets, ref, info);
title(tl, {info.title, ['위치 오차(ENU) · 위성 수 · DOP — 기준: ' info.ref_note], ...
    '선이 보이지 않는 방식은 뒤에 그린 선과 해가 거의 같아 가려진 것 (차이는 통계표·RTKLIB 차이 그림 참조)'}, ...
    'FontName', S.font, 'FontSize', 12, 'Color', S.ink);
exportgraphics(f, file, 'Resolution', S.dpi);
close(f);
end
