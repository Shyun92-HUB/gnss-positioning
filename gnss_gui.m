function api = gnss_gui(varargin)
% GNSS_GUI  측위 프로그램 화면: 설정을 고르고, 실행하고, 결과를 본다.
%
%   gnss_gui                              % 빈 설정으로 시작
%   gnss_gui('config/sejn_spp_lsq.json')  % 설정 파일을 열고 시작
%   api = gnss_gui(file, 'off')           % 창을 숨기고 시작 (시험용)
%   출력(선택): api - 화면 동작 함수 핸들: open(file), save(file), set(key, 값), run(), state(), fig,
%                 dlg (설정 창), options(), accept(), cancel()
%
% 흐름: 화면 값 → 사용자 설정(JSON) → load_config → run_positioning → write_outputs → 그림·통계표
% 설계 이유:
%   - 측위 계산은 하지 않고 명령줄(main_run)과 같은 함수를 부른다. 설정도 실제로 JSON 파일로 써서
%     load_config 로 다시 읽으므로, 저장한 설정을 main_run 으로 돌리면 같은 결과가 나온다.
%   - 옵션은 설정 창(팝업)에서 고르고 확인을 눌러야 적용된다. 본 창에는 입력 파일과 설정 요약만 둔다.
%   - 화면 항목은 gui_fields 표에서 만든다. 화면에 없는 고급 설정은 연 파일의 값을 그대로 쓴다.
%   - 기본 MATLAB 의 uifigure 만 쓴다 (툴박스, App Designer 파일 없음).

root = setup_paths();
file0 = ''; vis = 'on';
if nargin >= 1, file0 = varargin{1}; end
if nargin >= 2, vis = varargin{2}; end

F = gui_fields();
SYS = 'GEJCR';                       % 체크 상자 순서
% 기본값에서 바꾼 것을 표시하고 '기본값으로' 가 되돌리는 항목: 처리 옵션만 (파일, 좌표, 측위 방식, 신호는 자료마다 다르므로 뺀다)
OPT = ismember({F.group}, {'보정과 검사', '미지정수', '사이클 슬립', '필터'}) | ismember({F.key}, {'elev_mask_deg', 'snr_mask_dbhz', 'snr_mask2_dbhz'});
CORE = ismember({F.group}, {'위성과 신호', '측위 방식', '보정과 검사'}) | ismember({F.key}, {'rtk.ar_enable', 'rtk.ar_mode', 'rtk.ar_subset', 'rtk.ar_ratio'});
CORE = CORE & ~ismember({F.key}, {'rtk.iono_auto_km', 'rtk.trop_auto_km'});      % 본 창 요약에 늘 보이는 항목. 나머지는 바꿨을 때만
c0 = load_config('', root); DV = cell(1, numel(F));       % 기본값 (화면 값 형식)
for k = 1:numel(F), DV{k} = to_screen(F(k), cfg_get(c0, F(k).key)); end
app = struct('user', struct(), 'file', '', 'order', 'G', 'w0', [], 'cfg', [], 'plot', plot_opts(), 'plot0', plot_opts(), 'result', [], 'resB', [], 'dopc', 'P', 'info', [], 'err', '', 'ex', []);
S = viz_style();

% ---------------- 화면 틀
scr = get(groot, 'ScreenSize');
sz = [min(1240, scr(3) - 80), min(880, scr(4) - 120)];
fig = uifigure('Name', 'GNSS 측위', 'Visible', vis, 'Color', 'w', ...
    'Position', [max(20, (scr(3) - sz(1)) / 2), max(50, (scr(4) - sz(2)) / 2), sz]);
g = uigridlayout(fig, [3 2], 'RowHeight', {34, '1x', 120}, 'ColumnWidth', {420, '1x'}, 'BackgroundColor', 'w');

bar = uigridlayout(g, [1 6], 'ColumnWidth', {90, '1x', 110, 110, 110, 100}, 'Padding', 0, 'BackgroundColor', 'w');
bar.Layout.Row = 1; bar.Layout.Column = [1 2];
uibutton(bar, 'Text', '설정', 'ButtonPushedFcn', @(~, ~) guard(@open_options));
h.gp = uigridlayout(bar, [1 3], 'ColumnWidth', {'1x', 0, 0}, 'Padding', 0, 'BackgroundColor', 'w');       % 파일 이름, 진행 글, 진행 막대 (실행 중에만)
h.file = uilabel(h.gp, 'Text', '새 설정');
h.pt = uilabel(h.gp, 'Text', '', 'HorizontalAlignment', 'right', 'FontColor', S.ink2);
h.pb = uigridlayout(h.gp, [1 2], 'ColumnWidth', {'0.001x', '1x'}, 'ColumnSpacing', 0, 'Padding', [0 12 0 12], 'BackgroundColor', 'w');
uilabel(h.pb, 'Text', '', 'BackgroundColor', [0.10 0.40 0.75]); uilabel(h.pb, 'Text', '', 'BackgroundColor', [0.88 0.90 0.92]);
uibutton(bar, 'Text', '그래프 설정', 'ButtonPushedFcn', @(~, ~) guard(@open_plot));
uibutton(bar, 'Text', '그림 저장', 'ButtonPushedFcn', @(~, ~) guard(@pick_figure));
uibutton(bar, 'Text', '결과 폴더', 'ButtonPushedFcn', @(~, ~) guard(@open_folder));
h.run = uibutton(bar, 'Text', '실행', 'FontWeight', 'bold', 'FontColor', 'w', ...
    'BackgroundColor', [0.10 0.40 0.75], 'ButtonPushedFcn', @(~, ~) guard(@press_run));

h.w = cell(numel(F), 1); h.row = cell(numel(F), 1); h.xyz = cell(numel(F), 1); h.parts = cell(numel(F), 1); h.sys = struct();
MAIN = {'입력 파일', '출력 파일'};         % 첫 화면에 두는 묶음. 나머지 묶음은 설정 창의 탭이 된다
% ---------------- 왼쪽: 입력 파일, 결과 이름, 현재 설정 요약
im = ismember({F.group}, MAIN);
ib = find(im & ismember({F.key}, {'data.base_obs', 'data.sp3', 'data.clk', 'data.bia', 'data.antex'}));      % 방식에 따라 쓰는 파일 (기준국, PPP 의 정밀 제품, 안테나 모델): 한 묶음으로 만들어 쓰는 것만 보인다 (pack_files)
im(ib) = false;
ifl = find(strcmp({F.type}, 'flag'));       % 출력 파일 체크 상자: 따로 묶어 촘촘하게 놓는다
nm = sum(im) - numel(ifl) + numel(MAIN) + 1;      % 방식별 파일 묶음은 한 줄
left = uigridlayout(g, [nm + 3, 3], 'ColumnWidth', {120, '1x', 50}, 'RowSpacing', 5, 'Scrollable', 'on', ...
    'RowHeight', [repmat({24}, 1, nm), {24 * numel(ifl), 24, '1x'}], 'BackgroundColor', 'w');
left.Layout.Row = [2 3]; left.Layout.Column = 1;
r = 0;
for ig = 1:numel(MAIN)
    r = r + 1;
    put(uilabel(left, 'Text', MAIN{ig}, 'FontWeight', 'bold'), r, 1);
    if ig == 1
        gx = put(uigridlayout(left, [1 2], 'ColumnWidth', {'1x', 110}, 'Padding', 0, 'BackgroundColor', 'w'), r, [2 3]);
        uilabel(gx, 'Text', '');
        uibutton(gx, 'Text', '파일 모두 비우기', 'Tooltip', '입력 파일 칸을 모두 비운다. 설정 창의 좌표와 다른 설정은 그대로 둔다', 'ButtonPushedFcn', @(~, ~) guard(@clear_files));
    end
    for k = setdiff(find(strcmp({F.group}, MAIN{ig})), [ifl ib])
        r = r + 1;
        make_row(left, k, r);
        r = h.row{k}(end);
    end
    if ig == 1
        r = r + 1; h.rb = r; rb = 0;
        h.gb = put(uigridlayout(left, [numel(ib) 3], 'ColumnWidth', {120, '1x', 50}, 'RowSpacing', 5, 'Padding', 0, 'BackgroundColor', 'w'), r, [1 3]);
        for k = ib
            rb = rb + 1;
            make_row(h.gb, k, rb);
            rb = h.row{k}(end);
        end
    end
end
go = put(uigridlayout(left, [numel(ifl), 2], 'ColumnWidth', {'1x', 110}, 'RowHeight', repmat({24}, 1, numel(ifl)), ...
    'RowSpacing', 0, 'Padding', 0, 'BackgroundColor', 'w'), r + 1, [1 3]);
for j = 1:numel(ifl), make_flag(go, ifl(j), j); end
put(uilabel(left, 'Text', '현재 설정', 'FontWeight', 'bold'), r + 2, [1 3]);
h.now = put(uihtml(left), r + 3, [1 3]);

% ---------------- 설정 창 (팝업): 묶음마다 탭 하나. 미리 만들어 숨겨 두고 '설정' 을 누르면 보인다
groups = setdiff(unique({F.group}, 'stable'), MAIN, 'stable');
h.on = true(1, numel(F)); h.used = h.on;      % 지금 방식에서 보이는 항목, 실제로 쓰는 항목 (refresh)
dw = [560 min(600, scr(4) - 160)]; nrow = 1 + 3 * strcmp({F.type}, 'xyz') - strcmp({F.key}, 'snr_mask2_dbhz');      % 항목이 차지하는 줄 수: 좌표는 네 줄, 둘째 주파수의 SNR 마스크는 첫째와 같은 줄
opt_on = false;                     % 설정 창이 열려 있는지. 열려 있는 동안 그림은 열기 전의 이동국 기준 좌표를 쓴다
dlg = uifigure('Name', '설정', 'Visible', 'off', 'Color', 'w', 'Position', [100 100 dw], ...
    'CloseRequestFcn', @(~, ~) guard(@cancel_options));
fig.CloseRequestFcn = @(~, ~) close_all();
gd = uigridlayout(dlg, [2 1], 'RowHeight', {'1x', 32}, 'BackgroundColor', 'w');
h.tabs = uitabgroup(gd);
for ig = 1:numel(groups)
    ks = find(strcmp({F.group}, groups{ig}));
    tb = uitab(h.tabs, 'Title', groups{ig}, 'BackgroundColor', 'w'); h.tab(ig) = tb;
    ng = sum(nrow(ks));
    gg = uigridlayout(tb, [ng + 2, 3], 'ColumnWidth', {165, '1x', 50}, 'RowSpacing', 8, 'Scrollable', 'on', ...
        'RowHeight', [repmat({26}, 1, ng + 1), {'1x'}], 'BackgroundColor', 'w');
    for j = 1:numel(ks), make_row(gg, ks(j), 1 + sum(nrow(ks(1:j - 1)))); end
    if any(strcmp({F(ks).key}, 'snr_mask2_dbhz')), join_snr(gg); end
    lb = put(uilabel(gg, 'Text', ''), ng + 2, [1 3]);     % 남는 행이 비어 있으면 위 행들이 벌어져 그려진다 (R2023a)
    if ig == 1               % 측위 방식 탭: 기준국 좌표 확인 (show_main)
        lb.WordWrap = 'on'; lb.VerticalAlignment = 'top'; h.bchk = lb;
    end
end
gb = uigridlayout(gd, [1 6], 'ColumnWidth', {100, 90, 100, '1x', 70, 70}, 'Padding', 0, 'BackgroundColor', 'w');
uibutton(gb, 'Text', '파일 불러오기', 'ButtonPushedFcn', @(~, ~) guard(@pick_open));
uibutton(gb, 'Text', '파일로 저장', 'ButtonPushedFcn', @(~, ~) guard(@pick_save));
uibutton(gb, 'Text', '기본값으로', 'Tooltip', '지금 방식의 처리 옵션(고도각 마스크, 보정과 검사, 미지정수, 사이클 슬립, 필터)을 처음 값으로 되돌린다. 파일, 좌표, 측위 방식, 신호는 그대로 둔다', 'ButtonPushedFcn', @(~, ~) guard(@reset_opts));
uilabel(gb, 'Text', '');
uibutton(gb, 'Text', '취소', 'ButtonPushedFcn', @(~, ~) guard(@cancel_options));
uibutton(gb, 'Text', '확인', 'FontWeight', 'bold', 'ButtonPushedFcn', @(~, ~) guard(@accept_options));
seen = struct('key', '', 'approx', nan(1, 3));      % 마지막으로 헤더를 읽은 기준국 파일 (base_check)
snap = [];                          % 설정 창을 연 시점의 상태 (취소하면 되돌림)

% ---------------- 오른쪽: 결과,  아래: 로그
% 맨 위 줄은 결과 A(실행하면 여기에 들어간다)와 B. 하나만 있으면 그것을, 둘 다 있으면 모든 탭이 둘을 함께 보여 준다 (비교 탭을 따로 두지 않는다)
right = put(uigridlayout(g, [2 1], 'RowHeight', {134, '1x'}, 'RowSpacing', 4, 'Padding', 0, 'BackgroundColor', 'w'), 2, 2);
gr = put(uigridlayout(right, [5 5], 'RowHeight', {36, 36, 24, 0, 26}, 'ColumnWidth', {46, '1x', 76, 64, 90}, 'RowSpacing', 4, 'ColumnSpacing', 6, ...
    'Padding', 0, 'BackgroundColor', 'w'), 1, 1);
for j = 1:2
    put(uilabel(gr, 'Text', ['결과 ' char('A' + j - 1)], 'FontWeight', 'bold', 'FontColor', S.series(j, :)), j, 1);
    h.rn(j) = put(uilabel(gr, 'Text', '(없음)', 'FontColor', S.ink2), j, 2);
    put(uibutton(gr, 'Text', '불러오기', 'Tooltip', '저장한 결과를 측위 없이 바로 본다', 'ButtonPushedFcn', @(~, ~) guard(@() pick_result(j))), j, 3);
    put(uibutton(gr, 'Text', '비우기', 'Tooltip', '화면에서만 비운다. 저장한 결과 파일은 지우지 않는다', 'ButtonPushedFcn', @(~, ~) guard(@() clear_res(j))), j, 4);
end
put(uibutton(gr, 'Text', 'A ↔ B', 'Tooltip', 'A 와 B 의 자리를 바꾼다. 한쪽이 비어 있으면 그쪽으로 옮겨진다', 'ButtonPushedFcn', @(~, ~) guard(@swap_ab)), 1, 5);
put(uibutton(gr, 'Text', '모두 비우기', 'Tooltip', 'A 와 B 를 화면에서 비운다. 저장한 결과 파일은 지우지 않는다', 'ButtonPushedFcn', @(~, ~) guard(@() clear_res(1:2))), 2, 5);
% 오차의 기준: 그림과 표의 오차 = 측위한 위치 − 이동국 기준 좌표. 모든 결과에 설정 창의 이동국 기준 좌표 하나를 쓴다 (불러온 결과도 같음)
gq = put(uigridlayout(gr, [1 2], 'ColumnWidth', {60, '1x'}, 'ColumnSpacing', 6, 'Padding', 0, 'BackgroundColor', 'w'), 3, [1 5]);
h.rh = uilabel(gq, 'Text', '[알림]', 'FontWeight', 'bold', 'Visible', 'off');
h.rt = uilabel(gq, 'Text', '', 'FontColor', S.ink2);
h.cnote = put(uilabel(gr, 'Text', '', 'FontColor', S.ink2), 4, [1 5]);
% 분석 구간: 모든 탭과 표가 이 구간의 epoch 만으로 다시 계산된다 (cut_result). 결과를 보는 방법이라 설정 파일에는 저장하지 않는다
gk = put(uigridlayout(gr, [1 9], 'ColumnWidth', {62, 80, 64, 10, 80, 64, 46, 70, '1x'}, 'ColumnSpacing', 6, 'Padding', 0, 'BackgroundColor', 'w'), 5, [1 5]);
uilabel(gk, 'Text', '분석 구간', 'FontWeight', 'bold', 'Tooltip', '시각은 GPST');
q = {'날짜 (년-월-일, GPST)', '시각 (시:분:초, GPST)'};
h.rd(1) = uieditfield(gk, 'text', 'Tooltip', ['시작 ' q{1}]); h.ra(1) = uieditfield(gk, 'text', 'Tooltip', ['시작 ' q{2}]); uilabel(gk, 'Text', '~', 'HorizontalAlignment', 'center');
h.rd(2) = uieditfield(gk, 'text', 'Tooltip', ['종료 ' q{1}]); h.ra(2) = uieditfield(gk, 'text', 'Tooltip', ['종료 ' q{2}]);
h.rgb(1) = uibutton(gk, 'Text', '적용', 'Tooltip', '이 구간의 epoch 만으로 모든 그래프와 통계를 다시 계산한다. 측위는 다시 하지 않는다', 'ButtonPushedFcn', @(~, ~) guard(@apply_range));
h.rgb(2) = uibutton(gk, 'Text', '전체 시간', 'Tooltip', '처음부터 끝까지로 되돌린다', 'ButtonPushedFcn', @(~, ~) guard(@all_range));
h.rq = uilabel(gk, 'Text', '');
rng_s = [];                         % 고른 구간 [시작, 종료] [s]: org 의 원점부터 잰 시각. 빈 값 = 전체 시간
org = struct('day0', [], 'off', '');      % 시간축의 원점 (align_days), 시간대가 겹치지 않아 B 를 그리지 않을 때의 안내
tabs = put(uitabgroup(right, 'SelectionChangedFcn', @(~, ~) guard(@show_tab)), 2, 1);
stale = false(1, 6);                % 다시 그려야 하는데 보이지 않아 미뤄 둔 탭
PT = {'시계열', '수평 산점도', '위성별 잔차', '위성별 SNR', '스카이플롯', '미지정수', '사이클 슬립', 'PPP 추정값'}; PN = {'timeseries', 'scatter', 'residuals', 'snr', 'skyplot', 'ambiguity', 'slips', 'ppp'};
for k = 1:numel(PT)
    h.rtab(k) = uitab(tabs, 'Title', PT{k}, 'BackgroundColor', 'w');
    gt = uigridlayout(h.rtab(k), [2 1], 'RowHeight', {0, '1x'}, 'RowSpacing', 0, ...
        'Padding', 4, 'BackgroundColor', 'w');
    h.pan(k) = put(uipanel(gt, 'BorderType', 'none', 'BackgroundColor', 'w'), 2, 1);
    if k == 1                       % 그릴 DOP. 비교할 때는 앞에 겹치기·차이 고르기
        gt.RowHeight{1} = 28;
        h.g1 = put(uigridlayout(gt, [1 7], 'ColumnWidth', {0, 34, 62, 62, 62, 62, '1x'}, 'Padding', 0, 'ColumnSpacing', 6, 'BackgroundColor', 'w'), 1, 1);
        h.vt = uidropdown(h.g1, 'Items', {'A 와 B 겹치기', '위치 차이 A − B'}, 'ItemsData', {'time', 'diff'}, 'Visible', 'off', 'ValueChangedFcn', @(~, ~) guard(@() draw('time')));
        uilabel(h.g1, 'Text', 'DOP');
        nm = {'GDOP', 'PDOP', 'HDOP', 'VDOP'};
        for j = 1:4, h.dop(j) = uicheckbox(h.g1, 'Text', nm{j}, 'ValueChangedFcn', @(~, ~) guard(@pick_dop)); end
    elseif k == 2                   % 비교할 때만 보이는 줄
        h.gt2 = gt;
        gc = put(uigridlayout(gt, [1 2], 'ColumnWidth', {150, '1x'}, 'Padding', 0, 'BackgroundColor', 'w'), 1, 1);
        h.vh = uidropdown(gc, 'Items', {'한 그래프에 겹치기', '나란히'}, 'ItemsData', {'overlay', 'side'}, 'ValueChangedFcn', @(~, ~) guard(@() draw('scatter')));
    elseif k == 3 || k == 4         % 볼 위성과 가로축 고르기 (잔차와 SNR 탭이 같은 선택을 쓴다)
        j = k - 2;
        gt.RowHeight{1} = 26;
        gc = put(uigridlayout(gt, [1 10], 'ColumnWidth', {36, 104, 26, 26, 44, 76, 120 - 40 * (k == 3), 126 + 34 * (k == 3), 126 - 66 * (k == 3), 50}, 'Padding', 0, 'ColumnSpacing', 5, 'BackgroundColor', 'w'), 1, 1);
        uilabel(gc, 'Text', '위성');
        h.rsat(j) = uidropdown(gc, 'Items', {'전체'}, 'ValueChangedFcn', @(q, ~) guard(@() pick_sat(q.Value)));
        uibutton(gc, 'Text', '◀', 'Tooltip', '앞 위성', 'ButtonPushedFcn', @(~, ~) guard(@() step_sat(-1)));
        uibutton(gc, 'Text', '▶', 'Tooltip', '다음 위성', 'ButtonPushedFcn', @(~, ~) guard(@() step_sat(1)));
        uilabel(gc, 'Text', '가로축', 'HorizontalAlignment', 'right');
        h.rby(j) = uidropdown(gc, 'Items', {'고도각', '시간'}, 'ItemsData', {'el', 'time'}, 'ValueChangedFcn', @(q, ~) guard(@() pick_by(q.Value)));
        h.vr(j) = uidropdown(gc, 'Items', {'한 그래프에 겹치기', '나란히'}, 'ItemsData', {'overlay', 'side'}, 'Visible', 'off', 'ValueChangedFcn', @(q, ~) guard(@() pick_over(q.Value)));
        if k == 4                   % 수신기와 주파수
            h.sr = put(uidropdown(gc, 'Items', {'이동국'}, 'ItemsData', {'rover'}, 'Visible', 'off', 'Tooltip', '어느 수신기의 SNR 을 볼지. 둘을 겹쳐 보는 것은 결과가 하나일 때만', 'ValueChangedFcn', @(~, ~) guard(@() draw('resid'))), 1, 7);
            h.sf = put(uidropdown(gc, 'Items', {'주파수 1'}, 'ItemsData', 1, 'Visible', 'off', 'Tooltip', 'SNR 을 볼 주파수', 'ValueChangedFcn', @(~, ~) guard(@() draw('resid'))), 1, 8);
            h.vr(j).Layout.Column = 9;
        else                        % RTK 의 잔차: 실수해 또는 고정해
            h.rk = put(uidropdown(gc, 'Items', {'실수해', '고정해'}, 'ItemsData', {'float', 'fix'}, 'Visible', 'off', 'ValueChangedFcn', @(~, ~) guard(@() draw('resid'))), 1, 7);
            h.vr(j).Layout.Column = 8;
        end
        h.sl(j) = put(uicheckbox(gc, 'Text', '슬립', 'Value', true, 'Visible', 'off', 'Tooltip', '사이클 슬립 시각을 세로선으로 표시 (위성 하나를 고르고 가로축이 시간일 때)', 'ValueChangedFcn', @(q, ~) guard(@() pick_slip(q.Value))), 1, 10 - (k == 3));
    elseif k == 7                   % 슬립을 볼 수신기
        gt.RowHeight{1} = 26; h.gt7 = gt;
        gc = put(uigridlayout(gt, [1 3], 'ColumnWidth', {50, 140, '1x'}, 'Padding', 0, 'ColumnSpacing', 5, 'BackgroundColor', 'w'), 1, 1);
        uilabel(gc, 'Text', '수신기');
        h.sw = uidropdown(gc, 'Items', {'이동국·기준국', '이동국', '기준국'}, 'ItemsData', {'all', 'rover', 'base'}, 'ValueChangedFcn', @(~, ~) guard(@() draw('slip')));
    elseif k == 5                   % 시각 옮기기와 재생
        gt.RowHeight{1} = 48;
        gc = put(uigridlayout(gt, [1 6], 'ColumnWidth', {64, 28, '1x', 28, 92, 118}, 'Padding', [0 0 6 0], 'ColumnSpacing', 8, 'BackgroundColor', 'w'), 1, 1);
        h.play = uibutton(gc, 'Text', '재생', 'ButtonPushedFcn', @(~, ~) guard(@toggle_play));
        uibutton(gc, 'Text', '◀', 'Tooltip', '한 epoch 앞', 'ButtonPushedFcn', @(~, ~) guard(@() step_sky(-1)));
        h.sld = uislider(gc, 'Limits', [0 24], 'MinorTicks', [], 'ValueChangingFcn', @(~, e) guard(@() seek_sky(e.Value)), ...
            'ValueChangedFcn', @(q, ~) guard(@() seek_sky(q.Value)));
        uibutton(gc, 'Text', '▶', 'Tooltip', '한 epoch 뒤', 'ButtonPushedFcn', @(~, ~) guard(@() step_sky(1)));
        h.speed = uidropdown(gc, 'Items', {'1분/초', '10분/초', '30분/초', '1시간/초'}, 'ItemsData', [1 10 30 60], 'Value', 30, 'Tooltip', '재생 빠르기: 1초에 지나가는 시간');
        h.trail = uidropdown(gc, 'Items', {'자취 전체', '자취 1시간', '자취 없음'}, 'ItemsData', {'all', 'recent', 'none'}, ...
            'ValueChangedFcn', @(~, ~) guard(@set_trail));
    end
end
vw = struct('R', {{}}, 'id', [], 'info', {{}}, 'C', [], 'all', {{[], []}}, 'opt', [], 'ref', [], 'rng', []);      % 그리고 있는 결과와 그 자리(1 = A, 2 = B), 시간축 정보, 비교 계산 (compare_results)
h.tl = cell(1, numel(PT));          % 탭 순서대로 그림 (저장용). 빈 셀 = 아직 그리지 않음
sky = struct('sk', {{}}, 'idx', {{}}, 't', [], 'i', 1, 'now', 0, 'timer', [], 'clock', []);      % 스카이플롯: 결과마다의 자료와 epoch 번호, 시각 [h], 지금 epoch, 재생 시각 [h]·타이머
lock = struct('on', false, 'todo', {{}}, 'seek', [], 'close', false);      % 그리기 잠금 (draw 참고)
job = struct('on', false, 'stop', false, 'close', false, 'wait', false, 'stage', '', 'i', 0, 'n', 0, 't', [], 't0', []);      % 실행 중인 측위 (do_run)
P = gui_plot_fields();
pdlg = []; make_plot_dialog();
t2 = uitab(tabs, 'Title', '요약', 'BackgroundColor', 'w'); h.rtab(end + 1) = t2;
set(h.rtab(6:8), 'Parent', []);     % 미지정수 탭은 RTK, 사이클 슬립 탭은 RTK·PPP, PPP 추정값 탭은 PPP 결과가 있을 때만 (show_extra)
gs = uigridlayout(t2, [5 2], 'RowHeight', {0, 0, 0, 150, '1x'}, 'ColumnWidth', {'1x', 0}, 'Scrollable', 'on', 'BackgroundColor', 'w');
set(t2, 'AutoResizeChildren', 'off', 'SizeChangedFcn', @(~, ~) fit_summary());
h.gs = gs;                          % 첫 줄에 A, B, B − A 의 표 (하나면 한 줄). 둘째 줄은 PPP 의 추정값, 비교할 때는 셋째 줄에 A 와 B 의 설정 차이, 요약 글은 A 와 B 를 나란히
h.ct = put(uitable(gs, 'RowName', {}, 'ColumnName', {'', 'E RMS', 'N RMS', 'U RMS', '수평 RMS', '3D RMS', '수평 95%', '유효 해 [%]', 'N_sat', 'PDOP'}, ...
    'ColumnWidth', [{52}, repmat({'1x'}, 1, 9)]), 1, [1 2]);
for j = 1:2
    h.table(j) = put(uitable(gs, 'ColumnName', {'오차 [m]', '평균', '표준편차', 'RMS', '95%', '최대'}, 'RowName', {}, 'ColumnWidth', {88, '1x', 70, '1x', '1x', '1x'}), 4, j);
end
for j = 1:2, h.sum(j) = put(uitextarea(gs, 'Editable', 'off'), 5, j); end
ge = put(uigridlayout(gs, [2 1], 'RowHeight', {'1x', 18}, 'RowSpacing', 2, 'Padding', 0, 'BackgroundColor', 'w'), 2, [1 2]);      % PPP 추정값 (show_est)
h.et = put(uitable(ge, 'RowName', {}, 'ColumnName', {}), 1, 1); h.en = put(uilabel(ge, 'Text', '', 'FontColor', [0.35 0.35 0.35]), 2, 1);
h.dt = put(uitable(gs, 'RowName', {}, 'ColumnName', {'설정 차이', 'A', 'B'}, 'ColumnWidth', {200, '1x', '1x'}), 3, [1 2]);
h.log = uitextarea(g, 'Editable', 'off');
h.log.Layout.Row = 3; h.log.Layout.Column = 2;

load_file(file0);
if nargout > 0
    api = struct('fig', fig, 'open', @(f) guard(@() load_file(f)), 'save', @(f) guard(@() save_file(f)), ...
        'set', @set_value, 'run', @() guard(@do_run), 'press', @() h.run.ButtonPushedFcn(h.run, []), 'job', @get_job, 'state', @get_state, ...
        'read', @read_screen, 'xyz', @get_xyz, 'flip', @(k) guard(@() flip_xyz(find(strcmp({F.key}, k)))), ...
        'dms', @(k) guard(@() flip_dms(find(strcmp({F.key}, k)))), 'type_xyz', @type_xyz, 'enabled', @(k) logical(h.w{strcmp({F.key}, k)}.Enable), 'items', @(k) h.w{strcmp({F.key}, k)}.Items, ...
        'load', @(f) guard(@() load_result(f)), 'load_b', @(f) guard(@() load_b(f)), 'swap', @() guard(@swap_ab), 'clear_b', @() guard(@() clear_res(2)), 'clear', @() guard(@() clear_res(1:2)), 'clear_files', @() guard(@clear_files), 'cmp', @get_cmp, 'range', @set_range, 'range_all', @() guard(@all_range), 'tab', @set_tab, 'sky', @get_sky, 'seek', @(t) guard(@() seek_sky(t)), 'play', @() guard(@toggle_play), 'view', @set_view, ...
        'plot_open', @() guard(@open_plot), 'plot_set', @type_plot, 'pdlg', pdlg, 'dlg', dlg, 'options', @() guard(@open_options), 'defaults', @() guard(@reset_opts), 'tabs', @() {h.tabs.Children.Title}, 'accept', @() guard(@accept_options), 'cancel', @() guard(@cancel_options));
end

% ======================================================================== 화면 만들기
    function w = put(w, row, col)
        w.Layout.Row = row; w.Layout.Column = col;
    end

    function make_row(left, k, row)
        if strcmp(F(k).type, 'xyz'), make_xyz(left, k, row); return; end
        h.row{k} = row;
        f = F(k);
        if startsWith(f.key, 'signals.')          % 시스템 체크 상자 + 관측 코드
            s = f.key(end);
            lab = uicheckbox(left, 'Text', f.label, 'ValueChangedFcn', @(~, ~) refresh());
            h.sys.(s) = lab;
        else
            lab = uilabel(left, 'Text', f.label);
        end
        put(lab, row, 1);
        switch f.type
            case {'enum', 'bool'}
                w = uidropdown(left, 'Items', f.items, 'ItemsData', f.vals, 'ValueChangedFcn', @(~, ~) picked(f.key));
            case 'codes'                          % 자주 쓰는 조합을 고르거나 직접 입력
                w = uidropdown(left, 'Items', f.items, 'Editable', 'on', 'ValueChangedFcn', @(~, ~) refresh());
            case 'num'
                w = uieditfield(left, 'numeric', 'Limits', f.vals, 'ValueChangedFcn', @(~, ~) refresh());
            case 'text'
                w = uieditfield(left, 'text', 'ValueChangedFcn', @(~, ~) refresh());
            otherwise
                w = uieditfield(left, 'text', 'ValueChangedFcn', @(~, ~) refresh());
        end
        w.Tooltip = f.tip; lab.Tooltip = f.tip;
        h.w{k} = w; h.parts{k} = {lab, w};
        if strcmp(f.type, 'file')
            put(w, row, 2);
            b = uibutton(left, 'Text', '찾기', 'ButtonPushedFcn', @(~, ~) guard(@() pick_file(k)));
            put(b, row, 3);
            h.parts{k}{3} = b;
        else
            put(w, row, [2 3]);
        end
    end

    function make_flag(gp, k, row)
        % 저장할 파일 하나: 체크 상자(파일 이름)와 설명. 고르지 않으면 회색 (다시 고를 수 있게 잠그지는 않는다)
        h.row{k} = row;
        h.w{k} = put(uicheckbox(gp, 'Text', '', 'Tooltip', F(k).tip, 'ValueChangedFcn', @(~, ~) refresh()), row, 1);
        h.parts{k} = {h.w{k}, put(uilabel(gp, 'Text', F(k).items{1}, 'Tooltip', F(k).tip), row, 2)};
    end

    function picked(key)
        % 목록에서 고른 뒤: 정지 측위로 RTK, PPP 를 하면 그 이동 모델도 정지로 바꾼다. 불러온 설정 파일의 값은 바꾸지 않는다
        if any(strcmp(key, {'mode', 'motion'})) && any(strcmp(now_val('mode'), {'rtk', 'ppp'})) && strcmp(now_val('motion'), 'static')
            h.w{strcmp({F.key}, [now_val('mode') '.dynamics'])}.Value = 'static';
        end
        refresh();
    end

    function v = now_val(key)
        v = h.w{strcmp({F.key}, key)}.Value;
    end

    function reset_opts()
        for q = find(OPT & h.on), h.w{q}.Value = DV{q}; end
        refresh();
    end

    function join_snr(gg)
        % SNR 마스크: 한 줄에 두 칸 (앞 = 첫 주파수, 뒤 = 둘째 주파수). 칸마다 어느 주파수인지 앞에 적는다
        a = find(strcmp({F.key}, 'snr_mask_dbhz')); b = find(strcmp({F.key}, 'snr_mask2_dbhz'));
        gx = put(uigridlayout(gg, [1 4], 'ColumnWidth', {'fit', '1x', 'fit', '1x'}, 'ColumnSpacing', 8, 'Padding', 0, 'BackgroundColor', 'w'), h.row{a}, [2 3]);
        lb = h.parts{b}{1}; lb.Text = '둘째 주파수'; lb.Parent = gx; h.w{a}.Parent = gx; h.w{b}.Parent = gx;
        put(uilabel(gx, 'Text', '첫 주파수', 'Tooltip', F(a).tip), 1, 1); put(h.w{a}, 1, 2); put(lb, 1, 3); put(h.w{b}, 1, 4);
        h.parts{a} = {h.parts{a}{1}, gx};
    end

    function lock_rtk(one)
        % RTK: 다른 선택 때문에 결과에 영향이 없는 칸을 잠근다 (바꿔도 달라지지 않는 옵션을 시험하지 않게)
        st = strcmp(now_val('rtk.dynamics'), 'static'); ar = strcmp(now_val('rtk.ar_enable'), 'on');
        io = now_val('rtk.iono'); tr = now_val('rtk.trop_est');
        ion = strcmp(io, 'est') || (strcmp(io, 'auto') && ~one);          % 자동은 이중 주파수에서만 추정한다 (state_map)
        lock_field('rtk.dynamics', strcmp(now_val('motion'), 'static'));
        lock_field('rtk.iono_auto_km', strcmp(io, 'auto') && ~one);
        lock_field('rtk.trop_auto_km', strcmp(tr, 'auto'));
        for q = {'rtk.std_iono', 'rtk.prn_iono'}, lock_field(q{1}, ion); end
        for q = {'rtk.std_trop', 'rtk.prn_trop'}, lock_field(q{1}, ~strcmp(tr, 'none')); end
        lock_field('rtk.q_pos_static', st);
        for q = {'ekf.q_acc_h', 'ekf.q_acc_v', 'ekf.init_sigma_vel'}, lock_field(q{1}, ~st); end
        for q = {'rtk.ar_mode', 'rtk.ar_subset', 'rtk.ar_ratio', 'rtk.ar_elmask_deg', 'rtk.ar_min_amb', 'rtk.fix_res_thres'}, lock_field(q{1}, ar); end
        lock_field('rtk.ar_subset_p0', ar && strcmp(now_val('rtk.ar_subset'), 'success_rate'));
        for q = {'rtk.hold_min_fix', 'rtk.hold_var'}, lock_field(q{1}, ar && strcmp(now_val('rtk.ar_mode'), 'fix_and_hold')); end
        lock_field('rtk.bds_geo_igso_ar', h.sys.C.Value && ion);           % '측위에서 빼기' 는 고정을 꺼도 영향이 있다
        sm = now_val('rtk.slip_method');                                   % GF, MW, LLI 확인은 이중 주파수에서만
        lock_field('rtk.slip_gf_m', ~one && ~strcmp(sm, 'lli'));
        lock_field('rtk.slip_mw_k', ~one && any(strcmp(sm, {'turboedit', 'gf_mw'})));
        lock_field('rtk.slip_lli', ~one && any(strcmp(sm, {'turboedit', 'gf'})));
    end

    function lock_ppp()
        % PPP: 이동 모델과 시스템 수에 따라 쓰지 않는 칸을 잠근다
        st = strcmp(now_val('ppp.dynamics'), 'static'); many = sum(arrayfun(@(s) h.sys.(s).Value, SYS)) > 1;
        lock_field('ppp.dynamics', strcmp(now_val('motion'), 'static'));
        lock_field('ppp.q_pos_static', st); lock_field('ppp.std_pos_kin', ~st);
        for q = {'ppp.std_isb0', 'ppp.prn_isb'}, lock_field(q{1}, many); end
    end

    function pack_files(on)
        % 방식에 따라 쓰는 파일 칸을 위로 모으고, 묶음의 높이를 보이는 줄 수에 맞춘다
        q = [ib(on(ib)), ib(~on(ib))];
        for rw = 1:numel(q)
            h.row{q(rw)} = rw;
            for m = 1:numel(h.parts{q(rw)}), h.parts{q(rw)}{m}.Layout.Row = rw; end
        end
        n = sum(on(ib)); h.gb.Visible = n > 0; left.RowHeight{h.rb} = max(0, 31 * n - 5);
    end

    function refresh()
        % 측위 방식에 맞는 항목만 보이고, 고르지 않은 시스템의 코드 칸은 잠근다
        mode = h.w{strcmp({F.key}, 'mode')}.Value;
        iq = strcmp({F.key}, 'freq_mode');        % 지원하지 않는 조합은 고를 수 없게 한다 (load_config 의 규칙)
        if strcmp(mode, 'spp'), h.w{iq}.Value = 'single'; elseif strcmp(mode, 'ppp'), h.w{iq}.Value = 'dual'; end
        fixed = any(strcmp(mode, {'spp', 'ppp'}));
        noglo = any(strcmp(mode, {'rtk', 'ppp'}));
        if noglo, h.sys.R.Value = false; end
        onv = arrayfun(@(f) isempty(f.modes) || any(strcmp(mode, f.modes)), F(:)');
        onv(strcmp({F.key}, 'data.antex')) = (strcmp(mode, 'rtk') && ~strcmp(now_val('rtk.ant_corr'), 'none')) || ...
            (strcmp(mode, 'ppp') && (strcmp(now_val('ppp.sat_ant'), 'on') || ~strcmp(now_val('ppp.ant_corr'), 'none')));
        onv(strcmp({F.key}, 'data.bia')) = strcmp(mode, 'ppp') && ~strcmp(now_val('ppp.osb'), 'off');
        if ~isequal(onv, h.on), h.on = onv; pack_rows(); pack_files(onv); show_tabs(); end
        for q = 1:numel(F)
            on = onv(q);
            for m = 1:numel(h.parts{q}), h.parts{q}{m}.Visible = on; end
            gp = h.parts{q}{1}.Parent;
            if ~strcmp(F(q).type, 'flag') && nrow(q) > 0, gp.RowHeight(h.row{q}) = {26 * on}; end
            if startsWith(F(q).key, 'signals.')
                h.w{q}.Enable = h.sys.(F(q).key(end)).Value;
                [v, it] = gui_fit_codes(h.w{q}.Value, F(q).items, h.w{iq}.Value, strcmp(mode, 'dgnss'));
                h.w{q}.Items = it; h.w{q}.Value = v;
            end
        end
        h.w{iq}.Enable = ~fixed;
        % 다른 선택 때문에 쓰지 않게 된 항목은 잠그고 설정 요약에서도 뺀다: LSQ 의 EKF 이동 모델, 이중 주파수의 전리층
        one = strcmp(h.w{iq}.Value, 'single');
        kin = strcmp(h.w{strcmp({F.key}, 'motion')}.Value, 'kinematic');
        if kin, h.w{strcmp({F.key}, 'ekf.dynamics')}.Value = 'pv'; h.w{strcmp({F.key}, 'rtk.dynamics')}.Value = 'kinematic'; h.w{strcmp({F.key}, 'ppp.dynamics')}.Value = 'kinematic'; end       % load_config 와 같은 규칙
        lock_field('ekf.dynamics', ~kin && strcmp(h.w{strcmp({F.key}, 'estimator')}.Value, 'ekf'));
        lock_field('data.ref_type', ~kin);
        lock_field('data.ref_xyz', ~kin && strcmp(h.w{strcmp({F.key}, 'data.ref_type')}.Value, 'input'));
        lock_field('snr_mask2_dbhz', ~one);
        lock_field('dgnss.iono', one);
        q = strcmp({F.key}, 'dgnss.iono'); it = F(q).items; v = h.w{q}.Value;       % 잠긴 이유를 칸에 적는다. 글자만 바꾸고 값(auto 등)은 그대로 둔다
        if ~one, it(:) = {'무전리층 조합으로 소거'}; end
        h.w{q}.Items = it; h.w{q}.Value = v;
        lock_field('dgnss.iono_auto_km', one && strcmp(h.w{strcmp({F.key}, 'dgnss.iono')}.Value, 'auto'));
        lock_rtk(one); lock_ppp(); mark_changed();
        h.sys.R.Enable = ~noglo;
        show_main();
    end

    function mark_changed()
        % 기본값에서 바꾼 옵션은 이름을 파란 굵은 글씨로 (잠겨서 쓰지 않는 것은 뺀다)
        for q = find(OPT)
            on = changed(q); h.parts{q}{1}.FontWeight = 'normal'; h.parts{q}{1}.FontColor = S.ink;
            if on, h.parts{q}{1}.FontWeight = 'bold'; h.parts{q}{1}.FontColor = [0.10 0.40 0.75]; end
        end
    end

    function tf = changed(q)
        tf = OPT(q) && h.on(q) && h.used(q) && ~isequal(h.w{q}.Value, DV{q});
    end

    function show_tabs()
        % 지금 방식에 항목이 없는 탭은 뺀다. 뒤쪽 탭부터 비므로 다시 붙여도 순서가 유지된다
        for gi = 1:numel(groups)
            on = any(h.on & strcmp({F.group}, groups{gi}));
            if on && isempty(h.tab(gi).Parent), h.tab(gi).Parent = h.tabs; elseif ~on, h.tab(gi).Parent = []; end
        end
    end

    function lock_field(key, on)
        n = strcmp({F.key}, key); h.used(n) = on;
        for m = 1:numel(h.parts{n}), h.parts{n}{m}.Enable = on; end
        h.w{n}.Enable = on;
        if ~isempty(h.xyz{n}), h.xyz{n}.dms.Enable = on && ~strcmp(h.xyz{n}.form, 'xyz'); end      % 각도 표기는 경위도일 때만 (show_xyz)
    end

    function pack_rows()
        % 설정 창의 탭마다 보이는 항목을 위로 모은다 (숨긴 줄도 줄 간격은 남아 중간이 벌어지기 때문)
        for gi = 1:numel(groups)
            n = find(strcmp({F.group}, groups{gi}));
            n = [n(h.on(n)), n(~h.on(n))];
            rw = 1;
            for q = n(nrow(n) > 0)
                h.row{q} = rw:rw + nrow(q) - 1;
                if isempty(h.xyz{q})
                    for m = 1:numel(h.parts{q}), h.parts{q}{m}.Layout.Row = rw; end
                else
                    x = h.xyz{q}; x.head.Layout.Row = rw; x.bar.Layout.Row = rw; h.w{q}.Layout.Row = rw;
                    for m = 1:3, x.lab(m).Layout.Row = rw + m; x.ed(m).Layout.Row = rw + m; end
                end
                rw = rw + nrow(q);
            end
        end
    end

    function d = baseline_km()     % 화면에 넣은 두 좌표 사이의 거리. 하나라도 비었거나 잘못됐으면 NaN
        d = NaN; if ~h.used(strcmp({F.key}, 'data.ref_xyz')), return; end      % 이동국 기준 좌표를 쓰지 않으면 이동국의 위치를 아직 모른다
        [p, ok1] = gui_xyz_split('xyz', h.w{strcmp({F.key}, 'data.ref_xyz')}.Value);
        [b, ok2] = gui_xyz_split('xyz', h.w{strcmp({F.key}, 'data.base_xyz')}.Value);
        if ok1 && ok2, d = norm(str2double(p) - str2double(b)) / 1e3; end
    end

    function [note, info] = base_check()
        % 기준국 파일이나 좌표를 넣는 즉시 헤더의 근사 좌표와 견준다. note: 100 m 넘게 다를 때의 알림,  info: 설정 창에 적을 확인 결과
        note = ''; info = '';
        q = strcmp({F.key}, 'data.base_obs'); if ~h.on(q), return; end
        [p, ok] = gui_xyz_split('xyz', h.w{strcmp({F.key}, 'data.base_xyz')}.Value); p = str2double(p);
        f = strtrim(strsplit(h.w{q}.Value, ';')); f = cellfun(@full, f(~cellfun(@isempty, f)), 'UniformOutput', false);
        if ~ok || any(isnan(p)) || isempty(f) || ~all(cellfun(@isfile, f)), return; end      % 덜 넣었으면 기다린다. 없는 파일은 실행할 때 알린다
        t = cellfun(@dir, f); t = strjoin([f, compose('%.8f', [t.datenum])], '|');
        if ~strcmp(t, seen.key)        % 화면을 고칠 때마다 다시 읽지 않는다
            seen.approx = cell2mat(cellfun(@read_rinex_approx, f(:), 'UniformOutput', false)); seen.key = t;
        end
        d = vecnorm(seen.approx - p(:)', 2, 2); [d, m] = max(d);        % 파일이 여러 개면 가장 먼 것 (다른 관측소의 파일이 섞인 경우)
        if isnan(d), info = '기준국 관측 파일의 헤더에 근사 좌표가 없어 기준국 좌표를 확인할 수 없습니다.'; return; end
        [~, note] = base_xyz_check(p, seen.approx(m, :));
        info = note; if isempty(note), info = sprintf('기준국 좌표 확인: 기준국 관측 파일 헤더의 근사 좌표와 %.1f m 차이', d); end
    end

    function D = describe()
        % 본 창의 설정 요약: 지금 방식에서 실제로 쓰는 설정 창 항목만
        D = struct('head', {{}}, 'sys', {cell(0, 2)}, 'item', {cell(0, 3)}, 'wide', {cell(0, 2)}, 'warn', base_check());
        mode = h.w{strcmp({F.key}, 'mode')}.Value;
        for q = 1:numel(F)
            f = F(q);
            if any(strcmp(f.group, MAIN)) || ~h.on(q) || ~h.used(q) || strcmp(f.key, 'data.ref_type') || ~(CORE(q) || changed(q)), continue; end
            v = h.w{q}.Value;
            if any(strcmp(f.type, {'enum', 'bool'})), v = f.items{strcmp(f.vals, v)}; elseif strcmp(f.type, 'num'), v = sprintf('%g', v); end
            if strcmp(f.key, 'snr_mask2_dbhz'), continue; end                  % 첫 주파수와 한 칸에 적는다
            if any(strcmp(f.key, {'mode', 'estimator'}))
                D.head{end + 1} = v;
            elseif strcmp(f.type, 'xyz')
                if isempty(v), v = '없음'; if strcmp(f.key, 'data.ref_xyz'), v = '비어 있음 → 측위해의 평균 좌표'; end, end
                D.wide(end + 1, :) = {f.label, v};
            elseif strcmp(f.type, 'codes')
                if h.sys.(f.key(end)).Value, D.sys(end + 1, :) = {f.label, v}; end
            else
                if strcmp(f.key, 'dgnss.iono') && strcmp(h.w{q}.Value, 'auto')       % 자동 판단의 결과를 미리 보여 준다
                    d = baseline_km(); v = '자동';
                    if d >= h.w{strcmp({F.key}, 'dgnss.iono_auto_km')}.Value, v = '자동 → Klobuchar'; elseif ~isnan(d), v = '자동 → 보정 안 함'; end
                end
                if strcmp(f.key, 'rtk.iono') && strcmp(h.w{q}.Value, 'auto')
                    d = baseline_km(); v = '자동';
                    if strcmp(now_val('freq_mode'), 'single') || d < now_val('rtk.iono_auto_km'), v = '자동 → 추정 안 함'; elseif ~isnan(d), v = '자동 → 추정'; end
                end
                if strcmp(f.key, 'ppp.osb') && strcmp(h.w{q}.Value, 'auto')
                    v = '자동 → 보정 안 함 (파일 없음)'; if ~isempty(strtrim(now_val('data.bia'))), v = '자동 → 보정'; end
                end
                c = changed(q);
                if strcmp(f.key, 'snr_mask_dbhz')                  % 첫 주파수 / 둘째 주파수
                    q2 = strcmp({F.key}, 'snr_mask2_dbhz'); x = h.w{q}.Value; if h.used(q2), x(2) = h.w{q2}.Value; c = c || changed(q2); end
                    t = compose('%g', x); t(x == 0) = {'끔'}; v = t{1};
                    if numel(x) == 2 && any(x > 0), v = sprintf('첫째 %s / 둘째 %s', t{:}); end
                end
                D.item(end + 1, :) = {f.label, v, c};
            end
        end
        if strcmp(h.w{strcmp({F.key}, 'motion')}.Value, 'kinematic'), D.wide = [{'이동국 기준 좌표', '쓰지 않음 (이동 측위는 정확도를 계산하지 않음)'}; D.wide];
        elseif strcmp(h.w{strcmp({F.key}, 'data.ref_type')}.Value, 'mean'), D.wide = [{'이동국 기준 좌표', '측위해의 평균 좌표'}; D.wide];
        end
        if any(strcmp(mode, {'dgnss', 'rtk'})) && h.used(strcmp({F.key}, 'data.ref_xyz'))           % 좌표를 바꿔 넣거나 같은 좌표를 두 번 넣은 실수가 실행 전에 보이게
            d = baseline_km(); v = '좌표를 넣으면 표시'; if ~isnan(d), v = sprintf('%.1f km', d); end
            D.item = [{'기선 길이', v, false}; D.item];
        end
    end

    function show_main()
        h.now.HTMLSource = gui_summary_html(describe());
        [note, info] = base_check(); h.bchk.Text = info;
        h.bchk.FontColor = S.ink2; if ~isempty(note), h.bchk.Text = ['[알림] ' info]; h.bchk.FontColor = [0.70 0.15 0.12]; end
        nmf = strtrim(h.w{strcmp({F.key}, 'output.name')}.Value);
        if isempty(nmf)                    % write_outputs 와 같은 기본 이름
            nmf = [h.w{strcmp({F.key}, 'mode')}.Value '_' h.w{strcmp({F.key}, 'estimator')}.Value];
        end
        for q = ifl
            h.w{q}.Text = [nmf F(q).label];
            col = [0.62 0.62 0.62]; if h.w{q}.Value, col = S.ink; end
            for m = 1:2, h.parts{q}{m}.FontColor = col; end
        end
    end

% ======================================================================== 좌표 입력 (XYZ ↔ 경위도)
    function make_xyz(left, k, row)
        % 첫 줄: 이름과 변환 버튼, 다음 세 줄: 칸 하나씩. 설정에 쓰는 값은 숨긴 칸 h.w{k} ("X, Y, Z") 에 둔다.
        %   변환 버튼은 보이는 모양만 바꾼다 → 여러 번 눌러도 저장되는 좌표가 반올림으로 달라지지 않는다.
        f = F(k);
        h.row{k} = row:row + 3;
        lab = put(uilabel(left, 'Text', f.label, 'Tooltip', f.tip), row, 1);
        h.w{k} = put(uieditfield(left, 'text', 'Visible', 'off'), row, 1);
        x.form = 'xyz'; x.geo = 'llh';           % geo: 경위도로 볼 때의 각도 표기 ('llh' 도 | 'dms' 도분초)
        gx = put(uigridlayout(left, [1 2], 'ColumnWidth', {'1x', 110}, 'ColumnSpacing', 6, 'Padding', 0, 'BackgroundColor', 'w'), row, [2 3]);
        x.btn = uibutton(gx, 'Text', '', 'ButtonPushedFcn', @(~, ~) guard(@() flip_xyz(k)));
        x.dms = uibutton(gx, 'Text', '', 'Tooltip', 'DD: 소수 도 (36.522213°), DMS: 도분초 (36° 31'' 19.968"). 경위도일 때만 바꿀 수 있다', 'ButtonPushedFcn', @(~, ~) guard(@() flip_dms(k)));
        x.head = lab; x.bar = gx;
        h.parts{k} = {lab, x.btn, x.dms};
        for m = 1:3
            x.lab(m) = put(uilabel(left, 'Text', '', 'HorizontalAlignment', 'right'), row + m, 1);
            x.ed(m) = put(uieditfield(left, 'text', 'ValueChangedFcn', @(~, ~) guard(@() edit_xyz(k))), row + m, [2 3]);
            h.parts{k} = [h.parts{k}, {x.lab(m), x.ed(m)}];
        end
        h.xyz{k} = x;
        show_xyz(k);
    end

    function show_xyz(k)
        x = h.xyz{k};
        if strcmp(x.form, 'xyz')
            t = {'X [m]', 'Y [m]', 'Z [m]'}; x.btn.Text = '경위도·타원체고로 변환';
        else
            t = {'위도 [DD]', '경도 [DD]', '타원체고 [m]'}; x.btn.Text = 'XYZ 로 변환';
            if strcmp(x.form, 'dms'), t(1:2) = {'위도 [DMS]', '경도 [DMS]'}; end
        end
        x.dms.Enable = ~strcmp(x.form, 'xyz');               % 각도 표기는 경위도일 때만 바꿀 수 있다
        if strcmp(x.geo, 'dms'), x.dms.Text = 'DMS → DD'; else, x.dms.Text = 'DD → DMS'; end
        p = gui_xyz_split(x.form, h.w{k}.Value);
        for m = 1:3, x.lab(m).Text = t{m}; x.ed(m).Value = p{m}; end
    end

    function edit_xyz(k)
        x = h.xyz{k};
        p = arrayfun(@(q) q.Value, x.ed, 'UniformOutput', false);
        % 첫 칸에 세 값을 한꺼번에 붙여 넣은 경우. 경위도에서는 빈칸으로 나누지 않는다 ("36 31 19.9" 는 도분초 한 값)
        if strcmp(x.form, 'xyz'), sep = '[,\s]+'; else, sep = '\s*[,\t]\s*'; end
        q = regexp(strtrim(p{1}), sep, 'split');
        if numel(q) == 3 && all(~cellfun(@isempty, q))
            p = q;
            for m = 1:3, x.ed(m).Value = p{m}; end
        end
        h.w{k}.Value = strjoin(p, ', ');                      % 아래에서 오류가 나도 옛 좌표가 남지 않게 먼저 넣는다
        [h.w{k}.Value, p] = gui_xyz_join(x.form, p);
        for m = 1:3, x.ed(m).Value = p{m}; end
        show_main();                                          % 요약의 기선 길이
        redraw_ref();
    end

    function check_xyz(k)
        [~, ok] = gui_xyz_split('xyz', h.w{k}.Value);
        if ~ok, error('gui:value', '%s: 좌표 세 칸을 바르게 채운 뒤 변환해 주세요.', F(k).label); end
    end

    function flip_xyz(k)           % XYZ ↔ 경위도
        check_xyz(k);
        if strcmp(h.xyz{k}.form, 'xyz'), h.xyz{k}.form = h.xyz{k}.geo; else, h.xyz{k}.form = 'xyz'; end
        show_xyz(k);
    end

    function flip_dms(k)           % 도 ↔ 도분초
        check_xyz(k);
        if strcmp(h.xyz{k}.geo, 'llh'), h.xyz{k}.geo = 'dms'; else, h.xyz{k}.geo = 'llh'; end
        h.xyz{k}.form = h.xyz{k}.geo;
        show_xyz(k);
    end

% ======================================================================== 설정 창
    function open_options()
        take_snap();
        p = fig.Position;           % 본 창 가운데에 띄운다
        dlg.Position = [p(1:2) + (p(3:4) - dw) / 2, dw];
        opt_on = true;
        dlg.WindowStyle = 'modal';  % 설정 창을 닫기 전에는 본 창을 누를 수 없다
        dlg.Visible = vis;
    end

    function take_snap()
        snap = struct('app', app, 'w', read_screen(), 'file', h.file.Text);
    end

    function accept_options()
        % 형식·신호 조합만 여기서 검사한다. 입력 파일이 있어야 하는 검사는 실행할 때 (파일은 본 창에서 고름)
        cfg = gui_apply(app.cfg, F, read_screen(), app.w0);
        signal_plan(cfg);
        refresh();
        hide_options(); redraw_ref();
        say('설정을 바꿨습니다. 실행을 누르면 적용됩니다.');
    end

    function cancel_options()
        app = snap.app; h.file.Text = snap.file;
        write_screen(snap.w); write_plot(app.plot);
        hide_options(); redraw_ref();
    end

    function hide_options()
        opt_on = false;
        dlg.WindowStyle = 'normal';
        dlg.Visible = 'off';
        if strcmp(vis, 'on'), figure(fig); end
    end

    function close_all()
        if lock.on, lock.close = true; return; end      % 그리는 중이면 다 그린 뒤에 닫는다
        if job.on, job.close = true; stop_run(); return; end        % 측위 중이면 멈춘 뒤에 닫는다 (do_run)
        stop_sky();
        delete(pdlg); delete(dlg); delete(fig);
    end

% ======================================================================== 화면 값 ↔ 설정
    function w = read_screen()
        w.val = cellfun(@(q) q.Value, h.w, 'UniformOutput', false);
        on = SYS(arrayfun(@(s) h.sys.(s).Value, SYS));
        % 설정 파일의 시스템 순서를 지킨다 (첫 시스템이 수신기 시계의 기준). 새로 켠 시스템은 뒤에 붙인다
        w.systems = [app.order(ismember(app.order, on)), on(~ismember(on, app.order))];
    end

    function write_screen(w)
        for q = 1:numel(F)
            h.w{q}.Value = w.val{q};
            if ~isempty(h.xyz{q}), show_xyz(q); end
        end
        for s = SYS, h.sys.(s).Value = any(w.systems == s); end
        refresh();
    end

    function set_value(key, v)
        % 시험용: 화면 값을 직접 바꾼다. key = 'systems' 이면 v = 'GE' 형식
        if strcmp(key, 'systems')
            for s = SYS, h.sys.(s).Value = any(v == s); end
        else
            iq = find(strcmp({F.key}, key));
            h.w{iq}.Value = v;
            if ~isempty(h.xyz{iq}), show_xyz(iq); end
        end
        picked(key); guard(@redraw_ref);
    end

    function a = get_state()
        a = app;       % @() app 로 넘기면 창을 만든 시점의 값이 복사되므로 함수로 읽는다
    end

    function x = get_xyz(key)      % 익명 함수로 두면 h 의 옛 사본을 돌려준다
        x = h.xyz{strcmp({F.key}, key)};
    end

    function type_xyz(key, p)      % 시험용: 좌표 칸에 손으로 넣은 것과 같은 동작
        k = find(strcmp({F.key}, key));
        for m = 1:3, h.xyz{k}.ed(m).Value = p{m}; end
        guard(@() edit_xyz(k));
    end

    function type_plot(key, v)     % 시험용: 그래프 설정 칸에 넣고 '적용' 을 누른 것과 같은 동작
        q = strcmp({P.key}, key);
        if iscell(v), for m = 1:2, h.p{q}(m).Value = v{m}; end, else, h.p{q}.Value = v; end
        guard(@apply_plot);
    end

    function user = current_user()
        user = gui_apply(app.user, F, read_screen(), app.w0);
        if ~isequaln(app.plot, app.plot0), user.plot = app.plot; end
    end

    function load_file(file)
        % 검사를 통과한 뒤에만 화면을 바꾼다 (잘못된 파일이면 지금 화면을 유지)
        cfg = load_config(file, root);
        po = plot_opts(cfg.plot); old_t = po.time; po.time = [];       % 가로축 범위는 분석 구간이 대신한다 (확대만 하고 통계는 그대로인 설정이 함께 있으면 헷갈린다)
        user = struct();
        if ~isempty(file)
            user = jsondecode(fileread(full(file), 'Encoding', 'UTF-8'));
        end
        app.user = user; app.file = file; app.cfg = cfg; app.plot = po; app.plot0 = po;
        app.order = char(strjoin(cellstr(cfg.systems), ''));
        w.val = cell(numel(F), 1); w.systems = app.order;
        for q = 1:numel(F)
            w.val{q} = to_screen(F(q), cfg_get(cfg, F(q).key));
        end
        write_screen(w); write_plot(po); sync_dop();
        app.w0 = read_screen();
        if isempty(file), h.file.Text = '새 설정'; else, h.file.Text = rel(file); end
        if ~isempty(file), say(['설정을 열었습니다: ' rel(file)]); end
        if ~isempty(old_t), say('설정 파일의 plot.time(시각 범위)은 화면에서 쓰지 않습니다. 결과 위의 분석 구간을 써 주세요.'); end
        redraw_ref();
    end

    function o = ref_opt()
        % 그림과 표의 기준: .kind 'input' (.xyz 1×3) | 'mean' 평균 좌표 | 'kin' 이동 측위,  .blank 입력할 좌표가 비어서 평균을 쓰는지
        %   설정 창이 열려 있으면 열기 전의 값을 쓴다 (확인을 눌러야 적용)
        w = h.w; if opt_on, w = cellfun(@(q) struct('Value', {q}), snap.w.val, 'UniformOutput', false); end
        o = struct('kind', 'input', 'xyz', [], 'blank', false);
        if strcmp(w{strcmp({F.key}, 'motion')}.Value, 'kinematic'), o.kind = 'kin'; return; end
        if strcmp(w{strcmp({F.key}, 'data.ref_type')}.Value, 'mean'), o.kind = 'mean'; return; end
        [p, ok] = gui_xyz_split('xyz', w{strcmp({F.key}, 'data.ref_xyz')}.Value);
        o.xyz = str2double(p);
        if ~ok || any(isnan(o.xyz)), o = struct('kind', 'mean', 'xyz', [], 'blank', true); end
    end

    function V = pick_ref(o, RR)
        % 이동국 기준 좌표 하나를 정한다. 두 결과가 있으면 같은 좌표를 쓴다 → 평균 좌표와 첫 위치는 A(없으면 B)에서 얻는다
        V = struct('x0', o.xyz, 'source', 'config', 'name', '직접 입력');
        for j = 1:2
            if ~isempty(V.x0) || isempty(RR{j}), continue; end
            x = good_xyz(RR{j}.sol); if isempty(x), continue; end
            t = ''; if ~isempty(RR{1}) && ~isempty(RR{2}), t = [char('A' + j - 1) ' 의 ']; end
            if strcmp(o.kind, 'kin'), V = struct('x0', x(1, :), 'source', 'first_position', 'name', [t '첫 위치']);
            else, V = struct('x0', mean(x, 1), 'source', 'solution_mean', 'name', [t '측위해의 평균 좌표']); end
        end
        if isempty(V.x0)                       % 유효한 해가 없음: 통계는 모두 NaN 이 되므로 아무 좌표나 쓴다
            V.x0 = [6378137 0 0]; V.name = '없음';
        end
    end

    function x = good_xyz(sol)
        x = sol.x(sol.valid & all(isfinite(sol.x), 2), :);
    end

    function redraw_ref()          % 보고 있는 결과가 있고 이동국 기준 좌표가 달라졌으면 오차를 다시 계산해 그린다 (측위는 다시 하지 않음)
        if isempty(app.result) && isempty(app.resB), return; end
        if ~isequal(ref_opt(), vw.opt), draw('all'); end
    end

    function V = to_view(R, full)      % R: 분석 구간만 남긴 결과,  full: 전체 결과 (수렴 시간은 처음부터 잰 값이라 전체로 계산)
        % 화면에 보여 줄 결과: 오차와 통계를 화면의 이동국 기준 좌표로 다시 계산한 사본. app.result 는 실행·저장된 그대로 둔다
        %   오차 = 측위한 위치 − 이동국 기준 좌표,  .dist: 평균 위치와 이동국 기준 좌표 사이의 거리 [m],  .who: 기준국 → 이동국 이름
        V = R; if isempty(R), return; end
        x0 = vw.ref.x0; kin = strcmp(vw.opt.kind, 'kin');
        V.meta.reference = struct('xyz_m', x0, 'source', vw.ref.source);
        e = enu_errors(R.sol, x0); if kin, e(:) = NaN; end       % 이동 측위: 정확도 없음
        V.meta.summary.enu_error_m = error_stats(e);
        x = good_xyz(R.sol);
        V.dist = NaN; if ~isempty(x) && ~kin, V.dist = norm(mean(x, 1) - x0); end
        V.who = char(R.meta.inputs.obs.marker);
        V.conv = ''; V.conv_h = []; if is_ppp(R) && strcmp(vw.opt.kind, 'input'), [V.conv_h, V.conv] = converge_time(full.sol, x0); if ~isempty(vw.rng), V.conv = [V.conv ' (전체 시간 기준)']; end, end      % 평균 좌표에는 수렴 전의 오차가 들어 있어 계산하지 않는다
        if strcmpi(R.cfg.mode, 'dgnss') || strcmpi(R.cfg.mode, 'rtk')
            b = ''; if isfield(R.meta, 'base'), b = char(R.meta.base.marker); end
            if isempty(b), q = cellstr(R.cfg.data.base_obs); [~, b] = fileparts(q{1}); b = b(1:min(4, end)); end      % 예전 결과: 파일 이름 앞 네 글자
            V.who = [b ' → ' V.who];
        end
        if is_ppp(R), V.meta.summary.ppp_est = ppp_est_lines(R.sol, R.cfg, getfield(signal_plan(R.cfg), 'sys')); end
        q = R.avail; if ~isempty(vw.rng), q = {sprintf('분석 구간 %s: 전체 %d epoch 가운데 %d (수렴 시간과 처리 시간은 전체 시간 기준)', range_text(), numel(full.sol.tow), numel(R.sol.tow))}; end
        L = summary_lines(V.meta, struct('avail', struct('lines', {q})), R.files); L = L(~startsWith(L, {'이동국 기준 좌표', '이동 측위', '고정해만의', '수렴 시간'})); E = V.meta.summary.enu_error_m;
        n = find(startsWith(L, '→'), 1); if isempty(n), n = numel(L) + 1; end
        if kin
            add = {'이동 측위: 정확도를 계산하지 않음', ['그림의 원점 (' vw.ref.name ')'], ['  ' xyz_text(x0)]};
            V.lines = [reshape(L(1:n - 1), 1, []), add, reshape(L(n:end), 1, [])]; return;
        end
        add = {['이동국 기준 좌표 (' vw.ref.name ')'], ['  ' xyz_text(x0)], sprintf('오차 (위치 − 이동국 기준 좌표) RMS: E %s, N %s, U %s, 수평 %s', m_text(E.E.rms), m_text(E.N.rms), m_text(E.U.rms), m_text(E.H.rms))};
        [fx, rk] = fix_split(R.sol);
        if rk && any(fx)
            add{end} = strrep(add{end}, ') RMS:', ') 전체 epoch 의 RMS:');
            E = error_stats(e(fx, :)); add{end + 1} = sprintf('  고정해만의 RMS: E %s, N %s, U %s, 수평 %s', m_text(E.E.rms), m_text(E.N.rms), m_text(E.U.rms), m_text(E.H.rms));
        end
        if ~isempty(V.conv), add{end + 1} = V.conv; end
        if ~isempty(x), add = [{'측위해의 평균 좌표', ['  ' xyz_text(mean(x, 1))]}, add]; end
        V.lines = [reshape(L(1:n - 1), 1, []), add, reshape(L(n:end), 1, [])];
    end

    function t = xyz_text(p)
        g3 = ecef2llh(p);
        t = sprintf('X %.3f, Y %.3f, Z %.3f m\n  위도 %.8f°, 경도 %.8f°, 타원체고 %.3f m', p, g3(1) * 180 / pi, g3(2) * 180 / pi, g3(3));
    end

    function t = num_text(v)       % 표의 숫자 [m]: 다른 관측소라 km 만큼 크면 칸에 들어가게 자릿수를 줄인다
        if isnan(v), t = '–'; elseif abs(v) >= 1e3, t = sprintf('%.1f', v); else, t = sprintf('%.4f', v); end
    end

    function t = m_text(v)         % 거리: 10 km 부터는 km 로
        if v >= 1e4, t = sprintf('%.1f km', v / 1e3); else, t = sprintf('%.3f m', v); end
    end

    function save_file(file)
        if strcmpi(strrep(full(file), '\', '/'), strrep(fullfile(root, 'config', 'default.json'), '\', '/'))
            error('gui:default', 'default.json 은 모든 설정의 기본값이라 덮어쓸 수 없습니다. 다른 이름으로 저장해 주세요.');
        end
        user = current_user();
        tmp = [tempname '.json'];
        done = onCleanup(@() delete_if(tmp));
        write_json(tmp, user);
        load_config(tmp, root);            % 검사를 통과한 설정만 저장
        write_json(full(file), user);
        load_file(file);
        take_snap();                       % 저장한 뒤의 취소는 저장한 상태로 돌아간다
        say(['설정을 저장했습니다: ' rel(file)]);
    end

% ======================================================================== 실행
    function press_run()           % '실행' 버튼. 실행 중에는 '중지' 버튼이다
        if job.on, stop_run(); else, do_run(); end
    end

    function stop_run()            % 다음 진행 알림(show_prog)에서 멈춘다
        job.stop = true;
        h.run.Enable = 'off'; h.run.Text = '중지 중…';
    end

    function do_run()
        if job.on, return; end
        if lock.on, job.wait = true; return; end        % 그리는 중이면 다 그린 뒤에 실행한다 (draw)
        user = current_user();
        tmp = [tempname '.json'];
        done = onCleanup(@() delete_if(tmp));
        write_json(tmp, user);
        cfg = load_config(tmp, root);
        check_inputs(cfg);
        sp = signal_plan(cfg);
        stop_sky();
        job = struct('on', true, 'stop', false, 'close', false, 'wait', false, 'stage', '', 'i', 0, 'n', 0, 't', tic, 't0', tic);
        h.run.Text = '중지'; h.run.BackgroundColor = [0.72 0.16 0.12]; h.gp.ColumnWidth = {'1x', 330, 130};
        er = [];
        try
            run_job(cfg, sp);
        catch er
        end
        job.on = false; h.gp.ColumnWidth = {'1x', 0, 0};
        h.run.Text = '실행'; h.run.BackgroundColor = [0.10 0.40 0.75]; h.run.Enable = 'on';
        if job.close, close_all(); return; end
        if isempty(er), return; end
        if ~strcmp(er.identifier, 'gnss_gui:stop'), rethrow(er); end
        say(sprintf('측위를 중지했습니다 (%s). 결과 파일을 만들지 않았고, 보고 있던 결과는 그대로입니다.', job.stage));
    end

    function run_job(cfg, sp)
        % cfg 는 실행을 누른 시점의 복사본이다. 측위하는 동안 설정이나 탭을 바꿔도 이 실행에는 영향이 없다
        say(sprintf('측위 시작: %s, 신호 %s (%s)', upper(cfg.mode), sp.label, sp.mode));
        t0 = tic;
        [sol, res, aux] = run_positioning(cfg, @show_prog);
        show_prog('결과 저장', 0, NaN);                 % 여기까지는 중지할 수 있다. 파일은 일부만 남지 않도록 끝까지 쓴다
        [files, meta] = write_outputs(sol, res, aux, cfg, toc(t0));
        L = summary_lines(meta, aux, files);
        nmr = cfg.output.name; if isempty(nmr), nmr = lower([cfg.mode '_' cfg.estimator]); end
        app.result = struct('sol', sol, 'res', res, 'cfg', cfg, 'meta', meta, 'files', files, 'name', nmr, 'lines', {L}, 'avail', {reshape(aux.avail.lines, 1, [])});
        say(sprintf('측위 끝: 유효 epoch %d / %d, %.1f 초', meta.summary.n_valid, meta.summary.n_epoch, meta.summary.run_time_s));
        if isfield(meta, 'base') && ~isempty(meta.base.note), say(meta.base.note); end
        cellfun(@say, meta.notes);
        if job.close, return; end
        show_prog('그래프 그리기', 0, NaN);
        draw('all');
    end

    function show_prog(stage, i, n)
        % run_positioning 이 epoch 마다 부른다. 화면은 0.2 초에 한 번만 고친다 (매번 고치면 측위보다 화면이 오래 걸린다).
        % drawnow 에서 눌린 버튼이 처리되므로 중지도 여기서 알아챈다. 남은 시간 = 이 단계에서 지난 시간 · (1 − f) / f,  f = i / n
        new = ~strcmp(stage, job.stage);
        if ~new && toc(job.t) < 0.2, return; end
        if new, job.stage = stage; job.t0 = tic; end
        job.i = i; job.n = n; f = i / n; t = stage;
        if isnan(n)
            f = 0; t = [stage ' 중…'];
            if ~job.stop, h.run.Enable = 'off'; end     % 이 단계에서는 멈출 수 없다
        elseif strcmp(stage, '측위')
            t = sprintf('측위 %d / %d epoch (%.0f%%)', i, n, 100 * f);
            if toc(job.t0) > 1 && f > 0.02, t = sprintf('%s · 약 %s 남음', t, time_text(toc(job.t0) * (1 - f) / f)); end
        else
            t = sprintf('%s %.0f%%', t, 100 * f);
        end
        if ~isnan(n) && ~job.stop, h.run.Enable = 'on'; end
        h.pt.Text = t; f = min(max(f, 0.001), 0.999);
        h.pb.ColumnWidth = {sprintf('%.3fx', f), sprintf('%.3fx', 1 - f)};
        drawnow;
        job.t = tic;
        if job.stop && ~strcmp(stage, '그래프 그리기'), error('gnss_gui:stop', '중지'); end
    end

    function t = time_text(s)
        s = ceil(s); t = sprintf('%d초', s);
        if s >= 60, t = sprintf('%d분 %d초', floor(s / 60), mod(s, 60)); end
    end

    function a = get_job()
        a = job; a.text = h.pt.Text; a.button = h.run.Text;
    end

    function load_result(file)
        % 저장한 결과를 읽어 바로 그린다. 왼쪽의 설정은 바꾸지 않는다 → 어느 결과인지는 그림 위의 '결과 A' 줄에 적는다
        t0 = tic;
        app.result = read_saved(file);                 % 오류가 없을 때만 보던 결과를 바꾼다
        draw('all');
        say(sprintf('저장한 결과를 불러왔습니다: %s (%.1f 초). 왼쪽 설정은 그대로입니다.', app.result.name, toc(t0)));
    end

    function R = read_saved(file)
        R = read_result(full(file), root);
        R.lines = summary_lines(R.meta, struct('avail', struct('lines', {{}})), R.files); R.avail = {};
    end

    function draw(kind)            % kind: 'all' 결과의 모든 탭 | 'resid' 위성별 잔차·SNR 탭 | 'time' 시계열 탭 | 'scatter' 산점도 탭 | 'sky' 스카이플롯 탭
        % 그리는 도중에 다른 버튼이 눌리면 MATLAB 은 그 동작을 끼워 넣는다. 그때 그림을 지우면 그리던 쪽이 지워진 축에
        % 그려 오류가 나거나 MATLAB 이 꺼진다. 그래서 한 번에 하나만 그리고, 그 사이의 요청은 적어 두었다가 이어서 그린다.
        lock.todo{end + 1} = kind;
        if lock.on, return; end
        lock.on = true; er = [];
        try
            while ~isempty(lock.todo) && ~lock.close
                td = lock.todo; lock.todo = {};
                if any(strcmp(td, 'all')), draw_all(); continue; end
                if any(strcmp(td, 'resid')), draw_resid(); end
                if any(strcmp(td, 'time')), draw_time(); end
                if any(strcmp(td, 'scatter')), draw_scatter(); end
                if any(strcmp(td, 'sky')), draw_sky(); end
                if any(strcmp(td, 'slip')), draw_slip(); end
            end
        catch er
        end
        lock.on = false; lock.todo = {};
        if lock.close, close_all(); return; end
        go_run = job.wait; job.wait = false;
        if ~isempty(er), rethrow(er); end
        if ~isempty(lock.seek), q = lock.seek; lock.seek = []; seek_sky(q); end
        if go_run, do_run(); end
    end

    function draw_all()
        % 결과 A, B 가운데 있는 것을 지금 그래프 설정으로 그린다 (측위는 다시 하지 않음)
        stop_sky(); sky.sk = {};
        for q = 1:8, delete(h.pan(q).Children); end
        h.tl(1:8) = {[]}; app.info = [];
        old = org; fu = set_days(); RR = fu;
        if all(cellfun(@isempty, fu)), rng_s = []; end
        if ~isempty(rng_s) && ~isequal(old.day0, org.day0)      % 원점이 바뀜: 같은 날짜와 시각을 지키고, 새 결과가 그날의 자료가 아니면 같은 시각을 쓴다
            q = rng_s + (old.day0 - org.day0) * [604800; 1]; if isempty(range_error(q)), rng_s = q; end
        end
        t = ''; if ~isempty(rng_s), t = range_error(rng_s); end
        if ~isempty(t), rng_s = []; say(['분석 구간을 전체 시간으로 되돌렸습니다. ' t]); end      % 새로 넣은 결과에 고른 구간이 없을 때
        if ~isempty(rng_s), for q = find(~cellfun(@isempty, fu)), RR{q} = cut_result(fu{q}, rng_s); end, end
        RR = shift_days(RR);
        vw.rng = rng_s; vw.opt = ref_opt(); vw.ref = pick_ref(vw.opt, RR);
        RR = {to_view(RR{1}, fu{1}), to_view(RR{2}, fu{2})};
        vw = struct('R', {{}}, 'id', find(~cellfun(@isempty, RR)), 'info', {{}}, 'C', [], 'all', {RR}, 'opt', vw.opt, 'ref', vw.ref, 'rng', rng_s);
        show_range(fu);
        bad = ~isempty(app.result) && ~any(app.result.sol.valid);        % 유효한 해가 없는 결과는 A 에만 있을 수 있다 (swap_ab, load_b)
        if bad, vw.id = 1; end
        vw.R = RR(vw.id); two = numel(vw.id) == 2;
        if two
            vw.C = compare_results(cmp_input(1), cmp_input(2));
            if strcmp(vw.opt.kind, 'kin'), for j = 1:2, vw.C.R(j).stat = error_stats(nan(1, 3)); vw.C.R(j).stat_fix = vw.C.R(j).stat; end, end
        end
        show_compare();
        show_extra([any(cellfun(@is_rtk, vw.R)), any(cellfun(@has_slip, vw.R)), any(cellfun(@is_ppp, vw.R))]);
        if isempty(vw.id), set(h.rsat, 'Items', {'전체'}, 'Value', '전체'); sync_dop(); return; end
        if bad, say('유효한 해가 없어 그림을 그리지 않았습니다. 요약 탭의 이유를 확인해 주세요.'); return; end
        vw.info = cellfun(@time_info, vw.R, 'UniformOutput', false);
        q = cellfun(@(z) z.tr, vw.info, 'UniformOutput', false); q = [min([q{:}]), max([q{:}])];      % 둘이면 나란히 놓는 그림의 시간축도 같게
        for j = 1:numel(vw.info), vw.info{j} = name_days(vw.info{j}, q); end
        if two, vw.C.info = vw.info{1}; end
        app.info = vw.info{1};
        draw_time();
        draw_scatter();
        draw_amb();
        draw_slip();
        draw_est();
        % 위성별 잔차: 고른 위성이 새 결과에도 있으면 그대로 둔다
        u = cellfun(@(q) unique([q.res.sat(:); snr_sats(q.res)]), vw.R, 'UniformOutput', false);
        set_snr_lists();
        u = sat_order(vertcat(u{:})); [sg, nm] = sys_style(u, S); nm = nm(ismember('GEJCR', sg)); if isscalar(nm), nm = {}; end      % 여러 시스템이면 시스템별 항목도 둔다: 점이 많아 서로 가린다
        it = [{'전체'}; strcat(nm(:), {' 전체'}); sat_str(u)]; v = h.rsat(1).Value;
        if ~any(strcmp(it, v)), v = '전체'; end
        for j = 1:2, h.rsat(j).Items = it; h.rsat(j).Value = v; end
        draw_resid();
        draw_sky();
        drawnow;
    end

    function u = snr_sats(r)       % 잔차가 없는 위성(RTK 기준 위성 등)도 목록에 넣는다
        u = zeros(0, 1); if isfield(r, 'obs_tab'), u = r.obs_tab.sat(:); end
    end

    function pick_slip(v)
        set(h.sl, 'Value', v); draw('resid');
    end

    function set_snr_lists()       % SNR 탭의 선택 칸. 수신기: 상대측위 결과가 있을 때만, 주파수: SNR 이 두 주파수 이상 있을 때만 보인다
        b = cellfun(@(R) any(strcmpi(R.cfg.mode, {'dgnss', 'rtk'})), vw.R);
        it = {'이동국', '기준국', '이동국 + 기준국'}; id = {'rover', 'base', 'both'}; n = 1 + any(b) + (any(b) && isscalar(b));
        v = h.sr.Value; if ~any(strcmp(id(1:n), v)), v = 'rover'; end
        set(h.sr, 'Items', it(1:n), 'ItemsData', id(1:n)); h.sr.Value = v; h.sr.Visible = n > 1;
        nq = 1; c = {{}, {}, {}};
        for q = 1:numel(vw.R)
            R = vw.R{q}; if isfield(R.res, 'obs_tab'), nq = max([nq; R.res.obs_tab.freq]); end
            for s = sys_order(R.cfg.systems)
                a = cellstr(R.cfg.signals.(s)); for m = 1:min(3, numel(a)), c{m}{end + 1} = a{m}; end
            end
        end
        it = arrayfun(@(m) sprintf('주파수 %d: %s', m, strjoin(unique(c{m}, 'stable'), ', ')), 1:nq, 'UniformOutput', false);
        v = min(h.sf.Value, nq); set(h.sf, 'Items', it, 'ItemsData', 1:nq); h.sf.Value = v; h.sf.Visible = nq > 1;
    end

    function info = time_info(R)
        [t, q] = day_seconds(R.sol); info.w0 = q(1); info.tow0 = q(2); info.tr = t([1 end])' / 3600; info.opt = app.plot;
    end

    function info = name_days(info, L)      % 가로축의 범위 L [h] 와 그 안에 있는 날의 이름 (time_axis)
        if L(2) > L(1), info.tlim = L; end
        d0 = [info.w0 info.tow0]; d = [floor(L(1) / 24), max(floor(L(1) / 24), ceil(L(2) / 24) - 1)];
        t = date_text(d0, d(1) * 86400); if d(2) > d(1), t = date_pair(t, date_text(d0, d(2) * 86400)); end
        info.xlabel = sprintf('GPST 시각 [h] (%s)', t);
        info.days = arrayfun(@(q) subsref(date_text(d0, q * 86400), substruct('()', {6:10})), 0:d(2) + 1, 'UniformOutput', false);
    end

    function t = date_pair(a, b)            % 두 날짜: 해가 같으면 뒤의 해는 줄인다
        if strcmp(a(1:4), b(1:4)), b = b(6:10); end
        t = [a ' ~ ' b];
    end

    function RR = set_days()                % 그릴 결과 {A, B} 에 같은 시간축의 원점을 적는다 (화면에서만 쓰는 복사본). 시간대가 겹치지 않으면 B 는 뺀다
        RR = {app.result, app.resB}; sl = {[], []}; org.off = '';
        for j = 1:2, if ~isempty(RR{j}), sl{j} = RR{j}.sol; end, end
        [org.day0, ok] = align_days(sl);
        if ~ok
            u = cellfun(@(q) [date_text([q.week(1) q.tow(1)], 0); date_text([q.week(end) q.tow(end)], 0)], sl, 'UniformOutput', false); u = cellfun(@day_range, u, 'UniformOutput', false);
            if strcmp(u{1}, u{2}), u = cellfun(@(q) time_span(q), sl, 'UniformOutput', false); end      % 같은 날의 다른 시간대
            org.off = sprintf('A 와 B 의 시간대가 겹치지 않아 비교하지 않고 A 만 보입니다 (A %s, B %s)', u{:});
            RR{2} = []; [org.day0, ~] = align_days({sl{1}, []});
        end
        for j = 1:2, if ~isempty(RR{j}), RR{j}.sol.day0 = org.day0; end, end
    end

    function t = time_span(q)               % 해의 처음과 끝 시각
        [u, d] = day_seconds(q); t = span_text(d, u([1 end]));
    end

    function t = day_range(d)               % 첫날과 마지막 날 (2×10 글자)
        t = d(1, :); if ~strcmp(d(1, :), d(2, :)), t = date_pair(d(1, :), d(2, :)); end
    end

    function RR = shift_days(RR)            % 고른 구간이 둘째 날 뒤에서 시작하면 그날 0 시를 그림의 원점으로 (가로축이 25 시, 26 시가 되지 않게)
        kd = Inf; on = find(~cellfun(@isempty, RR));
        for j = on, u = day_seconds(RR{j}.sol); kd = min(kd, floor(u(1) / 86400)); end
        if isempty(on) || kd == 0, return; end
        for j = on, q = RR{j}.sol.day0 + [0, kd * 86400]; RR{j}.sol.day0 = [q(1) + floor(q(2) / 604800), mod(q(2), 604800)]; end
    end

    function apply_range()
        if isempty(app.result) && isempty(app.resB), error('gui:range', '먼저 측위를 실행하거나 결과를 불러와 주세요.'); end
        RR = set_days(); d0 = org.day0; q = [0 0];
        for j = 1:2
            [w, s] = date_parse(h.rd(j).Value); u = hms_parse(h.ra(j).Value);
            if isnan(w), error('gui:range', '분석 구간의 날짜는 년-월-일 로 넣어 주세요 (예: 2026-12-01).'); end
            if isnan(u) || u > 86400, error('gui:range', '분석 구간의 시각은 00:00:00 ~ 24:00:00 의 시:분:초 로 넣어 주세요 (예: 01:00:00).'); end
            q(j) = (w - d0(1)) * 604800 + s - d0(2) + u;
        end
        if q(1) >= q(2), error('gui:range', '분석 구간의 시작이 종료보다 빨라야 합니다.'); end
        fl = full_range(RR); if q(1) <= fl(1) && q(2) >= fl(2), all_range(); return; end
        t = range_error(q); if ~isempty(t), error('gui:range', '%s', t); end
        rng_s = q; draw('all'); say(['분석 구간: ' range_text()]);
    end

    function all_range()
        rng_s = []; draw('all');
    end

    function t = range_error(q)    % 고른 구간으로 그릴 수 없는 이유. 통계와 시간축에는 유효한 해가 둘 이상 있어야 한다
        t = ''; RR = set_days();
        for j = 1:2
            if isempty(RR{j}) || ~any(RR{j}.sol.valid), continue; end
            u = day_seconds(RR{j}.sol); u = u(RR{j}.sol.valid);
            if sum(u >= q(1) - 1e-3 & u <= q(2) + 1e-3) < 2, t = sprintf('결과 %c 에는 이 구간의 유효한 해가 없습니다 (%s).', 'A' + j - 1, span_text(org.day0, q)); return; end
        end
    end

    function fl = full_range(RR)   % 결과 전체의 처음과 끝 [s]. 둘이면 합친 범위
        fl = [Inf -Inf];
        for j = 1:2, if ~isempty(RR{j}), u = day_seconds(RR{j}.sol); fl = [min(fl(1), floor(u(1))), max(fl(2), ceil(u(end)))]; end, end
    end

    function t = range_text()
        t = span_text(org.day0, rng_s);
    end

    function t = span_text(d0, q)  % 날짜와 시각. 같은 날이면 날짜는 한 번만
        a = date_text(d0, q(1)); b = date_text(d0, q(2)); c = {hms_text(mod(q(1), 86400)), hms_text(mod(q(2), 86400))};
        if strcmp(a, b), t = [a ' ' c{1} ' ~ ' c{2} ' GPST']; else, t = [a ' ' c{1} ' ~ ' b ' ' c{2} ' GPST']; end
    end

    function show_range(RR)        % 분석 구간 줄: 칸의 값과, 지금 보이는 것이 전체인지 일부인지
        on = find(~cellfun(@isempty, RR)); set([h.ra h.rd h.rgb], 'Enable', ~isempty(on));
        if isempty(on), set([h.ra h.rd], 'Value', ''); h.rq.Text = ''; return; end
        q = rng_s; if isempty(q), q = full_range(RR); end
        for j = 1:2, h.rd(j).Value = date_text(org.day0, q(j)); h.ra(j).Value = hms_text(mod(q(j), 86400)); end
        h.rq.Text = '전체 시간의 결과'; h.rq.FontColor = S.ink2; h.rq.FontWeight = 'normal';
        if ~isempty(rng_s)
            c = arrayfun(@(j) sprintf('%d/%d', numel(vw.all{j}.sol.tow), numel(RR{j}.sol.tow)), on, 'UniformOutput', false);
            if numel(on) == 2, c = strcat({'A ', 'B '}, c); end
            h.rq.Text = ['일부 구간의 결과 (' strjoin(c, ', ') ')']; h.rq.FontColor = [0.75 0.35 0]; h.rq.FontWeight = 'bold';
        end
        h.rq.Tooltip = [h.rq.Text '  epoch 수: 구간/전체'];
    end

    function tf = is_rtk(R)
        tf = ~isempty(R) && isfield(R.sol, 'ratio') && any(R.sol.valid);
    end

    function tf = has_slip(R)      % 슬립을 검사하는 방식이고 그 기록이 있는 결과
        tf = any(strcmpi(R.cfg.mode, {'rtk', 'ppp'})) && isfield(R.res, 'obs_tab') && any(R.sol.valid);
    end

    function tf = is_ppp(R)
        tf = ~isempty(R) && strcmpi(R.cfg.mode, 'ppp') && any(R.sol.valid);
    end

    function show_extra(on)        % 미지정수(6), 사이클 슬립(7), PPP 추정값(8) 탭을 요약 탭(9) 앞에 넣거나 뺀다
        if isequal(on, ~cellfun(@isempty, {h.rtab(6:8).Parent})), return; end
        s0 = tabs.SelectedTab;
        for q = 1:3, if ~on(q) && s0 == h.rtab(5 + q), s0 = h.rtab(1); end, end
        tabs.SelectedTab = h.rtab(1);
        set(h.rtab(6:9), 'Parent', []);
        od = [1 3 2]; for q = [od(on(od)) 4], h.rtab(5 + q).Parent = tabs; end      % 탭의 순서는 붙인 순서
        tabs.SelectedTab = s0;
    end

    function draw_slip()
        i7 = find(cellfun(@has_slip, vw.R)); if isempty(app.info) || isempty(i7), return; end
        delete(h.pan(7).Children); h.tl{7} = [];
        h.gt7.RowHeight{1} = 26 * any(cellfun(@(R) strcmpi(R.cfg.mode, 'rtk'), vw.R(i7)));      % PPP 는 이동국뿐
        two = numel(i7) == 2; tl = h.pan(7);
        if two, tl = tiledlayout(h.pan(7), 1, 2, 'TileSpacing', 'compact', 'Padding', 'compact'); end
        for q = 1:numel(i7)
            m = i7(q); R = vw.R{m}; o = draw_slips(tl, R.res.obs_tab, R.sol, vw.info{m}, h.sw.Value);
            if two
                o.Layout.Tile = q;
                title(o, [char('A' + vw.id(m) - 1) ': ' R.name], 'FontName', S.font, 'FontSize', 10, 'FontWeight', 'bold', 'Color', S.series(vw.id(m), :), 'Interpreter', 'none');
            end
        end
        if ~two, tl = o; end
        put_title(tl, '사이클 슬립 위치', false); h.tl{7} = tl;
    end

    function draw_est()            % PPP 인 결과만 그린다
        i8 = find(cellfun(@is_ppp, vw.R)); if isempty(i8), return; end
        s = struct('name', cell(1, numel(i8)), 'sol', [], 'color', [], 'info', [], 'ref', [], 'conv', '', 'sys0', '');
        for q = 1:numel(i8)
            m = i8(q); R = vw.R{m}; x0 = vw.ref.x0; if strcmp(vw.opt.kind, 'kin'), x0 = []; end
            s(q) = struct('name', [char('A' + vw.id(m) - 1) ': ' R.name], 'sol', R.sol, 'color', S.series(vw.id(m), :), 'info', vw.info{m}, 'ref', x0, 'conv', R.conv, 'sys0', getfield(signal_plan(R.cfg), 'sys', {1}));
        end
        h.tl{8} = draw_ppp(h.pan(8), s, app.plot);
        put_title(h.tl{8}, '수렴과 추정값', ~strcmp(vw.opt.kind, 'kin'));
    end

    function draw_amb()            % RTK 인 결과만 그린다
        i6 = find(cellfun(@is_rtk, vw.R)); if isempty(i6), return; end
        s = struct('name', cell(1, numel(i6)), 'sol', [], 'color', [], 'info', [], 'thres', []);
        for q = 1:numel(i6)
            m = i6(q); R = vw.R{m};
            s(q) = struct('name', [char('A' + vw.id(m) - 1) ': ' R.name], 'sol', R.sol, 'color', S.series(vw.id(m), :), 'info', vw.info{m}, 'thres', R.cfg.rtk.ar_ratio);
        end
        h.tl{6} = draw_ambiguity(h.pan(6), s, app.plot);
        put_title(h.tl{6}, '미지정수 결정', false);
    end

    function s = one_set()
        s = struct('name', upper(vw.R{1}.cfg.mode), 'sol', vw.R{1}.sol, 'color', S.series(vw.id, :));       % B 만 있으면 B 의 색
    end

    function put_title(tl, what, err)
        % err: 이동국 기준 좌표에 대한 오차를 그린 그림. 직접 입력한 좌표가 아니면 그림의 뜻이 달라지므로 이때만 기준을 적는다
        R = vw.R{1};
        if isscalar(vw.R)
            sys = cellfun(@(q) F(strcmp({F.key}, ['signals.' q])).label, num2cell(sys_order(R.cfg.systems)), 'UniformOutput', false);
            tt = {sprintf('%s (%s, %s): %s', upper(R.cfg.mode), upper(R.cfg.estimator), strjoin(sys, '+'), what)};
        else
            tt = {['A · B 비교: ' what]};
        end
        if err && strcmp(vw.opt.kind, 'kin'), tt{2} = ['원점: ' vw.ref.name];
        elseif err && strcmp(vw.opt.kind, 'mean'), tt{2} = ['기준: ' vw.ref.name ' (흩어진 정도만 보이고, 한쪽으로 치우친 오차는 보이지 않음)'];
        end
        if ~isempty(vw.rng), tt{end + 1} = ['분석 구간 ' range_text()]; end       % 그림만 저장해도 일부 구간의 결과임을 알 수 있게
        title(tl, tt, 'FontName', S.font, 'FontSize', 11, 'Color', S.ink, 'Interpreter', 'none');
    end

    function draw_time()
        if isempty(app.info), return; end
        delete(h.pan(1).Children); h.tl{1} = [];
        sync_dop();
        what = '위치 오차(ENU) · 위성 수 · DOP'; if strcmp(vw.opt.kind, 'kin'), what = '위치 변화(ENU) · 위성 수 · DOP'; end
        if isempty(vw.C)
            h.tl{1} = draw_enu_timeseries(h.pan(1), one_set(), vw.ref.x0, app.info);
            put_title(h.tl{1}, what, true);
        elseif strcmp(h.vt.Value, 'time')
            h.tl{1} = draw_compare(h.pan(1), vw.C, 'time', app.plot, app.dopc);
            put_title(h.tl{1}, what, true);
        elseif isempty(vw.C.t)
            h.tl{1} = draw_message(h.pan(1), {'위치 차이는 시각이 겹치는 두 결과에서만 볼 수 있습니다.'});
        else
            h.tl{1} = draw_compare(h.pan(1), vw.C, 'diff', app.plot);
            put_title(h.tl{1}, '위치 차이 A − B (ENU)', false);
        end
    end

% ======================================================================== 위성별 잔차·SNR, 스카이플롯
    function draw_scatter()
        if isempty(app.info), return; end
        delete(h.pan(2).Children); h.tl{2} = [];
        if strcmp(vw.opt.kind, 'kin')
            C = vw.C; if isempty(C), C = compare_results(cmp_input(1), []); C.R.name = vw.R{1}.name; end
            h.tl{2} = draw_track(h.pan(2), C, S.series(vw.id, :), app.plot);
            put_title(h.tl{2}, '수평 궤적', true); return;
        end
        if isempty(vw.C), h.tl{2} = draw_horiz_scatter(h.pan(2), one_set(), vw.ref.x0, app.plot);
        else, h.tl{2} = draw_compare(h.pan(2), vw.C, h.vh.Value, app.plot); end
        put_title(h.tl{2}, '수평 오차와 95% 오차타원', true);
    end

    function pick_dop()
        % 결과 하나일 때의 선택은 그래프 설정(plot.dop_lines)과 같은 값이다. 비교할 때는 선이 두 배가 되므로 따로 기억한다 (처음에는 PDOP 만)
        L = 'GPHV'; L = L(logical([h.dop.Value]));
        if isempty(vw.C)
            app.plot.dop_lines = L;
            if ~isempty(app.info), app.info.opt = app.plot; end
            q = h.p{strcmp({P.key}, 'dop_lines')};
            for m = 1:4, q(m).Value = h.dop(m).Value; end
        else
            app.dopc = L;
        end
        draw('time');
    end

    function sync_dop()
        L = app.plot.dop_lines; if ~isempty(vw.C), L = app.dopc; end
        on = isempty(vw.C) || strcmp(h.vt.Value, 'time');       % 위치 차이에는 DOP 가 없다
        for m = 1:4, h.dop(m).Value = any(L == h.dop(m).Text(1)); h.dop(m).Enable = on; end
    end

    function draw_resid()
        if isempty(app.info), return; end
        % 보이는 탭만 그리고 나머지는 열 때 그린다 (점이 많아 한 탭에 1초쯤 걸린다)
        % kt, jt: 본 함수가 쓰는 k, j 는 모든 중첩 함수가 함께 쓰는 변수라, 그리는 중에 눌린 버튼이 값을 바꿀 수 있다
        kt = find(h.rtab == tabs.SelectedTab);
        stale(3:4) = true;
        if ~any(kt == [3 4]), return; end
        stale(kt) = false;
        delete(h.pan(kt).Children); h.tl{kt} = [];
        over = (numel(vw.R) == 2 && strcmp(h.vr(1).Value, 'overlay')) || (kt == 4 && strcmp(h.sr.Value, 'both'));      % 겹친 그림에는 세로선을 긋지 않는다
        set(h.sl, 'Visible', any(cellfun(@has_slip, vw.R)), 'Enable', ~isempty(sat_pick()) && strcmp(h.rby(1).Value, 'time') && ~over);
        rk = cellfun(@is_rtk, vw.R); has = cellfun(@(q) isfield(q.res, 'v_fix'), vw.R(rk));      % 고정해 잔차가 없는 예전 결과가 섞이면 고르지 못한다
        h.rk.Visible = any(rk); h.rk.Enable = any(rk) && all(has); if ~all(has), h.rk.Value = 'float'; end
        h.rk.Tooltip = '실수해: 필터가 쓰는 값. 고정해: 미지정수를 정수로 고정한 해의 잔차로, 고정한 epoch 만 그린다'; if ~all(has), h.rk.Tooltip = '고정해의 잔차가 없는 예전 결과입니다. 다시 실행하면 고를 수 있습니다'; end
        t = {'잔차', 'SNR'}; [id, ~, v] = sat_pick();
        if isscalar(vw.R) && kt == 4 && strcmp(h.sr.Value, 'both')          % 한 결과의 이동국과 기준국
            RR = vw.R([1 1]); RR{1}.res = only_sys(pick_snr(RR{1}, 'rover')); RR{2}.res = only_sys(pick_snr(RR{2}, 'base'));
            tl = draw_sat_compare(h.pan(kt), RR, vw.info([1 1]), {['이동국 ' char(RR{1}.meta.inputs.obs.marker)], ['기준국 ' char(RR{1}.meta.base.marker)]}, 'snr', id, h.rby(1).Value, app.plot, {'이동국', '기준국'});
        elseif isscalar(vw.R)
            tl = draw_sat(h.pan(kt), kt, 1);
        elseif strcmp(h.vr(1).Value, 'overlay')
            w = {'res', 'snr'}; RR = vw.R;
            if kt == 4, for jt = 1:2, RR{jt}.res = only_sys(pick_snr(RR{jt}, h.sr.Value)); end, else, for jt = 1:2, RR{jt}.res = only_sys(pick_res(RR{jt})); end, end
            tl = draw_sat_compare(h.pan(kt), RR, vw.info, {vw.C.R.name}, w{kt - 2}, id, h.rby(1).Value, app.plot);
        else                                       % A 와 B 를 나란히 (세로축 범위가 같아 바로 견줄 수 있다)
            tl = tiledlayout(h.pan(kt), 1, 2, 'TileSpacing', 'compact', 'Padding', 'compact');
            for jt = 1:2
                q = draw_sat(tl, kt, jt); q.Layout.Tile = jt;
                title(q, vw.C.R(jt).name, 'FontName', S.font, 'FontSize', 10, 'FontWeight', 'bold', 'Color', S.series(jt, :), 'Interpreter', 'none');
            end
        end
        t = [v ' ' t{kt - 2}];
        if kt == 3 && any(rk)
            q = '실수해'; if strcmp(h.rk.Value, 'fix'), q = '고정해, 고정한 epoch 만'; end
            p = ''; if ~all(rk), p = 'RTK 는 '; end
            t = sprintf('%s (%s이중차분, %s)', t, p, q);
        end
        if kt == 4 && numel(h.sr.Items) > 1, t = [t ', ' h.sr.Items{strcmp(h.sr.ItemsData, h.sr.Value)}]; end
        if kt == 4 && numel(h.sf.Items) > 1, t = sprintf('%s (%s)', t, h.sf.Items{h.sf.Value}); end
        put_title(tl, t, false);
        h.tl{kt} = tl;
    end

    function [id, sg, name] = sat_pick()    % 위성 목록에서 고른 것. id: 위성 번호 ([] = 여러 위성), sg: 시스템 글자 ('' = 모든 시스템), name: 제목에 쓸 이름
        name = h.rsat(1).Value; id = []; sg = '';
        if strcmp(name, '전체'), name = '위성별'; return; end
        if ~endsWith(name, ' 전체'), id = sat_id(name(1), str2double(name(2:end))); return; end
        [~, nm] = sys_style([], S); name = erase(name, ' 전체'); sg = 'GEJCR'; sg = sg(strcmp(nm, name)); name = [name ' 위성별'];
    end

    function r = only_sys(r)       % 시스템을 골랐으면 그 시스템 위성의 행만 남긴다
        [~, sg] = sat_pick(); if isempty(sg), return; end
        n = numel(r.sat); keep = sys_style(r.sat, S) == sg;
        for fld = setdiff(fieldnames(r), {'obs_tab', 'note'})', if size(r.(fld{1}), 1) == n, r.(fld{1}) = r.(fld{1})(keep, :); end, end
    end

    function r = pick_res(R)       % 고른 해의 잔차. 고정해를 고르면 고정한 epoch 의 행만 남긴다 (그 epoch 에서 제외한 위성은 개수를 적으려고 함께 남긴다)
        r = R.res; if ~is_rtk(R) || ~isfield(r, 'v_fix') || ~strcmp(h.rk.Value, 'fix'), return; end
        keep = isfinite(r.v_fix); r.v(keep) = r.v_fix(keep);
        keep = keep | (r.excluded & ismember(r.epoch, r.epoch(keep)));
        for fld = setdiff(fieldnames(r), {'obs_tab'})', r.(fld{1}) = r.(fld{1})(keep); end
    end

    function r = pick_snr(R, who)  % 고른 주파수의 이동국 또는 기준국 SNR
        r = snr_table(R.res, h.sf.Value, 1 + strcmp(who, 'base'), R.cfg.mode);
    end

    function tl = draw_sat(parent, k, j)           % 결과 j 의 잔차(k = 3) 또는 SNR(k = 4)
        R = vw.R{j}; info = vw.info{j}; info.slips = h.sl(1).Value; by = h.rby(1).Value; [id, sg, v] = sat_pick();
        if k == 4, r = pick_snr(R, h.sr.Value); else, r = pick_res(R); end
        if k == 3 && isempty(r.v) && ~isempty(R.res.v), tl = draw_message(parent, {'고정한 epoch 가 없어 고정해의 잔차가 없습니다.'}); return; end
        if ~isempty(id) && ~isempty(r.sat) && ~any(r.sat == id), tl = draw_message(parent, {['이 결과에는 ' v ' 위성의 값이 없습니다.']}); return; end
        if ~isempty(sg) && ~isempty(r.sat)
            r = only_sys(r); if isempty(r.sat), tl = draw_message(parent, {['이 결과에는 ' erase(v, ' 위성별') ' 위성의 값이 없습니다.']}); return; end
        end
        if k == 4, tl = draw_snr(parent, r, id, by, R.sol, info);
        elseif isempty(id), tl = draw_residuals(parent, r, app.plot, by, R.sol, info);
        else, tl = draw_residual_sat(parent, r, id, by, R.sol, info); end
    end

    function draw_sky()
        if isempty(app.info), return; end
        stop_sky(); sky.sk = {};
        delete(h.pan(5).Children); h.tl{5} = [];
        n = numel(vw.R); sk = cell(1, n); t = cell(1, n);
        if n == 2, tl = tiledlayout(h.pan(5), 1, 2, 'TileSpacing', 'compact', 'Padding', 'compact'); end
        for q = 1:n
            R = vw.R{q}; info = vw.info{q};
            t{q} = ((R.sol.week - info.w0) * 604800 + R.sol.tow - info.tow0) / 3600;
            if n == 1, [tl, sk{q}] = draw_skyplot(h.pan(5), R.res, R.sol, R.cfg.elev_mask_deg); break; end
            [tq, sk{q}] = draw_skyplot(tl, R.res, R.sol, R.cfg.elev_mask_deg); tq.Layout.Tile = q;
            title(tq, vw.C.R(q).name, 'FontName', S.font, 'FontSize', 10, 'FontWeight', 'bold', 'Color', S.series(q, :), 'Interpreter', 'none');
        end
        h.tl{5} = tl;
        put_title(tl, '이동국에서 본 위성 배치 (측위에 쓴 위성)', false);
        old = h.sld.Value;                         % 보던 시각을 지킨다
        % 시각 막대는 두 결과의 시각을 합친 것. 각 결과는 가장 가까운 epoch 를 보이고, 한 간격 넘게 떨어져 있으면 자료 없음(0)
        sky.t = t{1}; if n == 2, sky.t = unique(round([t{1}; t{2}] * 3.6e6) / 3.6e6); end
        sky.idx = cell(1, n);
        for q = 1:n
            if isscalar(t{q}), i = ones(size(sky.t)); else, i = interp1(t{q}, 1:numel(t{q}), sky.t, 'nearest', 'extrap'); end
            i = min(max(i, 1), numel(t{q})); gap = 1e-6; if numel(t{q}) > 1, gap = 1.01 * median(diff(t{q})); end
            i(abs(reshape(t{q}(i), [], 1) - sky.t) > gap) = 0; sky.idx{q} = i;
        end
        lim = sky.t([1 end])'; if lim(1) == lim(2), lim(2) = lim(1) + 1; end
        h.sld.Limits = lim;
        if old < lim(1) || old > lim(2), old = lim(1); end
        sky.sk = sk;
        [~, i] = min(abs(sky.t - old)); show_sky(i);
    end

    function show_tab()
        kt = find(h.rtab == tabs.SelectedTab);
        if kt <= numel(stale) && stale(kt), draw('resid'); end
    end

    function set_tab(k)            % 시험용: 탭을 누른 것과 같은 동작
        tabs.SelectedTab = tabs.Children(k); tabs.SelectionChangedFcn(tabs, []);
    end

    function step_sat(d)
        it = h.rsat(1).Items; is = find(strcmp(it, h.rsat(1).Value));
        pick_sat(it{mod(is - 1 + d, numel(it)) + 1});
    end

    function pick_sat(v)
        set(h.rsat, 'Value', v); draw('resid');
    end

    function pick_by(v)
        set(h.rby, 'Value', v); draw('resid');
    end

    function pick_over(v)
        set(h.vr, 'Value', v); draw('resid');
    end

    function seek_sky(t)           % 시각 t [h] 에 가장 가까운 epoch 로
        if lock.on, lock.seek = t; return; end          % 그리는 중이면 다 그린 뒤에 옮긴다
        if isempty(sky.sk), return; end
        [~, i] = min(abs(sky.t - t));
        show_sky(i);
        sky.now = sky.t(i); sky.clock = tic;
    end

    function set_trail()
        if ~isempty(sky.t), seek_sky(sky.t(sky.i)); end
    end

    function step_sky(d)
        if lock.on || isempty(sky.sk), return; end
        stop_sky();
        show_sky(min(max(sky.i + d, 1), numel(sky.t)));
    end

    function show_sky(i)
        if isempty(sky.sk), return; end
        sky.i = i;
        for q = 1:numel(sky.sk), update_skyplot(sky.sk{q}, sky.idx{q}(i), h.trail.Value); end
        h.sld.Value = sky.t(i);
    end

    function toggle_play()
        if ~isempty(sky.timer), stop_sky(); return; end
        if lock.on, return; end
        if isempty(sky.sk), error('gui:nosky', '먼저 측위를 실행해 주세요.'); end
        if sky.i == numel(sky.t), show_sky(1); end          % 끝에서 누르면 처음부터
        h.play.Text = '정지';
        sky.now = sky.t(sky.i); sky.clock = tic;
        sky.timer = timer('ExecutionMode', 'fixedSpacing', 'Period', 0.1, 'BusyMode', 'drop', 'TimerFcn', @(~, ~) tick_sky());
        start(sky.timer);
    end

    function tick_sky()
        % 실제로 지난 시간만큼 옮긴다 → 그리기가 느린 PC 에서도 빠르기가 같다
        if ~isvalid(fig) || lock.on || isempty(sky.timer) || isempty(sky.sk), return; end
        dt = toc(sky.clock); sky.clock = tic;               % 그리는 데 걸린 시간도 다음 번 dt 에 들어간다
        sky.now = sky.now + dt * h.speed.Value / 60;
        i = find(sky.t <= sky.now, 1, 'last');
        if i > sky.i, show_sky(i); drawnow limitrate; end
        if sky.i == numel(sky.t), stop_sky(); end
    end

    function stop_sky()
        if ~isempty(sky.timer)
            q = sky.timer; sky.timer = [];
            stop(q); delete(q);
        end
        if isvalid(h.play), h.play.Text = '재생'; end
    end

    function a = get_sky()
        a = struct('i', sky.i, 'playing', ~isempty(sky.timer), 'sk', [], 'n', numel(sky.sk));
        if a.n > 0, a.sk = sky.sk{1}; end
    end

    function set_view(name, v)     % 시험용: 목록에서 고른 것과 같게 목록의 콜백을 부른다. 'sat' 위성, 'by' 가로축, 'trail' 자취, 'time' 겹치기·차이, 'scatter'·'over' 겹치기·나란히
        q = h.(struct('sat', 'rsat', 'by', 'rby', 'trail', 'trail', 'time', 'vt', 'scatter', 'vh', 'over', 'vr', 'freq', 'sf', 'rcv', 'sr', 'slip', 'sw', 'mark', 'sl', 'amb', 'rk').(name));
        q = q(end);
        q.Value = v; q.ValueChangedFcn(q, []);
    end

% ======================================================================== 비교
    function load_b(file)
        R = read_saved(file);
        if ~any(R.sol.valid), error('gui:novalid', '유효한 해가 없는 결과는 비교할 수 없습니다: %s', R.name); end
        app.resB = R; draw('all');
        say(['결과 B 를 불러왔습니다: ' R.name]);
    end

    function swap_ab()
        % 자리를 바꾼다. 한쪽이 비어 있으면 옮겨지고 원래 자리는 빈다 → 결과를 B 로 옮기고 다시 실행하면 A 에 새 결과가 들어와 비교된다
        A = app.result; B = app.resB; nn = {'(없음)', '(없음)'};
        if isempty(A) && isempty(B), error('gui:nores', '바꿀 결과가 없습니다. 측위를 실행하거나 결과를 불러와 주세요.'); end
        if ~isempty(A) && ~any(A.sol.valid), error('gui:novalid', '유효한 해가 없는 결과는 B 로 옮길 수 없습니다: %s', A.name); end
        app.result = B; app.resB = A;
        draw('all');
        if ~isempty(B), nn{1} = B.name; end
        if ~isempty(A), nn{2} = A.name; end
        say(sprintf('A 와 B 의 자리를 바꿨습니다: A = %s, B = %s', nn{:}));
    end

    function clear_res(q)          % q: 비울 자리 (1 = A, 2 = B, 1:2 = 둘 다)
        if any(q == 1), app.result = []; end
        if any(q == 2), app.resB = []; end
        draw('all');
    end

    function c = cmp_input(j)      % compare_results 의 입력
        R = vw.R{j};
        c = struct('name', [char('A' + j - 1) ': ' R.name], 'sol', R.sol, 'ref', reshape(R.meta.reference.xyz_m, 1, 3), 'ref_source', R.meta.reference.source);
    end

    function show_compare()
        % 결과 A, B 줄과 요약 탭의 비교표. 비교할 때만 쓰는 목록과 칸은 B 가 있을 때만 보인다
        C = vw.C; two = ~isempty(C);
        RR = vw.all; kin = strcmp(vw.opt.kind, 'kin');
        for j = 1:2
            if isempty(RR{j}), h.rn(j).Text = '(없음)'; h.rn(j).Tooltip = ''; if j == 2 && ~isempty(org.off), h.rn(2).Text = sprintf('%s\n비교하지 않음 (A 와 시간대가 겹치지 않음)', app.resB.name); h.rn(2).Tooltip = org.off; end, continue; end
            R = RR{j}; E = R.meta.summary.enu_error_m; if two, E = C.R(j).stat; end
            t = 'RMS 없음 (유효한 해 없음)'; if any(R.sol.valid), t = sprintf('RMS 수평 %s, U %s', m_text(E.H.rms), m_text(E.U.rms)); end
            if kin, t = sprintf('유효 해 %.1f%%', 100 * mean(R.sol.valid)); end
            [fx, rk] = fix_split(R.sol); if rk, t = sprintf('%s, 고정해 %.1f%%', t, 100 * mean(fx)); end
            h.rn(j).Text = sprintf('%s  %s (%s·%s·%s)\n%s', R.name, R.who, upper(R.cfg.mode), upper(R.cfg.estimator), ...
                strjoin(num2cell(sys_order(R.cfg.systems)), '+'), t);
            h.rn(j).Tooltip = h.rn(j).Text;
        end
        note = {}; if two, note = C.note; end
        if two && ~strcmpi(RR{1}.cfg.mode, RR{2}.cfg.mode), note{end + 1} = 'DGNSS 잔차는 두 수신기의 차이라 SPP 잔차와 크기를 바로 견줄 수 없음'; end
        % 이동국 기준 좌표가 무엇이었는지와, 결과가 거기서 멀리 떨어져 있으면 그 거리를 알린다
        d = {}; far = false; t = '';
        for j = 1:2
            if isempty(RR{j}) || isnan(RR{j}.dist), continue; end
            d{end + 1} = sprintf('%c %s', 'A' + j - 1, m_text(RR{j}.dist)); far = far || RR{j}.dist > 100; %#ok<AGROW>
        end
        if ~isempty(vw.id)
            if ~any(cellfun(@(q) any(q.sol.valid), vw.R)), t = '유효한 해가 없어 오차를 계산하지 못했습니다';
            elseif kin, t = '이동 측위라 정확도를 계산하지 않습니다';
            elseif strcmp(vw.opt.kind, 'input'), t = ['이동국 기준 좌표(직접 입력)에서 떨어진 거리: ' strjoin(d, ', ')];
            else
                t = [vw.ref.name '를 이동국 기준 좌표로 씁니다']; if vw.opt.blank, t = ['입력한 이동국 기준 좌표가 없어 ' vw.ref.name '를 씁니다']; end
                if two, t = [t '. 떨어진 거리: ' strjoin(d, ', ')]; end       % 하나면 자기 평균까지의 거리라 늘 0
            end
            if far, t = [t ' → 다른 관측소의 결과인지 확인해 주세요']; end
        end
        if ~isempty(org.off), t = org.off; end
        h.rh.Visible = ~isempty(t);
        h.rt.Text = t; h.rt.Tooltip = t; h.rt.FontColor = S.ink2; h.rt.FontWeight = 'normal';
        if far || ~isempty(org.off), h.rt.FontColor = [0.72 0.16 0.12]; h.rt.FontWeight = 'bold'; end
        h.cnote.Text = strjoin(note, ' · '); h.cnote.Tooltip = strjoin(note, newline);
        gr.RowHeight{4} = 18 * ~isempty(note); right.RowHeight{1} = 134 + 22 * ~isempty(note);
        h.g1.ColumnWidth{1} = 150 * two; h.vt.Visible = two; h.gt2.RowHeight{1} = 28 * (two && ~kin);
        set(h.vr, 'Visible', two);
        h.gs.RowHeight = {112 * two, 0, 0, 150, '1x'}; h.ct.Data = {}; h.dt.Data = {};
        show_est(RR);
        if two, show_diff(RR); end
        % 성분별 통계. 비교할 때는 위의 비교표와 같은 epoch(둘 다 유효)으로 계산한 값
        w = {'1x', '1x'}; for m = 1:2, if isempty(RR{m}), w{m} = 0; end, end
        if isequal(w, {0, 0}), w{1} = '1x'; end
        h.gs.ColumnWidth = w; fit_summary();
        for m = 1:2
            if isempty(RR{m}), h.table(m).Data = {}; h.sum(m).Value = ''; continue; end
            h.sum(m).Value = RR{m}.lines;
            E = RR{m}.meta.summary.enu_error_m; if two, E = C.R(m).stat; end
            hd = [char('A' + m - 1) ' 오차 [m]'];
            f = {'E', 'N', 'U', 'H', 'D3'}; T = [{'East'; 'North'; 'Up'; '수평'; '3D'}, cell(5, 5)];
            for q = 1:5
                e = E.(f{q});
                T(q, 2:6) = arrayfun(@num_text, [e.mean e.std e.rms e.p95 e.max], 'UniformOutput', false);
            end
            [fx, rk] = fix_split(RR{m}.sol);
            if rk                                  % RTK: 고정해만의 통계를 아래에 덧붙인다. 위의 다섯 줄은 고정해와 실수해를 합친 전체 epoch 의 값
                T(:, 1) = strcat({'전체 '}, T(:, 1));
                if two, E = C.R(m).stat_fix; else, e = enu_errors(RR{m}.sol, vw.ref.x0); if kin, e(:) = NaN; end, E = error_stats(e(fx, :)); end
                Q = [{'고정해 East'; '고정해 North'; '고정해 Up'; '고정해 수평'; '고정해 3D'}, cell(5, 5)];
                for q = 1:5
                    e = E.(f{q}); Q(q, 2:6) = arrayfun(@num_text, [e.mean e.std e.rms e.p95 e.max], 'UniformOutput', false);
                end
                T = [T; Q]; h.gs.RowHeight{4} = 265; %#ok<AGROW>
            end
            h.table(m).Data = T; h.table(m).ColumnName{1} = hd;
        end
        lab = {'A'; 'B'; 'B − A'};
        if ~two                                % 결과가 하나면 같은 표를 한 줄로 (고정해 비율이 글 속에 묻히지 않게)
            if isempty(vw.R) || ~any(vw.R{1}.sol.valid), return; end
            C = compare_results(cmp_input(1), []);      % vw.R 은 있는 결과만 모은 것이라 B 만 있어도 첫째
            lab = {char('A' + vw.id(1) - 1)};
            if kin, C.R.stat = error_stats(nan(1, 3)); end
            h.gs.RowHeight{1} = 58;
        end
        nv = 9 + any([C.R.rtk]);               % RTK 가 있으면 마지막 열에 고정해의 비율 (전체 epoch 기준)
        V = nan(10, 3);                        % 열: A, B, B − A
        for q = 1:numel(C.R)
            s = C.R(q).stat;
            V(:, q) = [s.E.rms; s.N.rms; s.U.rms; s.H.rms; s.D3.rms; s.H.p95; C.R(q).avail; C.R(q).ns_mean; C.R(q).pdop_mean; C.R(q).fix_pct];
        end
        V(:, 3) = V(:, 2) - V(:, 1);
        fm = [repmat({'%.4f'}, 1, 6), {'%.1f', '%.1f', '%.2f', '%.1f'}]; T = cell(numel(lab), 1 + nv); T(:, 1) = lab;
        for q = 1:nv
            for m = 1:numel(lab)
                f = fm{q}; if q <= 6 && abs(V(q, m)) >= 1e3, f = '%.1f'; end
                if m == 3, f = strrep(f, '%', '%+'); end
                T{m, q + 1} = sprintf(f, V(q, m)); if isnan(V(q, m)), T{m, q + 1} = '–'; end
            end
        end
        q = h.ct.ColumnName(1:10); if nv > 9, q{11} = '고정해 [%]'; end
        h.ct.ColumnName = q; h.ct.ColumnWidth = [{48}, repmat({'1x'}, 1, 6), {80, 48, 52}, repmat({80}, 1, nv - 9)]; h.ct.Data = T;
    end

    function show_diff(RR)         % A 와 B 의 설정에서 다른 항목만. 줄이 많으면 표 안에서 넘겨 본다
        T = cfg_diff(RR{1}.cfg, RR{2}.cfg, load_config('', root), F);
        if isempty(T), T = {'없음 (두 결과의 설정이 같음)', '', ''}; end
        h.dt.Data = T;
        h.gs.RowHeight(3) = {28 + 24 * min(size(T, 1), 6)}; h.gs.RowHeight(5) = {200};     % 다 보이지 않으면 탭을 스크롤
    end

    function fit_summary()          % 요약 탭의 너비 상한: 전체 화면에서 표의 열이 지나치게 벌어지지 않게 한다. 창이 좁으면 창에 맞춘다
        on = ~cellfun(@(q) isequal(q, 0), h.gs.ColumnWidth); n = sum(on); mx = 800; if n == 2, mx = 560; end
        w = {0, 0}; w(on) = {'1x'}; if t2.Position(3) - 50 > n * mx + 10 * (n - 1), w(on) = {mx}; end
        if ~isequal(w, h.gs.ColumnWidth), h.gs.ColumnWidth = w; end
    end

    function show_est(RR)          % PPP 결과마다 한 줄: 수렴 시간과 위치와 함께 추정한 상태 (평균 ± 표준편차, ppp_est)
        h.et.Data = {}; ip = find(cellfun(@(r) ~isempty(r) && is_ppp(r) && any(r.sol.valid), RR(:)'));
        if isempty(ip), return; end
        c0 = gnss_const(); es = cell(1, numel(ip)); bs = cell(1, numel(ip)); un = {'ns', 1e9}; cm = 0;
        for q = 1:numel(ip)
            es{q} = ppp_est(RR{ip(q)}.sol); cm = max(cm, abs(es{q}.clk(1)) / c0.c); bs{q} = {};
            if ~isempty(es{q}.isb), p = signal_plan(RR{ip(q)}.cfg); [ys, ko] = sys_order(RR{ip(q)}.sol.isb_sys); es{q}.isb = es{q}.isb(ko, :); bs{q} = arrayfun(@(y) sprintf('Bias %s−%s [m]', y, p.sys(1)), ys, 'UniformOutput', false); end
        end
        if cm > 1e-3, un = {'ms', 1e3}; elseif cm > 1e-6, un = {'µs', 1e6}; end
        bn = unique([bs{:}], 'stable'); pm = @(v) sprintf('%.3f ± %.3f', v);
        T = repmat({'–'}, numel(ip), 7 + numel(bn));
        for q = 1:numel(ip)
            r = RR{ip(q)}; e = es{q}; T{q, 1} = char('A' + ip(q) - 1);
            for k = 1:numel(r.conv_h), T{q, 1 + k} = sprintf('%.2f', r.conv_h(k)); if isnan(r.conv_h(k)), T{q, 1 + k} = '수렴 안 함'; end, end
            if isfinite(e.ztd(1)), T{q, 4} = pm(e.ztd); T{q, 5} = pm(e.zwd); end
            T{q, 6} = sprintf('%.2f ± %.2f', e.clk / c0.c * un{2});
            for k = 1:numel(bs{q}), T{q, 6 + find(strcmp(bn, bs{q}{k}))} = pm(e.isb(k, :)); end
        end
        T(:, end) = [];
        h.et.ColumnName = [{'', '수렴 10 cm [h]', '수렴 5 cm [h]', '천정 대류권 [m]', '습윤지연 [m]', ['수신기 시계 [' un{1} ']']}, bn];
        h.et.ColumnWidth = [{48}, repmat({'1x'}, 1, size(T, 2) - 1)];
        if numel(bn) > 1                       % 열이 많으면 글자가 잘리므로 습윤지연은 요약 글에만 둔다
            T(:, 5) = []; h.et.ColumnName(5) = []; h.et.ColumnWidth = [{28, 106, 98, 110, 114}, repmat({'1x'}, 1, numel(bn))];
        end
        h.et.Data = T;
        h.en.Text = '추정값은 전체 시간의 평균 ± 표준편차 (수렴 전 포함). 수렴 전을 빼려면 위의 분석 구간에서 시작을 늦추세요';
        if ~isempty(vw.rng), h.en.Text = '추정값은 분석 구간의 평균 ± 표준편차. 수렴 시간은 전체 시간 기준'; end
        h.et.Tooltip = '수렴 시간: 이동국 기준 좌표를 직접 넣은 정지 측위에서만 계산'; h.gs.RowHeight{2} = 54 + 24 * numel(ip);
    end

    function set_range(a, b, da, db)       % 시험용: 칸에 넣고 적용을 누른 것과 같은 동작 (날짜를 빼면 칸의 날짜 그대로)
        if nargin > 2, h.rd(1).Value = da; h.rd(2).Value = db; end
        h.ra(1).Value = a; h.ra(2).Value = b; guard(@apply_range);
    end

    function a = get_cmp()
        a = struct('data', {h.ct.Data}, 'diff', {h.dt.Data}, 'est', {[h.et.ColumnName(:)'; h.et.Data]}, 'est_note', h.en.Text, 'range', {{h.ra.Value}}, 'range_day', {{h.rd.Value}}, 'range_note', h.rq.Text, 'note', h.cnote.Text, 'names', {{h.rn.Text}}, 'far', h.rt.Text, 'lines', {{h.sum.Value}}, 'part', {{h.table.Data}}, 'over', h.vr(1).Value, 'C', vw.C, 'drawn', ~cellfun(@isempty, h.tl));
    end

% ======================================================================== 그래프 설정 창
    function make_plot_dialog()
        nP = numel(P);
        pdlg = uifigure('Name', '그래프 설정', 'Visible', 'off', 'Color', 'w', 'Position', [100 100 380 (nP + 1) * 30 + 80], ...
            'CloseRequestFcn', @(~, ~) hide_plot());
        gp = uigridlayout(pdlg, [nP + 2, 3], 'ColumnWidth', {120, '1x', '1x'}, 'RowHeight', [repmat({24}, 1, nP + 1), {32}], ...
            'RowSpacing', 6, 'BackgroundColor', 'w');
        put(uilabel(gp, 'Text', '빈 칸은 자료에 맞춘 자동 범위입니다.', 'FontColor', S.ink2), 1, 1:2);
        h.p = cell(nP, 1);
        for q = 1:nP
            put(uilabel(gp, 'Text', P(q).label, 'FontWeight', 'normal'), q + 1, 1);
            switch P(q).type
                case 'head'
                    gp.Children(end).FontWeight = 'bold';
                case 'range'
                    a = put(uieditfield(gp, 'text', 'Placeholder', '최소'), q + 1, 2);
                    b = put(uieditfield(gp, 'text', 'Placeholder', '최대'), q + 1, 3);
                    h.p{q} = [a b];
                case 'dop'
                    gq = put(uigridlayout(gp, [1 4], 'Padding', 0, 'ColumnSpacing', 4, 'BackgroundColor', 'w'), q + 1, [2 3]);
                    h.p{q} = arrayfun(@(d) uicheckbox(gq, 'Text', d), 'GPHV');
                case 'num'
                    h.p{q} = put(uieditfield(gp, 'numeric', 'Limits', [0.2 6]), q + 1, 2);
                case 'flag'
                    h.p{q} = put(uicheckbox(gp, 'Text', ''), q + 1, 2);
            end
        end
        gq = put(uigridlayout(gp, [1 4], 'ColumnWidth', {90, '1x', 80, 80}, 'Padding', 0, 'BackgroundColor', 'w'), nP + 2, [1 3]);
        uibutton(gq, 'Text', '기본값으로', 'ButtonPushedFcn', @(~, ~) guard(@reset_plot));
        uilabel(gq, 'Text', '');
        uibutton(gq, 'Text', '닫기', 'ButtonPushedFcn', @(~, ~) hide_plot());
        uibutton(gq, 'Text', '적용', 'FontWeight', 'bold', 'ButtonPushedFcn', @(~, ~) guard(@apply_plot));
    end

    function open_plot()
        write_plot(app.plot);
        if strcmp(pdlg.Visible, 'off')          % 그래프를 가리지 않게 본 창의 왼쪽(설정 요약 위)에 띄운다
            p = fig.Position;
            pdlg.Position(1:2) = [p(1) + 20, max(40, p(2) + p(4) - pdlg.Position(4) - 60)];
        end
        pdlg.Visible = vis;
        if strcmp(vis, 'on'), figure(pdlg); end
    end

    function hide_plot()
        pdlg.Visible = 'off';
    end

    function write_plot(p)
        for q = 1:numel(P)
            switch P(q).type
                case 'range'
                    r = p.(P(q).key); if isempty(r), r = [NaN NaN]; end
                    for m = 1:2
                        if isnan(r(m)), h.p{q}(m).Value = ''; else, h.p{q}(m).Value = sprintf('%.10g', r(m)); end
                    end
                case 'dop',           for m = 1:4, h.p{q}(m).Value = any(p.dop_lines == h.p{q}(m).Text); end
                case {'num', 'flag'}, h.p{q}.Value = p.(P(q).key);
            end
        end
    end

    function p = read_plot()
        p = struct();
        for q = 1:numel(P)
            switch P(q).type
                case 'range'
                    t = strtrim({h.p{q}.Value}); r = str2double(t);
                    if any(~isfinite(r) & ~cellfun(@isempty, t)), error('gui:value', '%s: 범위는 숫자로 넣어 주세요.', P(q).label); end
                    if r(1) >= r(2), error('gui:value', '%s: 최소가 최대보다 작아야 합니다.', P(q).label); end
                    p.(P(q).key) = r;
                case 'dop',           t = {h.p{q}.Text}; p.dop_lines = [t{logical([h.p{q}.Value])}];
                case {'num', 'flag'}, p.(P(q).key) = h.p{q}.Value;
            end
        end
        p = plot_opts(p);
    end

    function apply_plot()
        app.plot = read_plot(); sync_dop();
        if isempty(app.result) && isempty(app.resB), say('그래프 설정을 바꿨습니다. 실행하면 적용됩니다.'); return; end
        draw('all');
    end

    function reset_plot()
        write_plot(plot_opts());
        apply_plot();
    end

% ======================================================================== 파일 고르기
    function pick_open()
        [f, p] = uigetfile({'*.json', '설정 파일 (*.json)'}, '설정 파일 불러오기', fullfile(root, 'config'));
        figure(dlg);
        if ~isequal(f, 0), load_file(rel(fullfile(p, f))); end
    end

    function pick_save()
        d = fullfile(root, 'config', 'my_config.json');
        if ~isempty(app.file), d = full(app.file); end
        [f, p] = uiputfile({'*.json', '설정 파일 (*.json)'}, '설정 파일로 저장', d);
        figure(dlg);
        if ~isequal(f, 0), save_file(rel(fullfile(p, f))); end
    end

    function clear_files()
        for q = find(strcmp({F.type}, 'file')), h.w{q}.Value = ''; end
        refresh();
        say('입력 파일 칸을 모두 비웠습니다. 설정 창의 좌표는 그대로이니 다른 관측소를 처리할 때는 함께 바꿔 주세요.');
    end

    function pick_file(k)
        cur = strtrim(strsplit(h.w{k}.Value, ';'));
        d = fileparts(full(cur{1}));
        if isempty(cur{1}) || ~isfolder(d), d = fullfile(root, 'data'); end
        ms = 'on'; if strcmp(F(k).key, 'data.antex'), ms = 'off'; end
        [f, p] = uigetfile({'*.*', '모든 파일'}, F(k).label, d, 'MultiSelect', ms);
        figure(fig);
        if isequal(f, 0), return; end
        f = sort(cellstr(f));                    % 시간별 파일: 이름 순 = 시간 순
        h.w{k}.Value = strjoin(cellfun(@(q) rel(fullfile(p, q)), f, 'UniformOutput', false), '; ');
        refresh();
    end

    function pick_result(j)        % j: 1 = A, 2 = B
        [f, p] = uigetfile({'*_meta.json;*_sol.csv', '측위 결과 (*_meta.json, *_sol.csv)'}, ['결과 ' char('A' + j - 1) ' 불러오기'], fullfile(root, 'results'));
        figure(fig);
        if isequal(f, 0), return; end
        if j == 1, load_result(fullfile(p, f)); else, load_b(fullfile(p, f)); end
    end

    function pick_figure()
        kt = find(strcmp(PT, tabs.SelectedTab.Title));
        if isempty(kt), error('gui:nofig', '저장할 그래프의 탭을 먼저 골라 주세요.'); end
        if isempty(h.tl{kt}), error('gui:nofig', '이 탭에 저장할 그림이 없습니다.'); end
        nmf = strjoin(cellfun(@(q) q.name, vw.R, 'UniformOutput', false), '_vs_');
        [f, p] = uiputfile({'*.png', 'PNG 그림'}, '그림 저장', fullfile(root, 'results', [nmf '_' PN{kt} '.png']));
        figure(fig);
        if isequal(f, 0), return; end
        exportgraphics(h.tl{kt}, fullfile(p, f), 'Resolution', S.dpi);
        say(['그림을 저장했습니다: ' fullfile(p, f)]);
    end

    function open_folder()
        d = fullfile(root, 'results');
        if ~isempty(vw.R), d = full(vw.R{1}.cfg.output.dir); end
        if ~isfolder(d), error('gui:nodir', '결과 폴더가 아직 없습니다. 먼저 측위를 실행해 주세요.'); end
        winopen(d);
    end

% ======================================================================== 공통
    function guard(fun)
        % 모든 버튼 동작의 오류를 로그와 알림 창으로 보여 준다 (창이 죽거나 조용히 실패하지 않게)
        app.err = ''; app.ex = [];
        try
            fun();
        catch e
            if ~isvalid(fig), return; end            % 동작 중에 창을 닫음
            app.err = e.message; app.ex = e;        % ex: 오류가 난 위치 (개발용, api.state().ex)
            say(['오류: ' e.message]);
            at = fig; if strcmp(dlg.Visible, 'on'), at = dlg; end
            if strcmp(vis, 'on'), uialert(at, e.message, '확인해 주세요'); end
        end
    end

    function say(t)
        line = strsplit(sprintf('[%s] %s', char(datetime('now', 'Format', 'HH:mm:ss')), t), newline);
        old = h.log.Value;
        if isscalar(old) && isempty(old{1}), old = {}; end
        h.log.Value = [old(:); line(:)];
        scroll(h.log, 'bottom');
    end

    function p = full(p)
        if isempty(regexp(p, '^([A-Za-z]:[\\/]|[\\/])', 'once')), p = fullfile(root, p); end
    end

    function p = rel(p)
        % 프로젝트 안의 파일은 상대 경로로 적는다 (설정을 다른 PC 에서도 쓸 수 있게)
        p = strrep(p, '\', '/'); q = [strrep(root, '\', '/') '/'];
        if strncmpi(p, q, numel(q)), p = p(numel(q) + 1:end); end
    end
end

% ------------------------------------------------------------------------
function v = to_screen(f, v)
% 설정 값 → 화면 칸의 값
switch f.type
    case 'enum', v = lower(char(v));
    case 'bool', if v, v = 'on'; else, v = 'off'; end
    case 'flag', v = logical(v);
    case 'num'
    otherwise,   v = gui_to_text(f.type, v);
end
end

function write_json(file, s)
fid = fopen(file, 'w');
if fid < 0, error('gui:open', '파일을 쓸 수 없습니다: %s', file); end
fwrite(fid, unicode2native(jsonencode(s, 'PrettyPrint', true), 'UTF-8'));
fclose(fid);
end

function delete_if(f)
if isfile(f), delete(f); end
end
