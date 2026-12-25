function s = gui_summary_html(D)
% GUI_SUMMARY_HTML  본 창의 "현재 설정": 측위 방식 띠, 쓰는 위성·신호, 나머지 항목 칸
%   D - .head (cell: 측위 방식, 추정기),  .sys (n×2 cell: 시스템, 신호),  .item (n×3 cell: 이름, 값, 기본값에서 바꿨는지),  .wide (n×2 cell: 한 줄을 다 쓰는 항목),  .warn (글: 입력을 확인하라는 알림, 없으면 '')
e = @html_escape;
s = ['<html><style>body{margin:0;font:12px "Malgun Gothic",sans-serif;color:#191919}' ...
    '.h{background:#1a66bf;color:#fff;border-radius:6px;padding:7px 10px;font-size:14px;font-weight:bold}' ...
    '.h span{font-weight:normal;font-size:12px;margin-left:8px}' ...
    '.c{display:inline-block;background:#e8f1fb;color:#124a8c;border-radius:10px;padding:2px 9px;margin:7px 5px 0 0}' ...
    '.g{display:grid;grid-template-columns:1fr 1fr 1fr;gap:6px;margin-top:8px}' ...
    '.i{border:1px solid #e1e1e1;border-radius:6px;padding:4px 8px}.i div{color:#666;font-size:11px}' ...
    '.m{border-color:#1a66bf;background:#f3f8fe}.m b{color:#1a66bf;font-weight:normal}' ...
    '.w{border:1px solid #d9a3a3;background:#fdf1f1;color:#b3261e;border-radius:6px;padding:6px 8px;margin-top:8px}</style><body>'];
s = [s '<div class="h">' e(D.head{1})];
if numel(D.head) > 1, s = [s '<span>' e(D.head{2}) '</span>']; end
s = [s '</div>'];
for k = 1:size(D.sys, 1), s = [s '<span class="c"><b>' e(D.sys{k, 1}) '</b> ' e(D.sys{k, 2}) '</span>']; end %#ok<AGROW>
if ~isempty(D.warn), s = [s '<div class="w"><b>[알림]</b> ' e(D.warn) '</div>']; end
s = [s '<div class="g">'];
for k = 1:size(D.item, 1)
    c = 'i'; t = ''; if D.item{k, 3}, c = 'i m'; t = ' <b>변경</b>'; end
    s = [s '<div class="' c '"><div>' e(D.item{k, 1}) t '</div>' e(D.item{k, 2}) '</div>']; %#ok<AGROW>
end
for k = 1:size(D.wide, 1), s = [s '<div class="i" style="grid-column:1/-1"><div>' e(D.wide{k, 1}) '</div>' e(D.wide{k, 2}) '</div>']; end %#ok<AGROW>
s = [s '</div></body></html>'];
end
