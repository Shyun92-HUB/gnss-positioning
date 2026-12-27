function pp = ppp_products(cfg, hdr, sp, span)
% PPP_PRODUCTS  PPP 에 필요한 정밀 제품과 안테나·Bias 표를 읽어 한 struct 로 만든다.
%
%   pp = ppp_products(cfg, hdr, sp)
%   pp = ppp_products(cfg, hdr, sp, span)     % span: 관측의 첫·마지막 시각 [week tow; week tow]. 주면 제품이 그 기간을 담는지 본다
%   입력: cfg - 설정 (data.sp3, data.clk, data.bia (여러 날이면 목록), data.antex, ppp.*),  hdr - 관측 RINEX 헤더
%         sp  - signal_plan (이중 주파수 IF, sp.freq, sp.codes, sp.coef)
%   출력 (위성 행 = 내부 위성번호 1..MAXSAT, sp.sys 에 없는 시스템의 위성은 NaN → 사용 안 함):
%         pp.peph  - struct(sp3, clk, nint) (peph_posclk / sat_posclk_prec 입력)
%         pp.pco   - MAXSAT×3×nf 위성 PCO [x y z] m (위성 고정 좌표; ppp.sat_ant = false 이면 0)
%                    주파수 k 는 그 위성 시스템의 k 번째 신호 (sp.by.<시스템>.band, ANTEX 코드 G01 / E05 / C06 …)
%         pp.spcv  - MAXSAT×1 셀: 위성별 struct(nad (deg), pcv (nf×nn m))  (ppp.sat_ant = false 이면 빈 값)
%         pp.osb   - MAXSAT×nf×(파일 수) 코드 Bias [m], pp.osb_t0 - 파일마다 유효 기간의 시작 [week, tow] (고르기: osb_at) (그 시스템의 sp.by.<시스템>.codes 순서; 보정하지 않으면 0)
%                    ppp.osb: 'auto' data.bia 가 있으면 보정, 없으면 0 | 'on' data.bia 필수 | 'off' 보정 안 함 (참/거짓도 받는다)
%         pp.antc  - 수신기 안테나 (rtk_ant_setup 형식: off (nf×3×시스템), zen, pcv, sys; 'none' 이면 [])
%         pp.info  - 문자열 요약 (제품 기관, 좌표계, PCV 모델, 시계 기준)
%         pp.note  - 1×n cell: 파일이 없어 다르게 처리한 것의 알림 (코드 Bias, 정밀시계)
%
% 정밀 제품 사이의 일관성 (같은 분석센터, 같은 날 묶음이어야 함):
%   SP3 궤도 ↔ CLK 시계: 같은 해에서 나와야 궤도 반경 오차와 시계 오차가 서로 상쇄된다 (섞으면 수 cm~dm)
%   ANTEX: 제품이 쓴 위성 PCO 모델 (CLK 헤더 'SYS / PCVS APPLIED' = IGS20_2444) 과 같은 igs20.atx
%   OSB: 위성 시계 기준 관측 (CODE: GPS C1W/C2W, Galileo C1C/C5Q) → 다른 코드(C1C, C1X 등) 를 쓰면 OSB 로 맞춘다.
%   위성 시계가 어떤 두 주파수의 IF 기준인지가 중요하다: Galileo 는 E1/E5a 기준이라 E5b(C7X) 를 쓰려면
%   E5b OSB 가 있어야 한다 (CODE OPS 제품에는 없음 → 에러로 알림).
% 제품에 없는 시스템 (CODE OPS 의 BeiDou·QZSS 등): SP3 에 그 위성이 없으면 에러로 알린다
%   (조용히 빠지면 사용자가 그 시스템을 쓰는 줄 안다).
% BeiDou·QZSS 는 MGEX 제품 (CODE COD0MGXFIN) 을 쓴다. 2026-335 제품의 시계 기준 (OSB 헤더):
%   BeiDou C1P/C5P (B1C + B2a, BDS-3 만, GEO 없음), QZSS C1L/C5Q (L1 + L5).
%   설명 문서 (CODE.ACN) 의 B1I/B3I 와 다르다 → 제품 OSB 헤더를 기준으로 신호를 고른다.
%   B1I+B3I 를 OSB 없이 쓰면 시계 기준과 달라 코드 잔차가 2.9 m 로 커졌다 (B1C+B2a 1.1 m, CHWN).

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
    pp.peph.clk = read_rinex_clk(cellfun(@(p) abs_path(root, p), cellstr(cfg.data.clk), 'UniformOutput', false));
else
    pp.peph.clk = [];                       % SP3 시계 (5분 간격 선형 보간 → 수 cm 오차, test_peph)
end
MS = gnss_const().max_sat;
sats = (1:MS)';
ssys = sat_sys(sats);
if ~isfield(sp, 'by'), sp.by.G = sp; sp.sys = 'G'; end       % 예전 형식 (GPS 하나)
for s = sp.sys
    if s == 'R'
        error('ppp_products:sys', 'GLONASS PPP (FDMA, 수신기 채널 간 코드 Bias) 는 아직 지원하지 않습니다.');
    end
    have = any(any(isfinite(pp.peph.sp3.pos(:, ssys == s, 1)), 1));
    if ~have
        error('ppp_products:sys', 'SP3 (%s) 에 %s 위성 궤도가 없습니다. 이 시스템을 쓰려면 그 시스템이 들어 있는 제품 (예: MGEX) 이 필요합니다.', ...
            pp.peph.sp3.agency, s);
    end
    if ~isempty(pp.peph.clk) && ~any(pp.peph.clk.sys == s)
        error('ppp_products:sys', 'CLK 파일에 %s 위성 시계가 없습니다.', s);
    end
end

% 위성 안테나: 위성마다 자기 시스템의 ANTEX 주파수 코드 (시스템 문자 + 대역 번호 두 자리)
pp.pco = nan(MS, 3, nf); pp.spcv = cell(MS, 1);
for s = sp.sys, pp.pco(ssys == s, :, :) = 0; end
if pc.sat_ant
    tf = hdr.time_first;                    % [y mo d h mi s] (RINEX 'TIME OF FIRST OBS')
    [w0, t0] = cal2gpst(tf(1), tf(2), tf(3), tf(4), tf(5), tf(6));
    sa = read_antex_sat(abs_path(root, cfg.data.antex), w0, t0);
    for s = sats(ismember(ssys, sp.sys))'
        if ~sa(s).found, pp.pco(s, :, :) = NaN; continue; end
        b = sp.by.(ssys(s)).band;
        q = struct('nad', sa(s).nad, 'pcv', zeros(nf, numel(sa(s).nad)));
        for k = 1:nf
            i = find(strcmp(sa(s).code, sprintf('%c%02d', ssys(s), b(k) - '0')), 1);
            if isempty(i), pp.pco(s, :, k) = NaN; continue; end
            pp.pco(s, :, k) = sa(s).pco(i, :);
            q.pcv(k, :) = sa(s).pcv(i, :);
        end
        pp.spcv{s} = q;
    end
end

% 코드 Bias (OSB): 시스템별 코드
osb = pc.osb; if ~ischar(osb), o = {'off', 'on'}; osb = o{1 + logical(osb)}; end
pp.note = {};
if nargin > 3
    pp.note = [cover_note('정밀궤도(SP3)', pp.peph.sp3, span), cover_note('정밀시계(CLK)', pp.peph.clk, span)];
end
pp.osb_t0 = [NaN NaN];
pp.osb = nan(MS, nf);
for s = sp.sys, pp.osb(ssys == s, :) = 0; end
bs_info = 'OSB 미사용';
if strcmpi(osb, 'auto') && isempty(cfg.data.bia)
    pp.note{end + 1} = '코드 Bias 파일이 없어 Bias 보정 없이 측위했습니다. 위성 시계의 기준과 다른 신호를 쓰면 수렴이 늦어질 수 있습니다.';
elseif ~strcmpi(osb, 'off')
    if isempty(cfg.data.bia), error('ppp_products:bia', 'ppp.osb = "on" 에는 data.bia (Bias-SINEX OSB) 가 필요합니다.'); end
    fb = cellstr(cfg.data.bia); parts = {};
    pp.osb = repmat(pp.osb, 1, 1, numel(fb));
    for d = 1:numel(fb)
    bs = read_bias_sinex(abs_path(root, fb{d})); pp.osb_t0(d, :) = bs.t0;
    if numel(fb) > 1 && any(isnan(bs.t0)), error('ppp_products:bia', '코드 Bias 파일의 유효 기간을 읽을 수 없어 여러 파일을 함께 쓸 수 없습니다: %s', fb{d}); end
    for s = sp.sys
        cs = sp.by.(s).codes;
        m = ssys == s;
        for k = 1:nf
            j = find(strcmp(bs.code, cs{k}), 1);
            if isempty(j) || ~any(isfinite(bs.val(m, j)))
                ref = '';
                if isfield(bs.clk_ref_by, s), ref = bs.clk_ref_by.(s); end
                error('ppp_products:osb', 'OSB 파일에 %s %s Bias가 없습니다 (이 제품의 %s 위성 시계 기준: %s). 신호를 바꾸거나, 코드 Bias를 "사용 안 함" (ppp.osb = "off") 으로 두세요.', s, cs{k}, s, ref);
            end
            pp.osb(m, k, d) = bs.val(m, j);
        end
        if d == 1 && isfield(bs.clk_ref_by, s), parts{end + 1} = sprintf('%s %s', s, bs.clk_ref_by.(s)); end %#ok<AGROW>
    end
    end
    bs_info = sprintf('OSB 시계 기준 %s', strjoin(parts, ', '));
end

% 수신기 안테나: RTK 와 같은 함수 (이동국·기준국 자리에 같은 헤더)
c2 = cfg; c2.rtk.ant_corr = pc.ant_corr;
c2.rtk.ant_type_rover = ''; c2.rtk.ant_type_base = '';   % RTK 용 안테나 종류 지정은 PPP 에 쓰지 않는다 (헤더 값)
a = rtk_ant_setup(c2, hdr, hdr, sp, root);
if isempty(a), pp.antc = []; else, pp.antc = a.r; end

ck = pp.peph.clk;
if isempty(ck)
    % 5분 간격 시계의 직선 보간 오차: 정지는 하루 동안 평균되지만, 이동은 epoch 마다 위치에 바로 들어간다
    % (SUWN 하루, 12~24시간 3D RMS: 정지 6 → 3 mm, 이동 모델 20 → 88 mm, 최대 0.42 m)
    cks = 'SP3 시계'; t = '정밀시계 파일이 없어 SP3 의 시계를 썼습니다.';
    if strcmpi(pc.dynamics, 'kinematic')
        t = [t ' 이동 측위에서는 오차가 수십 cm 까지 커질 수 있으니, SP3 와 같은 기관·같은 제품의 30초 간격 CLK 파일을 넣는 것이 좋습니다.'];
    end
    pp.note{end + 1} = t;
else
    cks = sprintf('CLK %s %g s, %s', ck.ac, ck.dt, ck.pcv);
end
pp.info = sprintf('SP3 %s %s %g s (%d epoch), %s, %s', pp.peph.sp3.agency, pp.peph.sp3.frame, pp.peph.sp3.dt, ...
    numel(pp.peph.sp3.ts), cks, bs_info);
end

function t = cover_note(name, q, span)
% 제품이 관측 기간을 다 담지 않으면 알림 (그 시간에는 해가 없다). 한 간격까지는 넘어가도 된다
t = {};
if isempty(q), return; end
a = time_diff(span(1, 1), span(1, 2), q.week(1), q.tow(1)); b = time_diff(span(2, 1), span(2, 2), q.week(end), q.tow(end));
if a < -q.dt - 1 || b > q.dt + 1
    t = {sprintf('%s 파일이 관측 기간을 다 담지 않아 없는 시간에는 해가 없습니다 (파일 %s ~ %s). 그날의 파일을 함께 넣어 주세요.', name, stamp(q, 1), stamp(q, numel(q.tow)))};
end
end

function t = stamp(q, i)
t = gpst_str(q.week(i), q.tow(i), 'iso'); t = strrep(t{1}(1:16), 'T', ' ');
end

function p = abs_path(root, p)
if isempty(regexp(p, '^([A-Za-z]:[\\/]|[\\/])', 'once')), p = fullfile(root, p); end
end
