function [ref, source] = get_reference(cfg, obs, sol)
% GET_REFERENCE  오차 계산에 쓸 이동국 기준 좌표(ECEF)와 그 출처.
%
%   [ref, source] = get_reference(cfg, obs, sol)
%   정지 측위 (motion = 'static'):
%     data.ref_type = 'input' 이고 좌표가 있으면 data.ref_xyz (SINEX, 국토지리원 성과 등) → ref_label 또는 'config'
%     'mean' 이거나 좌표가 비었으면 측위해의 평균 좌표                                     → 'solution_mean'
%   이동 측위 (motion = 'kinematic'): 첫 유효 해의 위치. 그림의 원점일 뿐 정답이 아니다      → 'first_position'
% 설계 이유:
%   - 출처를 결과(메타 JSON, 그림 제목)에 같이 남겨서, 임시 기준으로 낸 통계가 정밀 기준 통계로 오인되지 않게 한다.
%   - 평균 좌표에서 뺀 오차는 흩어짐(정밀도)만 보여 준다. 해가 한쪽으로 치우친 양은 평균에 함께 들어가 보이지 않는다.
%   - 이동 측위는 시각마다 정답이 달라 좌표 하나로 정확도를 계산할 수 없다.

ref = cfg.data.ref_xyz(:)';
x = sol.x(sol.valid & all(isfinite(sol.x), 2), :);
kin = strcmpi(cfg.motion, 'kinematic');
if ~kin && strcmpi(cfg.data.ref_type, 'input') && numel(ref) == 3
    source = 'config';
    if isfield(cfg.data, 'ref_label') && ~isempty(cfg.data.ref_label)
        source = cfg.data.ref_label;          % 예: 'NGII 상시관측소 성과' (그림 제목·메타에 그대로 표시)
    end
elseif isempty(x)                             % 유효한 해가 없어 평균도 첫 위치도 없음
    ref = obs.header.approx_xyz(:)'; source = 'rinex_header_approx';
elseif kin
    ref = x(1, :); source = 'first_position';
else
    ref = mean(x, 1); source = 'solution_mean';
end
end
