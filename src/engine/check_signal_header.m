function phase = check_signal_header(hdr, sp, need_phase, label)
% CHECK_SIGNAL_HEADER  관측 파일 헤더에 선택한 신호 코드가 있는지 확인하고, 읽을 위상 코드를 정한다.
%
%   phase = check_signal_header(hdr, sp, need_phase, label)
%   입력: hdr - read_rinex_obs 의 obs.header (obs_types.G: RINEX 3 코드 목록, RINEX 2 는 대응 코드)
%         sp  - signal_plan 결과,  need_phase - 위상도 필요한지 (DGNSS require_phase)
%         label - 오류 문구용 이름 (예 '이동국 CNJU3350.26o')
%   출력: phase - 이 파일에서 읽을 위상 코드 (1×nf cell). 기본은 의사거리와 같은 추적 모드(C2X → L2X),
%                 그 코드가 없으면 같은 대역의 다른 위상(L2W 등)으로 대신한다.
%   의사거리 코드가 없거나, need_phase 인데 그 대역 위상이 하나도 없으면 오류로 멈춘다.
%
% 위상 대체 이유: 위상은 DGNSS 에서 "관측이 정상인지" 표시(RTKLIB validobs)로만 쓰이고 값은 쓰지 않는다.
%   RINEX 2.11 은 L2 위상 열이 하나뿐(관례상 L2W)이라 L2C 코드(C2 → C2X)와 짝이 맞지 않는다.
% 설계 이유: 헤더에 없는 코드를 요청하면 관측값이 전부 NaN 으로 읽혀 "위성 부족" 으로만 보인다.
%   원인(신호가 파일에 없음)을 바로 알 수 있게, 파일에 있는 GPS 코드 목록과 함께 알린다.

if isfield(hdr.obs_types, 'G')
    avail = hdr.obs_types.G;
else
    avail = {};
end
miss = sp.codes(~ismember(sp.codes, avail));
phase = sp.phase;
for k = 1:sp.nf
    if ~ismember(phase{k}, avail)
        alt = avail(startsWith(avail, ['L' sp.band(k)]));
        if ~isempty(alt)
            phase{k} = alt{1};
        elseif need_phase
            miss{end + 1} = sprintf('L%s* (위상)', sp.band(k)); %#ok<AGROW>
        end
    end
end
if ~isempty(miss)
    have = avail(startsWith(avail, {'C', 'L'}));
    error('check_signal_header:missing', ['%s 에 요청한 신호가 없습니다: %s\n' ...
        '  파일에 있는 GPS 의사거리·위상 코드: %s%s'], label, strjoin(miss, ', '), strjoin(have, ' '), ...
        ternary(hdr.version < 3, ' (RINEX 2 → 3 관례 대응)', ''));
end
end

function s = ternary(t, a, b)
if t, s = a; else, s = b; end
end
