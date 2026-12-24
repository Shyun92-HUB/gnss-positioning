function P = gui_plot_fields()
% GUI_PLOT_FIELDS  그래프 설정 창의 항목 표. key 는 plot_opts 의 항목,  type: 'head' 제목 | 'range' 최소·최대 |
%   'dop' DOP 종류 체크 상자 | 'num' 숫자 | 'flag' 체크 상자
c = {
 '',           '시계열',             'head'
 'time',       '시각 [h]',           'range'
 'e',          'E [m]',              'range'
 'n',          'N [m]',              'range'
 'u',          'U [m]',              'range'
 'nsat',       'N_sat',              'range'
 'dop',        'DOP',                'range'
 'dop_lines',  '표시할 DOP',         'dop'
 'line_width', '선 굵기',            'num'
 '',           '수평 산점도',        'head'
 'scatter',    'E, N [m]',           'range'
 'ellipse',    '95% 타원 표시',      'flag'
 '',           '잔차, SNR',          'head'
 'res_code',   '코드 [m]',           'range'
 'rms_code',   '코드 RMS [m]',       'range'
 'res_phase',  '위상 [mm]',          'range'
 'snr',        'SNR [dBHz]',         'range'
};
P = struct('key', c(:, 1), 'label', c(:, 2), 'type', c(:, 3));
end
