function pp = ppp_products(cfg, hdr, sp)
% PPP_PRODUCTS  PPP 에 필요한 정밀 제품과 안테나·편향 표를 읽어 한 struct 로 만든다.
%
%   pp = ppp_products(cfg, hdr, sp)
%   입력: cfg - 설정 (data.sp3 (목록), data.clk, data.bia, data.antex, ppp.*),  hdr - 관측 RINEX 헤더
%         sp  - signal_plan (이중 주파수 IF, sp.freq, sp.codes, sp.coef)
%   출력: pp.peph  - struct(sp3, clk, nint) (peph_posclk / sat_posclk_prec 입력)
%         pp.pco   - 32×3×nf 위성 PCO [x y z] m (위성 고정 좌표; ppp.sat_ant = false 이면 0)
%         pp.spcv  - 32×1 셀: 위성별 struct(nad (deg), pcv (nf×nn m))  (ppp.sat_ant = false 이면 빈 값)
%         pp.osb   - 32×nf 코드 편향 [m] (sp.codes 순서; ppp.osb = false 이면 0, 값이 없는 위성은 NaN → 사용 안 함)
%         pp.antc  - 수신기 안테나 (rtk_ant_setup 형식: off, zen, pcv; ppp.ant_corr = 'none' 이면 [])
%         pp.info  - 문자열 요약 (제품 기관, 좌표계, PCV 모델, 시계 기준)
%
% 정밀 제품 사이의 일관성 (같은 분석센터, 같은 날 묶음이어야 함):
%   SP3 궤도 ↔ CLK 시계: 같은 해에서 나와야 궤도 반경 오차와 시계 오차가 서로 상쇄된다 (섞으면 수 cm~dm)
%   ANTEX: 제품이 쓴 위성 PCO 모델 (CLK 헤더 'SYS / PCVS APPLIED' = IGS20_2444) 과 같은 igs20.atx
%   OSB: 위성 시계 기준 관측 (CODE: C1W, C2W) → 다른 코드(C1C 등) 를 쓰면 OSB 로 맞춘다

pc = cfg.ppp;
root = cfg.root;
nf = sp.nf;
f3 = cfg.data.sp3;
if ischar(f3) || isstring(f3), f3 = cellstr(f3); end
if isempty(f3), error('ppp_products:sp3', 'ppp 모드에는 data.sp3 (SP3 파일 목록) 가 필요합니다.'); end
f3 = cellfun(@(p) abs_path(root, p), f3, 'UniformOutput', false);
pp.peph.sp3 = read_sp3(f3);
pp.peph.nint = 10;
if ~isempty(cfg.data.clk)
    pp.peph.clk = read_rinex_clk(abs_path(root, cfg.data.clk));
else
    pp.peph.clk = [];                       % SP3 시계 (5분 간격 선형 보간 → 수 cm 오차, test_peph)
end
fc = {'1575.42', '1227.60', '1176.45'}; ac = {'G01', 'G02', 'G05'};
code_of = @(f) ac{strcmp(fc, sprintf('%.2f', f / 1e6))};

% 위성 안테나
pp.pco = zeros(32, 3, nf); pp.spcv = cell(32, 1);
if pc.sat_ant
    tf = hdr.time_first;                    % [y mo d h mi s] (RINEX 'TIME OF FIRST OBS')
    [w0, t0] = cal2gpst(tf(1), tf(2), tf(3), tf(4), tf(5), tf(6));
    sa = read_antex_sat(abs_path(root, cfg.data.antex), w0, t0);
    for s = 1:32
        if ~sa(s).found, pp.pco(s, :, :) = NaN; continue; end
        q = struct('nad', sa(s).nad, 'pcv', zeros(nf, numel(sa(s).nad)));
        for k = 1:nf
            i = find(strcmp(sa(s).code, code_of(sp.freq(k))), 1);
            if isempty(i), pp.pco(s, :, k) = NaN; continue; end
            pp.pco(s, :, k) = sa(s).pco(i, :);
            q.pcv(k, :) = sa(s).pcv(i, :);
        end
        pp.spcv{s} = q;
    end
end

% 코드 편향 (OSB)
pp.osb = zeros(32, nf);
bs_info = 'OSB 미사용';
if pc.osb
    if isempty(cfg.data.bia), error('ppp_products:bia', 'ppp.osb = true 에는 data.bia (Bias-SINEX OSB) 가 필요합니다.'); end
    bs = read_bias_sinex(abs_path(root, cfg.data.bia));
    for k = 1:nf
        j = find(strcmp(bs.code, sp.codes{k}), 1);
        if isempty(j), error('ppp_products:osb', 'OSB 파일에 %s 편향이 없습니다.', sp.codes{k}); end
        pp.osb(:, k) = bs.val(:, j);
    end
    bs_info = sprintf('OSB 시계 기준 %s', bs.clk_ref);
end

% 수신기 안테나: RTK 와 같은 함수 (이동국·기준국 자리에 같은 헤더)
c2 = cfg; c2.rtk.ant_corr = pc.ant_corr;
c2.rtk.ant_type_rover = ''; c2.rtk.ant_type_base = '';   % RTK 용 안테나 종류 지정은 PPP 에 쓰지 않는다 (헤더 값)
a = rtk_ant_setup(c2, hdr, hdr, sp, root);
if isempty(a), pp.antc = []; else, pp.antc = a.r; end

ck = pp.peph.clk;
if isempty(ck), cks = 'SP3 시계'; else, cks = sprintf('CLK %s %g s, %s', ck.ac, ck.dt, ck.pcv); end
pp.info = sprintf('SP3 %s %s %g s (%d epoch), %s, %s', pp.peph.sp3.agency, pp.peph.sp3.frame, pp.peph.sp3.dt, ...
    numel(pp.peph.sp3.ts), cks, bs_info);
end

function p = abs_path(root, p)
if isempty(regexp(p, '^([A-Za-z]:[\\/]|[\\/])', 'once')), p = fullfile(root, p); end
end
