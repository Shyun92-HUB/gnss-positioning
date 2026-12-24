function t = gui_angle_text(form, d)
% GUI_ANGLE_TEXT  도(소수) → 화면 글자 (gui_angle_parse 의 역변환)
%   form 'llh': 소수 9자리 도 (약 0.1 mm),  'dms': 도분초, 초는 소수 5자리 (약 0.3 mm)
if strcmp(form, 'llh'), t = sprintf('%.9f', d); return; end
u = round(abs(d) * 3600e5);               % 1e-5 초 단위 정수로 먼저 반올림 → 초가 60.00000 으로 나오지 않는다
sg = ''; if d < 0 && u > 0, sg = '-'; end
m = floor(u / 60e5);
t = sprintf('%s%d° %02d'' %08.5f"', sg, floor(m / 60), mod(m, 60), mod(u, 60e5) / 1e5);
end
