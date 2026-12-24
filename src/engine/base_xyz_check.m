function [d, note] = base_xyz_check(xyz, approx)
% BASE_XYZ_CHECK  기준국 좌표를 기준국 관측 파일 헤더의 근사 좌표와 견준다.
%   xyz, approx - 1×3 ECEF [m] (근사 좌표를 모르면 NaN)
%   d - 거리 |approx − xyz| [m] (모르면 NaN),  note - 100 m 넘게 다르면 안내 글, 아니면 ''
% 설계 이유: 기준국 좌표의 오차는 이동국 위치에 그대로 더해진다. 근사 좌표는 보통 수십 m 안에서 맞으므로 100 m 를 넘으면
%   다른 관측소의 파일이나 좌표를 넣은 실수로 본다. 그보다 작은 오차는 이 방법으로 찾을 수 없다.
%   GUI(입력하는 즉시)와 write_outputs(실행한 뒤)가 같은 규칙을 쓴다.
d = NaN; note = '';
if numel(approx) ~= 3 || ~(norm(approx) > 6e6), return; end
d = norm(reshape(approx, 1, []) - reshape(xyz, 1, []));
if d > 100
    note = sprintf('주의: 기준국 좌표가 기준국 관측 파일 헤더의 근사 좌표와 %.1f km 떨어져 있습니다. 다른 관측소의 파일이나 좌표가 아닌지 확인해 주세요.', d / 1e3);
end
end
