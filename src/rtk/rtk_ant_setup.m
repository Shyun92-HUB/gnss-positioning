function antc = rtk_ant_setup(cfg, hr, hb, sp, root)
% RTK_ANT_SETUP  이동국·기준국 수신기 안테나 보정 설정 (rtk.ant_corr = 'pco' | 'pco_pcv').
%
%   antc = rtk_ant_setup(cfg, hr, hb, sp, root)
%   입력: cfg - 설정 (data.antex, rtk.ant_corr),  hr, hb - 이동국·기준국 RINEX 헤더 (ant_type, ant_delta_hen)
%         sp  - signal_plan (사용 주파수 sp.freq),  root - 저장소 루트 (상대 경로용)
%   출력: antc = [] (ant_corr = 'none') 또는 struct
%           .r, .b : off (nf×3 [E N U] m) = PCO_f + 안테나 높이, zen, pcv (nf×nz, 'pco' 이면 빈 배열), type, del_hen
%
% 기준: 위치 해와 기준국 좌표(data.base_xyz)는 모두 '표지(마커)' 좌표로 본다.
%   마커 → ARP: RINEX 'ANTENNA: DELTA H/E/N' (H 는 위, E·N 은 수평),  ARP → 위상중심: ANTEX PCO (주파수별)
%   → off_f = PCO_f(E,N,U) + [ΔE, ΔN, ΔH]   (RTKLIB postpos 에서 anttype '*' 일 때와 같은 구성)
% ANTEX 에 없는 안테나는 에러로 알린다 (조용히 보정 없이 계산하면 cm 편향이 남기 때문).
% 주파수 대응: L1 1575.42 MHz → 'G01', L2 1227.60 → 'G02', L5 1176.45 → 'G05'.

antc = [];
mode = lower(cfg.rtk.ant_corr);
if strcmp(mode, 'none'), return; end
f = cfg.data.antex;
if ~isfile(f), f = fullfile(root, cfg.data.antex); end
if ~isfile(f)
    error('rtk_ant_setup:file', 'rtk.ant_corr = %s 인데 ANTEX 파일이 없습니다: %s', mode, cfg.data.antex);
end
ant = read_antex(f, {hr.ant_type, hb.ant_type});
codes = containers.Map({'1575.42', '1227.60', '1176.45'}, {'G01', 'G02', 'G05'});
side = {hr, hb};
for k = 1:2
    a = ant(k);
    if ~a.found
        error('rtk_ant_setup:type', '안테나 "%s" 가 ANTEX (%s) 에 없습니다.', side{k}.ant_type, cfg.data.antex);
    end
    dh = side{k}.ant_delta_hen;                       % [H E N]
    s = struct('type', a.type, 'del_hen', dh, 'off', zeros(sp.nf, 3), 'zen', a.zen, 'pcv', []);
    for j = 1:sp.nf
        c = codes(sprintf('%.2f', sp.freq(j) / 1e6));
        i = find(strcmp(a.code, c), 1);
        if isempty(i)
            error('rtk_ant_setup:freq', '안테나 "%s" 의 ANTEX 항목에 %s 가 없습니다.', a.type, c);
        end
        s.off(j, :) = [a.pco(i, 2), a.pco(i, 1), a.pco(i, 3)] + [dh(2), dh(3), dh(1)];   % [E N U]
        if strcmp(mode, 'pco_pcv'), s.pcv(j, :) = a.pcv(i, :); end
    end
    if k == 1, antc.r = s; else, antc.b = s; end
end
end
