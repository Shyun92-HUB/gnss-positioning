function sp = signal_plan(cfg)
% SIGNAL_PLAN  설정(cfg.signals.G, cfg.freq_mode)에서 사용할 신호·주파수와 관측 조합 계수를 정한다.
%
%   sp = signal_plan(cfg)
%   설정:
%     cfg.signals.G  - 의사거리 코드 하나("C1C") 또는 목록(["C1C", "C2W"]). RINEX 3 코드 이름.
%                      대역 숫자로 주파수를 정한다: 1 → L1 1575.42, 2 → L2 1227.60, 5 → L5 1176.45 MHz
%     cfg.freq_mode  - 'single': 목록의 첫 번째 코드만 사용
%                      'dual'  : 앞의 두 코드(서로 다른 대역)로 무전리층(IF) 조합
%   출력: sp
%     .mode 'single'|'dual',  .nf 사용 주파수 수 (1|2)
%     .codes  의사거리 코드 (1×nf cell),  .phase 위상 코드 ('C'→'L'),  .snr SNR 코드 ('C'→'S')
%     .freq   주파수 [Hz] (1×nf),  .band 대역 숫자 문자 (예 '12')
%     .coef   관측 조합 계수 (1×nf): 사용할 관측 = Σ coef_k · P_k
%     .amp    잡음 증폭 √Σcoef_k² (주파수별 잡음이 같고 독립일 때 σ 의 배수)
%     .iono_scale  L1 기준 전리층 지연에 곱할 값 (단일: (f_L1/f)², IF: 0)
%     .label  표시용 문자열 (예 'C1C+C2W IF')
%
% 무전리층(IF) 조합 (전리층 1차 지연 I_k = 40.3·TEC / f_k²):
%   P_IF = (f1² P1 − f2² P2) / (f1² − f2²)  →  coef = [f1², −f2²] / (f1² − f2²)
%   Σcoef = 1  (거리·시계·대류권은 그대로),  Σcoef_k / f_k² = 0  (전리층 1차 항 소거)
%   L1/L2: coef = [2.546, −1.546], amp = 2.98 / L1/L5: coef = [2.261, −1.261], amp = 2.59
% 설계 이유:
%   - 주파수마다 코드 하나를 고정한다(위성마다 L2W/L2C 를 섞지 않음). 수신기 코드 편향이 모든 위성에
%     공통이어야 상대 시계에 흡수되기 때문 (DGNSS 에서 위성 쪽 편향은 차분으로 소거).
%   - 신호·주파수 판단을 이 함수 한 곳에 모아, 측정 모델·관측 읽기·충분성 검사·RTKLIB 설정이
%     같은 규칙을 쓰게 한다.

C = gnss_const();
codes = cfg.signals.G;
if ischar(codes) || isstring(codes), codes = cellstr(codes); end
codes = codes(:)';
for k = 1:numel(codes)
    if isempty(regexp(codes{k}, '^C[125][A-Z]$', 'once'))
        error('signal_plan:code', ['signals.G 의 코드 "%s" 는 지원하지 않습니다. ' ...
            'GPS 의사거리 코드 C<대역 1|2|5><추적 모드> (예: C1C, C1W, C2W, C2X, C5X) 를 쓰세요.'], codes{k});
    end
end
mode = lower(cfg.freq_mode);
switch mode
    case 'single'
        nf = 1;
    case 'dual'
        nf = 2;
        if numel(codes) < 2
            error('signal_plan:dual', 'freq_mode = "dual" 에는 signals.G 에 코드 두 개가 필요합니다 (예: ["C1C", "C2W"]).');
        end
        if codes{1}(2) == codes{2}(2)
            error('signal_plan:dual', 'freq_mode = "dual" 의 두 코드는 대역이 달라야 합니다: %s, %s', codes{1}, codes{2});
        end
    otherwise
        error('signal_plan:mode', 'freq_mode = "%s" 는 지원하지 않습니다. 가능한 값: single, dual', cfg.freq_mode);
end
codes = codes(1:nf);
sp.mode = mode;
sp.nf = nf;
sp.codes = codes;
sp.phase = cellfun(@(c) ['L' c(2:3)], codes, 'UniformOutput', false);
sp.snr = cellfun(@(c) ['S' c(2:3)], codes, 'UniformOutput', false);
sp.band = cellfun(@(c) c(2), codes);
sp.freq = arrayfun(@band_freq, sp.band);
if nf == 1
    sp.coef = 1;
    sp.iono_scale = (C.f_L1 / sp.freq)^2;
    sp.label = codes{1};
else
    f2 = sp.freq.^2;
    sp.coef = [f2(1), -f2(2)] / (f2(1) - f2(2));
    sp.iono_scale = 0;
    sp.label = sprintf('%s+%s IF', codes{1}, codes{2});
end
sp.amp = sqrt(sum(sp.coef.^2));
end

function f = band_freq(b)
C = gnss_const();
switch b
    case '1', f = C.f_L1;
    case '2', f = C.f_L2;
    case '5', f = C.f_L5;
end
end
