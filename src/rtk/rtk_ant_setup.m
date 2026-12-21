function antc = rtk_ant_setup(cfg, hr, hb, sp, root)
% RTK_ANT_SETUP  이동국·기준국 수신기 안테나 보정 설정 (rtk.ant_corr = 'pco' | 'pco_pcv'), 시스템별 주파수.
%
%   antc = rtk_ant_setup(cfg, hr, hb, sp, root)
%   입력: cfg - 설정 (data.antex, rtk.ant_corr, rtk.ant_type_rover / ant_type_base (선택, "" = 헤더 값))
%         hr, hb - 이동국·기준국 RINEX 헤더 (ant_type, ant_delta_hen)
%         sp  - signal_plan (sp.sys, sp.by.<시스템>.band / freq).  sp.by 가 없으면 GPS 하나로 보고 sp.freq 사용
%         root - 저장소 루트 (상대 경로용)
%   출력: antc = [] (ant_corr = 'none') 또는 struct .r, .b (이동국, 기준국):
%           type, del_hen, zen (1×nz deg), sys (시스템 문자열, sp.sys 순서)
%           off  (nf×3×ns [E N U] m) = 시스템 p, 주파수 j 의 PCO + 안테나 높이
%           pcv  (nf×nz×ns m, 'pco' 이면 빈 배열),  code (ns×nf 셀, 실제로 쓴 ANTEX 항목)
%           note (셀, GPS 항목으로 대신한 경우의 설명)
%
% 기준: 위치 해와 기준국 좌표(data.base_xyz)는 모두 '표지(마커)' 좌표로 본다.
%   마커 → ARP: RINEX 'ANTENNA: DELTA H/E/N' (H 는 위, E·N 은 수평),  ARP → 위상중심: ANTEX PCO (주파수별)
%   → off_f = PCO_f(E,N,U) + [ΔE, ΔN, ΔH]   (RTKLIB postpos 에서 anttype '*' 일 때와 같은 구성)
%
% 시스템별 항목: ANTEX 주파수 코드는 '시스템 문자 + RINEX 3 대역 번호 두 자리' 이다.
%   예) GPS L1/L2 → G01/G02,  Galileo E1/E5a/E5b → E01/E05/E07,  QZSS L1/L2 → J01/J02,
%       BeiDou B1I/B3I/B2I → C02/C06/C07,  GLONASS G1/G2 → R01/R02
%   같은 안테나라도 주파수마다 위상중심이 다르므로 (TRM59800 SCIS: G01 U 86.6 mm, G02 117.1 mm)
%   각 위성에는 자기 시스템·주파수의 값을 쓴다. 다른 시스템에 GPS 값을 쓰면 안테나가 다른 기선에서 mm 편향이 남는다.
% 그 시스템 항목이 ANTEX 에 없으면 (GPS 만 보정된 오래된 안테나): 주파수가 가장 가까운 GPS 항목으로 대신하고
%   경고를 낸다 (RTKLIB 2.4.3 readantex 도 없는 시스템은 GPS 값으로 채운다). GPS 항목도 없으면 에러.
% ANTEX 에 없는 안테나는 에러로 알린다 (조용히 보정 없이 계산하면 cm 편향이 남기 때문).
% 안테나 종류 지정 (rtk.ant_type_rover / ant_type_base): RINEX 헤더의 안테나 정보가 실제 설치와 다를 때
%   (관측소 정보와 비교해 확인) 헤더 대신 쓴다. 안테나 높이 ΔH/E/N 은 헤더 값을 그대로 쓴다.

antc = [];
mode = lower(cfg.rtk.ant_corr);
if strcmp(mode, 'none'), return; end
f = cfg.data.antex;
if ~isfile(f), f = fullfile(root, cfg.data.antex); end
if ~isfile(f)
    error('rtk_ant_setup:file', 'rtk.ant_corr = %s 인데 ANTEX 파일이 없습니다: %s', mode, cfg.data.antex);
end
types = {hr.ant_type, hb.ant_type};
ovr = {'ant_type_rover', 'ant_type_base'};
for k = 1:2
    if isfield(cfg.rtk, ovr{k}) && ~isempty(strtrim(cfg.rtk.(ovr{k})))
        types{k} = cfg.rtk.(ovr{k});
    end
end
ant = read_antex(f, types);

% 시스템별 (대역 번호, 주파수) 목록
if isfield(sp, 'by') && isfield(sp, 'sys')
    sysl = sp.sys;
    for p = 1:numel(sysl)
        bands{p} = sp.by.(sysl(p)).band; freqs{p} = sp.by.(sysl(p)).freq; %#ok<AGROW>
    end
else                                                 % 예전 형식 (GPS 하나, sp.freq 만)
    sysl = 'G';
    gb = containers.Map({'1575.42', '1227.60', '1176.45'}, {'1', '2', '5'});
    bands{1} = arrayfun(@(x) gb(sprintf('%.2f', x / 1e6)), sp.freq(1:sp.nf));
    freqs{1} = sp.freq(1:sp.nf);
end
gps_code = {'G01', 'G02', 'G05'}; gps_freq = [1575.42e6, 1227.60e6, 1176.45e6];

side = {'이동국', '기준국'}; hd = {hr, hb};
for k = 1:2
    a = ant(k);
    if ~a.found
        error('rtk_ant_setup:type', '%s 안테나 "%s" 가 ANTEX (%s) 에 없습니다.', side{k}, types{k}, cfg.data.antex);
    end
    dh = hd{k}.ant_delta_hen;                         % [H E N]
    ns = numel(sysl); nf = sp.nf;
    s = struct('type', a.type, 'del_hen', dh, 'zen', a.zen, 'sys', sysl, ...
        'off', zeros(nf, 3, ns), 'pcv', [], 'code', {cell(ns, nf)}, 'note', {{}});
    if strcmp(mode, 'pco_pcv'), s.pcv = zeros(nf, numel(a.zen), ns); end
    for p = 1:ns
        for j = 1:nf
            c = sprintf('%c%02d', sysl(p), bands{p}(j) - '0');
            i = find(strcmp(a.code, c), 1);
            if isempty(i)                              % GPS 항목으로 대신 (주파수가 가장 가까운 것)
                have = find(ismember(gps_code, a.code));
                if isempty(have)
                    error('rtk_ant_setup:freq', '안테나 "%s" 의 ANTEX 항목에 %s 도, GPS 항목도 없습니다.', a.type, c);
                end
                [~, m] = min(abs(gps_freq(have) - freqs{p}(j)));
                g = gps_code{have(m)};
                i = find(strcmp(a.code, g), 1);
                msg = sprintf('%s 안테나 "%s": ANTEX 에 %s 가 없어 %s 값으로 대신합니다.', side{k}, a.type, c, g);
                warning('rtk_ant_setup:fallback', '%s', msg);
                s.note{end + 1} = msg;
                c = g;
            end
            s.code{p, j} = c;
            s.off(j, :, p) = [a.pco(i, 2), a.pco(i, 1), a.pco(i, 3)] + [dh(2), dh(3), dh(1)];   % [E N U]
            if strcmp(mode, 'pco_pcv'), s.pcv(j, :, p) = a.pcv(i, :); end
        end
    end
    if k == 1, antc.r = s; else, antc.b = s; end
end
end
