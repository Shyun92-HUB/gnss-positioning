function p = plot_opts(p)
% PLOT_OPTS  그래프 설정을 검사하고 빠진 항목을 기본값으로 채운다 (설정 파일의 "plot").
%
%   p = plot_opts()       % 기본값
%   p = plot_opts(p)
%   범위(1×2, [] = 자동, 한쪽만 자동이면 그 자리에 NaN = JSON 의 null):
%     time [h],  e, n, u [m],  nsat,  dop              시계열
%     scatter [m] (E, N 축 공통)                       수평 산점도
%     res_code [m], res_phase [mm]                     잔차
%     rms_code [m]                                     코드 잔차의 RMS 막대
%     snr [dBHz]                                       SNR (값과 평균)
% 코드 잔차와 SNR 은 기본 범위를 고정한다: 자동이면 약한 위성도 칸을 꽉 채워 강한 위성과 비슷해 보인다.
%   근거: SPP·DGNSS 하루 결과에서 SNR 33~53 dBHz, 단일 주파수 코드 잔차의 99.8% 가 약 ±2.4 m 안. 벗어난 점은 개수를 적는다 (note_outside).
%   dop_lines - 그릴 DOP ('G','P','H','V' 의 조합),  line_width - 선 굵기,  ellipse - 95% 타원 표시
% 측위 계산에는 쓰지 않는다. 그래서 바꿔도 다시 측위하지 않고 그림만 다시 그리면 된다.
RANGE = {'time', 'e', 'n', 'u', 'nsat', 'dop', 'scatter', 'res_code', 'res_phase', 'rms_code', 'snr'};
d = struct('dop_lines', 'PHV', 'line_width', 1, 'ellipse', true);
for k = 1:numel(RANGE), d.(RANGE{k}) = []; end
d.res_code = [-3 3]; d.rms_code = [0 1.5]; d.snr = [20 60];
if nargin < 1 || isempty(p), p = d; return; end
fn = fieldnames(p);
for k = 1:numel(fn)
    if ~isfield(d, fn{k}), error('plot_opts:key', '그래프 설정에 없는 항목입니다: plot.%s', fn{k}); end
    d.(fn{k}) = p.(fn{k});
end
p = d;
for k = 1:numel(RANGE)
    r = p.(RANGE{k});
    if ~isempty(r)
        if ~isnumeric(r) || numel(r) ~= 2 || any(isinf(r)) || r(1) >= r(2)
            error('plot_opts:range', '그래프 범위 plot.%s 는 [최소 최대] 이고 최소가 최대보다 작아야 합니다.', RANGE{k});
        end
        r = reshape(double(r), 1, 2);
        if all(isnan(r)), r = []; end
    end
    p.(RANGE{k}) = r;
end
p.dop_lines = char(p.dop_lines);
if any(~ismember(p.dop_lines, 'GPHV')), error('plot_opts:dop', 'plot.dop_lines 는 G, P, H, V 의 조합이어야 합니다.'); end
if ~(isscalar(p.line_width) && p.line_width > 0), error('plot_opts:width', 'plot.line_width 는 0 보다 커야 합니다.'); end
p.ellipse = logical(p.ellipse);
end
