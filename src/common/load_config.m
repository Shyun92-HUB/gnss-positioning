function cfg = load_config(cfg_file, root)
% LOAD_CONFIG  기본 설정(config/default.json)에 사용자 설정 파일을 덮어써서 읽는다.
%
%   cfg = load_config(cfg_file)
%   cfg = load_config(cfg_file, root)
%   입력: cfg_file - 사용자 설정 JSON 경로 (빈 값이면 기본값만)
%         root     - 프로젝트 루트 (생략 시 이 파일 위치로부터 계산)
%   출력: cfg      - 설정 struct. cfg.root 에 루트 경로가 들어간다.
%
% 설계 이유:
%   - 설정을 JSON 으로 두면 MATLAB(jsondecode) 과 Python(json.load) 이 같은 파일을 읽는다.
%   - default.json 에 모든 키를 두고 사용자 파일은 바꿀 키만 적게 해서,
%     실험별 설정 파일이 짧고 "무엇을 바꿨는지" 가 바로 보이게 한다.
%   - 상대 경로는 프로젝트 루트 기준으로 해석한다(실행 위치에 무관).
%   - 허용되지 않은 옵션 값은 즉시 에러로 알린다(오타가 조용히 무시되는 것 방지).

if nargin < 2 || isempty(root)
    root = fileparts(fileparts(fileparts(mfilename('fullpath'))));  % src/common -> root
end

cfg = read_json(fullfile(root, 'config', 'default.json'));
if nargin >= 1 && ~isempty(cfg_file)
    if ~is_abs_path(cfg_file)
        cfg_file = fullfile(root, cfg_file);
    end
    user = read_json(cfg_file);
    cfg = merge_struct(cfg, user);
end
cfg.root = root;
if ~ischar(cfg.ppp.osb)                % 예전 설정의 true / false
    o = {'off', 'on'}; cfg.ppp.osb = o{1 + logical(cfg.ppp.osb)};
end
check_enum(cfg.motion, {'static', 'kinematic'}, 'motion');
check_enum(cfg.data.ref_type, {'input', 'mean'}, 'data.ref_type');
% 이동 측위: 움직이는 수신기에 정지 모델은 틀린 모델이므로 추정기도 이동 모델로 고정한다.
% 정지 측위에서는 *.dynamics 를 그대로 둔다 (정지한 수신기로 이동 모델을 시험하는 경우가 있음)
if strcmpi(cfg.motion, 'kinematic')
    cfg.ekf.dynamics = 'pv'; cfg.rtk.dynamics = 'kinematic'; cfg.ppp.dynamics = 'kinematic';
end
validate(cfg);
end

% ------------------------------------------------------------------------
function s = read_json(file)
if ~isfile(file)
    error('load_config:notFound', '설정 파일이 없습니다: %s', file);
end
s = jsondecode(fileread(file, 'Encoding', 'UTF-8'));   % 한글 라벨 등: 윈도 기본(CP949)이 아닌 UTF-8 로 읽음
end

function a = merge_struct(a, b)
% 재귀 병합: b 의 필드가 a 를 덮어쓴다. 둘 다 struct 이면 안쪽까지 병합.
fn = fieldnames(b);
for k = 1:numel(fn)
    f = fn{k};
    if isfield(a, f) && isstruct(a.(f)) && isstruct(b.(f)) && isscalar(b.(f))
        a.(f) = merge_struct(a.(f), b.(f));
    else
        a.(f) = b.(f);
    end
end
end

function tf = is_abs_path(p)
tf = ~isempty(regexp(p, '^([A-Za-z]:[\\/]|[\\/])', 'once'));
end

function validate(cfg)
check_enum(cfg.mode, {'spp', 'dgnss', 'rtk', 'ppp'}, 'mode');
% PPP (run_ppp, ppp_products)
p = cfg.ppp;
check_enum(p.dynamics, {'static', 'kinematic'}, 'ppp.dynamics');
check_enum(p.ant_corr, {'none', 'pco', 'pco_pcv'}, 'ppp.ant_corr');
check_enum(p.osb, {'auto', 'on', 'off'}, 'ppp.osb');
if ~all([p.std_pos_kin, p.std_clk, p.std_trop, p.std_isb0, p.std_amb0, p.min_sats, p.max_gap, p.init_iter] > 0) || ...
        any([p.q_pos_static, p.prn_trop, p.prn_isb, p.prn_amb] < 0)
    error('load_config:badValue', 'ppp 의 std_*, min_sats, max_gap, init_iter 는 0 보다 크고 q_pos_static, prn_* 는 0 이상이어야 합니다.');
end
if strcmpi(cfg.mode, 'ppp')
    if ~strcmpi(cfg.freq_mode, 'dual')
        error('load_config:badValue', 'ppp 모드는 이중 주파수 IF (freq_mode = "dual", 시스템마다 signals 코드 두 개) 만 지원합니다.');
    end
    if isempty(cfg.data.sp3)
        error('load_config:badValue', 'PPP 에는 정밀궤도 파일(data.sp3, SP3)이 필요합니다.');
    end
    if (p.sat_ant || ~strcmpi(p.ant_corr, 'none')) && isempty(cfg.data.antex)
        error('load_config:badValue', '위성 안테나(ppp.sat_ant)나 수신기 안테나(ppp.ant_corr) 보정에는 안테나 모델 파일(data.antex, ANTEX)이 필요합니다.');
    end
    if strcmpi(p.osb, 'on') && isempty(cfg.data.bia)
        error('load_config:badValue', '코드 Bias 보정(ppp.osb = "on")에는 코드 Bias 파일(data.bia, Bias-SINEX)이 필요합니다. 파일 없이 처리하려면 "auto" 또는 "off" 를 쓰세요.');
    end
end
check_enum(cfg.lsq.init, {'bancroft', 'zero'}, 'lsq.init');
check_enum(cfg.dgnss.iono, {'none', 'klobuchar', 'auto'}, 'dgnss.iono');
if ~(isnumeric(cfg.dgnss.iono_auto_km) && isscalar(cfg.dgnss.iono_auto_km) && cfg.dgnss.iono_auto_km >= 0)
    error('load_config:badValue', 'dgnss.iono_auto_km 는 0 이상의 숫자(km)여야 합니다.');
end
check_enum(cfg.dgnss.trop, {'none', 'nmf_hydro', 'saastamoinen'}, 'dgnss.trop');
if strcmpi(cfg.mode, 'dgnss') && (isempty(cfg.data.base_obs) || numel(cfg.data.base_xyz) ~= 3)
    error('load_config:badValue', 'DGNSS 에는 기준국 관측 파일(data.base_obs)과 기준국 좌표(data.base_xyz, ECEF X, Y, Z)가 모두 필요합니다.');
end
% 시스템 (다중 GNSS): G, E, J, C, R 중에서, 중복 없이. 첫 시스템이 수신기 시계의 기준이다.
sysl = cellstr(cfg.systems);
if isempty(sysl) || any(~ismember(sysl, {'G', 'E', 'J', 'C', 'R'})) || numel(unique(sysl)) ~= numel(sysl)
    error('load_config:badValue', 'systems 는 "G", "E", "J", "C", "R" 중에서 중복 없이 골라야 합니다 (현재: %s).', strjoin(sysl, ', '));
end
% RTK 다중 GNSS: CDMA 시스템(G, E, J, C)만. GLONASS FDMA 는 위성마다 파장이 다르고 수신기 채널간 위상 Bias(IFB)가
%   있어 DD 모호정수가 정수가 되지 않으므로 아직 지원하지 않는다 (RTKLIB glomodear 에 해당하는 처리가 필요).
if any(strcmp(sysl, 'R')) && ~any(strcmpi(cfg.mode, {'spp', 'dgnss'}))
    error('load_config:badValue', 'GLONASS (systems = %s)는 현재 spp, dgnss 모드만 지원합니다.', strjoin(sysl, ', '));
end
if ~(isnumeric(cfg.weight.efact_glo) && isscalar(cfg.weight.efact_glo) && cfg.weight.efact_glo > 0)
    error('load_config:badValue', 'weight.efact_glo 는 양수여야 합니다.');
end
for q = {'snr_mask_dbhz', 'snr_mask2_dbhz'}
    if ~(isnumeric(cfg.(q{1})) && isscalar(cfg.(q{1})) && cfg.(q{1}) >= 0)
        error('load_config:badValue', '%s 는 0 이상의 숫자(dBHz)여야 합니다. 0 이면 끕니다.', q{1});
    end
end
check_enum(cfg.gal_nav, {'inav', 'fnav'}, 'gal_nav');
check_enum(cfg.nav_compat, {'none', 'rtklib'}, 'nav_compat');
if ~(islogical(cfg.qzss_isb) && isscalar(cfg.qzss_isb))
    error('load_config:badValue', 'qzss_isb 는 true 또는 false 여야 합니다.');
end
if ~cfg.qzss_isb && any(strcmp(sysl, 'J')) && ~strcmp(sysl{1}, 'G')
    error('load_config:badValue', 'qzss_isb = false (QZSS 가 GPS 시계를 같이 씀) 에는 systems 의 첫 시스템이 "G" 여야 합니다.');
end
if ~(cfg.ekf.q_isb >= 0 && cfg.ekf.init_sigma_isb > 0)
    error('load_config:badValue', 'ekf.q_isb 는 0 이상, ekf.init_sigma_isb 는 0 보다 커야 합니다.');
end
% 신호·주파수 (signal_plan 이 코드 형식, dual 의 두 대역 등을 검사)
check_enum(cfg.freq_mode, {'single', 'dual'}, 'freq_mode');
sp = signal_plan(cfg);
% SPP 는 위성 쪽 코드 Bias(TGD)가 차분으로 소거되지 않아, 방송 TGD 가 정의된 신호만 쓴다:
%   GPS·QZSS L1, Galileo E1 (BGD), BeiDou B1I (TGD1, 대역 '2'), GLONASS G1 (τn 이 G1 기준, 대역 '1')
prim = struct('G', '1', 'E', '1', 'J', '1', 'C', '2', 'R', '1');
bands_ok = arrayfun(@(s) all(sp.by.(s).band == prim.(s)), sp.sys);
if strcmpi(cfg.mode, 'spp') && (sp.nf ~= 1 || ~all(bands_ok))
    error('load_config:badValue', ['spp 모드는 현재 단일 주파수 L1/E1/B1I/G1 (예: signals.G = "C1C", signals.E = "C1X", ' ...
        'signals.C = "C2I", signals.R = "C1C", freq_mode = "single")만 지원합니다.']);
end
if ~(isnumeric(cfg.dgnss.if_var_factor) && isscalar(cfg.dgnss.if_var_factor) && cfg.dgnss.if_var_factor > 0)
    error('load_config:badValue', 'dgnss.if_var_factor 는 양수여야 합니다.');
end
check_enum(cfg.signal_check.on_fail, {'warn', 'error'}, 'signal_check.on_fail');
if ~(cfg.signal_check.min_frac >= 0 && cfg.signal_check.min_frac <= 1)
    error('load_config:badValue', 'signal_check.min_frac 는 0~1 이어야 합니다.');
end
check_enum(cfg.estimator, {'lsq', 'ekf'}, 'estimator');
check_enum(cfg.iono, {'none', 'klobuchar'}, 'iono');
check_enum(cfg.trop, {'none', 'saastamoinen'}, 'trop');
check_enum(cfg.weight.type, {'equal', 'elevation', 'rtklib'}, 'weight.type');
check_enum(cfg.ekf.dynamics, {'pv', 'static'}, 'ekf.dynamics');
check_enum(cfg.ekf.clock_model, {'allan', 'white'}, 'ekf.clock_model');
if ~(cfg.ekf.nis_alpha > 0 && cfg.ekf.nis_alpha < 1) || cfg.ekf.nis_max_fail < 1
    error('load_config:badValue', 'ekf.nis_alpha 는 (0, 1), ekf.nis_max_fail 은 1 이상이어야 합니다.');
end
if cfg.ekf.min_sats < 1
    error('load_config:badValue', 'ekf.min_sats 는 1 이상이어야 합니다.');
end
% RTK (detect_slip 등)
check_enum(cfg.rtk.slip_method, {'turboedit', 'gf', 'lli', 'gf_mw'}, 'rtk.slip_method');
check_enum(cfg.rtk.dynamics, {'static', 'kinematic'}, 'rtk.dynamics');
% 모호정수 결정: 서로 독립인 세 축 (GUI 에서도 따로 고른다)
%   ar_enable (고정 사용 여부) · ar_mode (고정한 정수를 필터에 어떻게 쓰나) · ar_subset (무엇을 고정하나)
if ~(islogical(cfg.rtk.ar_enable) || isnumeric(cfg.rtk.ar_enable)) || ~isscalar(cfg.rtk.ar_enable)
    error('load_config:badValue', 'rtk.ar_enable 은 true / false 여야 합니다.');
end
cfg.rtk.ar_enable = logical(cfg.rtk.ar_enable);
if ischar(cfg.rtk.ar_mode) && strcmpi(cfg.rtk.ar_mode, 'off')
    error('load_config:badValue', 'rtk.ar_mode = "off" 는 없어졌습니다. 고정을 끄려면 rtk.ar_enable = false 를 쓰세요.');
end
check_enum(cfg.rtk.ar_mode, {'continuous', 'fix_and_hold'}, 'rtk.ar_mode');
check_enum(cfg.rtk.ar_subset, {'full', 'success_rate', 'elevation'}, 'rtk.ar_subset');
if ~(cfg.rtk.ar_subset_p0 > 0 && cfg.rtk.ar_subset_p0 < 1)
    error('load_config:badValue', 'rtk.ar_subset_p0 (부분 고정 성공률 하한) 는 (0, 1) 이어야 합니다.');
end
if ~all([cfg.rtk.ar_ratio, cfg.rtk.ar_min_amb, cfg.rtk.fix_res_thres, cfg.rtk.hold_min_fix, cfg.rtk.hold_var] > 0)
    error('load_config:badValue', 'rtk.ar_ratio, ar_min_amb, fix_res_thres, hold_min_fix, hold_var 는 0 보다 커야 합니다.');
end
check_enum(cfg.rtk.trop, {'none', 'nmf_hydro', 'saastamoinen'}, 'rtk.trop');
check_enum(cfg.rtk.iono, {'none', 'est', 'auto'}, 'rtk.iono');
if ~(cfg.rtk.std_iono > 0 && cfg.rtk.prn_iono >= 0 && isscalar(cfg.rtk.iono_auto_km) && cfg.rtk.iono_auto_km >= 0)
    error('load_config:badValue', 'rtk.std_iono 는 0 보다 커야 하고 prn_iono, iono_auto_km 는 0 이상이어야 합니다.');
end
check_enum(cfg.rtk.trop_est, {'none', 'est', 'auto'}, 'rtk.trop_est');
check_enum(cfg.rtk.bds_geo_igso_ar, {'float', 'exclude', 'fix'}, 'rtk.bds_geo_igso_ar');
check_enum(cfg.rtk.ant_corr, {'none', 'pco', 'pco_pcv'}, 'rtk.ant_corr');
if ~ischar(cfg.rtk.ant_type_rover) || ~ischar(cfg.rtk.ant_type_base)
    error('load_config:badValue', 'rtk.ant_type_rover / ant_type_base 는 문자열이어야 합니다 (예 "TRM57971.00 NONE", "" = RINEX 헤더 값).');
end
if strcmpi(cfg.mode, 'rtk') && ~strcmpi(cfg.rtk.ant_corr, 'none') && isempty(cfg.data.antex)
    error('load_config:badValue', 'rtk.ant_corr = %s 에는 data.antex (ANTEX 파일 경로) 가 필요합니다.', cfg.rtk.ant_corr);
end
if ~(cfg.rtk.std_trop > 0 && cfg.rtk.prn_trop >= 0 && isscalar(cfg.rtk.trop_auto_km) && cfg.rtk.trop_auto_km >= 0)
    error('load_config:badValue', 'rtk.std_trop 는 0 보다 커야 하고 prn_trop, trop_auto_km 는 0 이상이어야 합니다.');
end
if ~all([cfg.rtk.std_amb0, cfg.rtk.max_age_s, cfg.rtk.max_gap, cfg.rtk.min_sats] > 0) || cfg.rtk.prn_amb < 0
    error('load_config:badValue', 'rtk.std_amb0, max_age_s, max_gap, min_sats 는 0 보다 커야 하고 prn_amb ≥ 0 이어야 합니다.');
end
r = cfg.rtk;
if ~all([r.slip_gf_m, r.max_out_s, r.slip_mw_k, r.slip_mw_sig_min, r.slip_mw_sig_init, r.slip_mw_min_n, r.slip_mw_tau_s] > 0)
    error('load_config:badValue', 'rtk 의 slip_*, max_out_s 값은 0 보다 커야 합니다.');
end
check_enum(r.slip_lli, {'reset', 'verify'}, 'rtk.slip_lli');
if ~(r.slip_lli_gf_m > 0 && r.slip_lli_gap_s > 0)
    error('load_config:badValue', 'rtk.slip_lli_gf_m, slip_lli_gap_s 는 0 보다 커야 합니다.');
end
% err_corr_s: 'auto' (dynamics 에 따라 err_corr_static_s / err_corr_kin_s) 또는 숫자 [s]
if ischar(r.err_corr_s) || isstring(r.err_corr_s)
    check_enum(char(r.err_corr_s), {'auto'}, 'rtk.err_corr_s');
elseif ~(isscalar(r.err_corr_s) && r.err_corr_s >= 0)
    error('load_config:badValue', 'rtk.err_corr_s 는 ''auto'' 또는 0 이상의 숫자여야 합니다.');
end
if ~(isscalar(r.err_corr_static_s) && r.err_corr_static_s >= 0 && isscalar(r.err_corr_kin_s) && r.err_corr_kin_s >= 0)
    error('load_config:badValue', 'rtk.err_corr_static_s, err_corr_kin_s 는 0 이상이어야 합니다.');
end
% 위성 단위 이상치 검출·제거 (fde_lsq, ekf_update)
check_enum(cfg.fde.method, {'none', 'wtest', 'raim'}, 'fde.method');
check_enum(cfg.fde.trigger, {'always', 'global'}, 'fde.trigger');
if ~(cfg.fde.alpha > 0 && cfg.fde.alpha < 0.5) || ~(cfg.fde.power > 0 && cfg.fde.power < 1)
    error('load_config:badValue', 'fde.alpha 는 (0, 0.5), fde.power 는 (0, 1) 이어야 합니다.');
end
if cfg.fde.max_exclude < 0 || cfg.fde.max_exclude ~= round(cfg.fde.max_exclude)
    error('load_config:badValue', 'fde.max_exclude 는 0 이상의 정수여야 합니다.');
end
end

function check_enum(val, allowed, name)
if ~any(strcmpi(val, allowed))
    error('load_config:badValue', '설정 %s = "%s" 는 지원하지 않습니다. 가능한 값: %s', ...
        name, val, strjoin(allowed, ', '));
end
end
