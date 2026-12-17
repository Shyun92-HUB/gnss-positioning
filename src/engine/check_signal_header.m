function [phase, phase_by] = check_signal_header(hdr, sp, need_phase, label)
% CHECK_SIGNAL_HEADER  관측 파일 헤더에 선택한 신호 코드가 있는지 확인하고, 읽을 위상 코드를 정한다.
%
%   [phase, phase_by] = check_signal_header(hdr, sp, need_phase, label)
%   입력: hdr - read_rinex_obs 의 obs.header (obs_types.<시스템>: RINEX 3 코드 목록, RINEX 2 는 대응 코드)
%         sp  - signal_plan 결과 (sp.sys 의 모든 시스템을 검사),  need_phase - 위상도 필요한지
%         label - 오류 문구용 이름 (예 '이동국 CNJU3350.26o')
%   출력: phase    - 첫 시스템(sp.sys(1))에서 읽을 위상 코드 (1×nf cell). GPS 만 쓰던 코드와 호환
%         phase_by - 시스템별 위상 코드 struct (phase_by.G, phase_by.E, …)
%   기본은 의사거리와 같은 추적 모드(C2X → L2X), 그 코드가 없으면 같은 대역의 다른 위상(L2W 등)으로 대신한다.
%   의사거리 코드가 없거나, need_phase 인데 그 대역 위상이 하나도 없으면 오류로 멈춘다.
%
% 위상 대체 이유: RINEX 2.11 은 L2 위상 열이 하나뿐(관례상 L2W)이라 L2C 코드(C2 → C2X)와 짝이 맞지 않는다.
% 설계 이유: 헤더에 없는 코드를 요청하면 관측값이 전부 NaN 으로 읽혀 "위성 부족" 으로만 보인다.
%   원인(신호가 파일에 없음)을 바로 알 수 있게, 파일에 있는 코드 목록과 함께 알린다.
%   주의: RINEX 2 는 헤더 관측 목록이 모든 시스템 공통이라, 코드가 있어도 그 시스템 위성이 파일에
%   없을 수 있다 (예: ANSG 에는 Galileo 위성이 없다). 그 경우는 signal_avail 이 위성 수로 알린다.

if isfield(sp, 'sys'), sys = sp.sys; else, sys = 'G'; end
phase_by = struct();
miss = {};
for s = sys
    if isfield(sp, 'by'), p = sp.by.(s); else, p = sp; end
    if isfield(hdr.obs_types, s), avail = hdr.obs_types.(s); else, avail = {}; end
    ms = p.codes(~ismember(p.codes, avail));
    ph = p.phase;
    for k = 1:p.nf
        if ~ismember(ph{k}, avail)
            alt = avail(startsWith(avail, ['L' p.band(k)]));
            if ~isempty(alt)
                ph{k} = alt{1};
            elseif need_phase
                ms{end + 1} = sprintf('L%s* (위상)', p.band(k)); %#ok<AGROW>
            end
        end
    end
    phase_by.(s) = ph;
    if ~isempty(ms)
        have = avail(startsWith(avail, {'C', 'L'}));
        miss{end + 1} = sprintf('%s 시스템 %s (파일에 있는 의사거리·위상 코드: %s)', s, strjoin(ms, ', '), ...
            strjoin(have, ' ')); %#ok<AGROW>
    end
end
if ~isempty(miss)
    error('check_signal_header:missing', '%s 에 요청한 신호가 없습니다: %s%s', label, strjoin(miss, '; '), ...
        ternary(hdr.version < 3, ' (RINEX 2 → 3 관례 대응)', ''));
end
phase = phase_by.(sys(1));
end

function s = ternary(t, a, b)
if t, s = a; else, s = b; end
end
