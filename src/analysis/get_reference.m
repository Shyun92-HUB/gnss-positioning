function [ref, source] = get_reference(cfg, obs)
% GET_REFERENCE  오차 계산에 쓸 기준 좌표(ECEF)와 그 출처.
%
%   [ref, source] = get_reference(cfg, obs)
%   우선순위: 1) cfg.data.ref_xyz (정밀 좌표: SINEX, 국토지리원 성과 등) → 'config'
%             2) RINEX 헤더 APPROX POSITION XYZ                          → 'rinex_header_approx'
% 설계 이유: 출처를 결과(메타 JSON, 그림 제목)에 같이 남겨서, 임시 기준으로 낸 통계가
%   정밀 기준 통계로 오인되지 않게 한다.

ref = cfg.data.ref_xyz(:)';
if numel(ref) == 3
    source = 'config';
    if isfield(cfg.data, 'ref_label') && ~isempty(cfg.data.ref_label)
        source = cfg.data.ref_label;          % 예: 'NGII 상시관측소 성과' (그림 제목·메타에 그대로 표시)
    end
else
    ref = obs.header.approx_xyz(:)';
    source = 'rinex_header_approx';
end
end
