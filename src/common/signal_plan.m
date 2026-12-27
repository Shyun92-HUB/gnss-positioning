function sp = signal_plan(cfg)
% SIGNAL_PLAN  설정(cfg.systems, cfg.signals.<시스템>, cfg.freq_mode)에서 시스템별 신호·주파수와 관측 조합 계수를 정한다.
%
%   sp = signal_plan(cfg)
%   설정:
%     cfg.systems    - 사용할 시스템 (예 ["G"], ["G", "E"]). 첫 시스템이 수신기 시계의 기준이다.
%                      (없으면 'G')
%     cfg.signals.G  - 의사거리 코드 하나("C1C") 또는 목록(["C1C", "C2W"]). RINEX 3 코드 이름.
%     cfg.signals.E  - Galileo 코드 (예 "C1X", ["C1X", "C7X"]),  cfg.signals.J - QZSS 코드 (예 "C1C")
%     cfg.signals.C  - BeiDou 코드 (예 "C2I" = B1I, ["C2I", "C6I"] = B1I+B3I)
%                      대역 숫자로 주파수를 정한다:
%                        GPS·QZSS: 1 → 1575.42, 2 → 1227.60, 5 → 1176.45 MHz
%                        Galileo : 1 → E1 1575.42, 5 → E5a 1176.45, 7 → E5b 1207.14, 8 → E5 1191.795, 6 → E6 1278.75
%                        BeiDou  : 2 → B1I 1561.098, 7 → B2I 1207.14, 6 → B3I 1268.52, 1 → B1C 1575.42,
%                                  5 → B2a 1176.45, 8 → B2 1191.795  (BeiDou 의 대역 '2' 는 L2 가 아니라 B1I)
%                        GLONASS : 1 → G1 1602 + 0.5625k, 2 → G2 1246 + 0.4375k (FDMA, 채널 k 는 위성별),
%                                  4 → G1a 1600.995, 6 → G2a 1248.06, 3 → G3 1202.025 (CDMA)
%     cfg.signals.R  - GLONASS 코드 (예 "C1C")
%     cfg.freq_mode  - 'single': 목록의 첫 번째 코드만 사용
%                      'dual'  : 앞의 두 코드(서로 다른 대역)로 무전리층(IF) 조합
%   출력: sp
%     .sys    사용 시스템 문자열 (예 'GE'),  .by.<시스템>  시스템별 계획 (아래 필드와 같은 구조)
%     .mode 'single'|'dual',  .nf 사용 주파수 수 (1|2, 모든 시스템 공통)
%     아래는 첫 시스템(보통 GPS)의 값을 그대로 둔다 (GPS 만 쓰던 코드와 호환):
%     .codes  의사거리 코드 (1×nf cell),  .phase 위상 코드 ('C'→'L'),  .snr SNR 코드 ('C'→'S')
%     .freq   주파수 [Hz] (1×nf),  .band 대역 숫자 문자 (예 '12')
%     .coef   관측 조합 계수 (1×nf): 사용할 관측 = Σ coef_k · P_k
%     .amp    잡음 증폭 √Σcoef_k² (주파수별 잡음이 같고 독립일 때 σ 의 배수)
%     .iono_scale  L1 기준 전리층 지연에 곱할 값 (단일: (f_L1/f)², IF: 0)
%     .label  표시용 문자열 (예 'C1C+C2W IF', 여러 시스템이면 'G:C1C E:C1X')
%   위성별로 시스템에 맞는 값을 꺼낼 때는 signal_rows(sp, sat) 를 쓴다.
%
% 무전리층(IF) 조합 (전리층 1차 지연 I_k = 40.3·TEC / f_k²):
%   P_IF = (f1² P1 − f2² P2) / (f1² − f2²)  →  coef = [f1², −f2²] / (f1² − f2²)
%   Σcoef = 1  (거리·시계·대류권은 그대로),  Σcoef_k / f_k² = 0  (전리층 1차 항 소거)
%   L1/L2: coef = [2.546, −1.546], amp = 2.98 / L1/L5: coef = [2.261, −1.261], amp = 2.59
%   E1/E5b: coef = [2.314, −1.314], amp = 2.66 / E1/E5a: L1/L5 와 같음
% 설계 이유:
%   - 주파수마다 코드 하나를 고정한다(위성마다 L2W/L2C 를 섞지 않음). 수신기 코드 Bias가 같은 시스템의
%     모든 위성에 공통이어야 상대 시계(또는 시스템 간 Bias ISB)에 흡수되기 때문.
%   - 주파수 수(nf)는 모든 시스템이 같게 한다: 관측 표의 열 배치(주파수 k 마다 [P, S, L])를 하나로 두기 위해서다.
%   - 신호·주파수 판단을 이 함수 한 곳에 모아, 측정 모델·관측 읽기·충분성 검사·RTKLIB 설정이
%     같은 규칙을 쓰게 한다.

if isfield(cfg, 'systems') && ~isempty(cfg.systems)
    sys = char(strjoin(cellstr(cfg.systems), ''));
else
    sys = 'G';
end
mode = lower(cfg.freq_mode);
switch mode
    case 'single', nf = 1;
    case 'dual',   nf = 2;
    otherwise
        error('signal_plan:mode', 'freq_mode = "%s" 는 지원하지 않습니다. 가능한 값: single, dual', cfg.freq_mode);
end
sp.sys = sys;
sp.mode = mode;
sp.nf = nf;
sp.by = struct();
labels = cell(1, numel(sys));
for s = sys
    if ~isfield(cfg.signals, s)
        error('signal_plan:code', 'systems 에 "%s" 가 있지만 signals.%s 가 없습니다.', s, s);
    end
    sp.by.(s) = plan_one(s, cfg.signals.(s), nf, mode);
    labels{sys == s} = [s ':' sp.by.(s).label];
end
first = sp.by.(sys(1));
fn = fieldnames(first);
for k = 1:numel(fn), sp.(fn{k}) = first.(fn{k}); end
if numel(sys) > 1, sp.label = strjoin(labels, ' '); end
if isfield(cfg, 'mode') && strcmpi(cfg.mode, 'rtk'), sp.label = strrep(sp.label, ' IF', ''); end      % RTK 는 두 주파수를 조합하지 않고 따로 쓴다
end

% ------------------------------------------------------------------------
function p = plan_one(s, codes, nf, mode)
C = gnss_const();
if ischar(codes) || isstring(codes), codes = cellstr(codes); end
codes = codes(:)';
switch s
    case {'G', 'J'}, pat = '^C[125][A-Z]$'; ex = 'C1C, C1W, C2W, C2X, C5X';
    case 'E',        pat = '^C[15786][A-Z]$'; ex = 'C1X, C1C, C5X, C7X, C8X';
    case 'C',        pat = '^C[127568][A-Z]$'; ex = 'C2I (B1I), C6I (B3I), C7I (B2I), C1P (B1C), C5P (B2a)';
    case 'R',        pat = '^C[12346][A-Z]$'; ex = 'C1C (G1 C/A), C1P, C2C, C2P (G2), C3Q (G3)';
    otherwise
        error('signal_plan:sys', '시스템 "%s" 는 아직 지원하지 않습니다 (G, E, J, C, R).', s);
end
for k = 1:numel(codes)
    if isempty(regexp(codes{k}, pat, 'once'))
        error('signal_plan:code', 'signals.%s 의 코드 "%s" 는 지원하지 않습니다. 예: %s', s, codes{k}, ex);
    end
end
if nf == 2
    if numel(codes) < 2
        error('signal_plan:dual', 'freq_mode = "dual" 에는 signals.%s 에 코드 두 개가 필요합니다.', s);
    end
    if codes{1}(2) == codes{2}(2)
        error('signal_plan:dual', 'freq_mode = "dual" 의 두 코드는 대역이 달라야 합니다: %s, %s', codes{1}, codes{2});
    end
end
codes = codes(1:nf);
p.codes = codes;
p.phase = cellfun(@(c) ['L' c(2:3)], codes, 'UniformOutput', false);
p.snr = cellfun(@(c) ['S' c(2:3)], codes, 'UniformOutput', false);
p.band = cellfun(@(c) c(2), codes);
p.freq = arrayfun(@(b) band_freq(s, b), p.band);
% GLONASS FDMA (대역 1 = G1, 2 = G2): 위성마다 주파수가 다르다. 여기의 freq 는 채널 k = 0 값이고,
%   위성별 값은 signal_rows 가 sp.glo_frq (궤도력의 채널 번호) 로 계산한다.
%   G1/G2 비는 k 와 무관하게 9/7 이라 IF 계수는 k = 0 값 그대로 맞다. FDMA 와 CDMA 를 섞은 IF 는 계수가
%   위성마다 달라지므로 지원하지 않는다.
p.fdma = s == 'R' & (p.band == '1' | p.band == '2');
if nf == 2 && s == 'R' && p.fdma(1) ~= p.fdma(2)
    error('signal_plan:dual', 'GLONASS FDMA(G1/G2) 와 CDMA(G3 등) 코드를 섞은 이중 주파수는 지원하지 않습니다: %s, %s', codes{1}, codes{2});
end
if nf == 1
    p.coef = 1;
    p.iono_scale = (C.f_L1 / p.freq)^2;
    p.label = codes{1};
else
    f2 = p.freq.^2;
    p.coef = [f2(1), -f2(2)] / (f2(1) - f2(2));
    p.iono_scale = 0;
    p.label = sprintf('%s+%s IF', codes{1}, codes{2});
end
p.amp = sqrt(sum(p.coef.^2));
p.mode = mode;
p.nf = nf;
end

function f = band_freq(s, b)
C = gnss_const();
if s == 'R'
    switch b
        case '1', f = C.f_G1;          % FDMA, k = 0
        case '2', f = C.f_G2;          % FDMA, k = 0
        case '4', f = C.f_G1a;
        case '6', f = C.f_G2a;
        case '3', f = C.f_G3;
    end
elseif s == 'C'
    switch b
        case '2', f = C.f_B1I;
        case '7', f = C.f_B2I;
        case '6', f = C.f_B3I;
        case '1', f = C.f_B1C;
        case '5', f = C.f_B2a;
        case '8', f = C.f_B2;
    end
elseif s == 'E'
    switch b
        case '1', f = C.f_E1;
        case '5', f = C.f_E5a;
        case '7', f = C.f_E5b;
        case '8', f = C.f_E5;
        case '6', f = C.f_E6;
    end
else
    switch b
        case '1', f = C.f_L1;
        case '2', f = C.f_L2;
        case '5', f = C.f_L5;
    end
end
end
