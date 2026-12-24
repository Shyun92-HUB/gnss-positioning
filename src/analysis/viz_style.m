function S = viz_style()
% VIZ_STYLE  분석 그림 공통 스타일 (색·글꼴·선 굵기). 모든 plot_* 함수가 이것만 참조한다.
%
% 색 규칙: 범주색(방식 구분)은 고정 순서로 배정하고 순환하지 않는다 (같은 방식은 모든 그림에서
%   같은 색). 색각이상 대비가 검증된 순서: 파랑, 주황, 청록, 노랑.
%   격자·축·보조 글자는 회색 계열로 눈에 덜 띄게 한다.
% 글꼴: 한글이 깨지지 않도록 Windows 기본 한글 글꼴(맑은 고딕). 없으면 MATLAB 기본.

S.series = [hex('#257de0'); hex('#f47230'); hex('#00b894'); hex('#f2a600'); ...
            hex('#ee7fac'); hex('#008a17'); hex('#6a4ce2'); hex('#ec4647')];
S.strong = [0.05 0.19 0.50; 0.58 0.13 0.09];   % 파랑·주황의 어두운 짝: 겹친 오차타원, 지는 중인 위성 (dark_color)
S.ink = hex('#191919');
S.ink2 = hex('#666666');
S.grid = hex('#e7e7e7');
S.axis = hex('#c2c2c2');
S.bound = hex('#666666');                 % 카이제곱 경계선
S.line_w = 1.0;
S.font = 'Malgun Gothic';
if ~any(strcmpi(listfonts, S.font)), S.font = get(groot, 'defaultAxesFontName'); end
S.font_size = 10;
S.dpi = 130;
end

function c = hex(h)
c = sscanf(h(2:end), '%2x%2x%2x')' / 255;
end
