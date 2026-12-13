function C = rtk_rtklib_cases(root)
% RTK_RTKLIB_CASES  (테스트용) RTK RTKLIB 비교 경우 목록:
%   기선 × (L1+L2 정지, L1+L2 이동, L1 정지 — 전리층 무시) + (L1+L2 정지, 이동 — 전리층 추정).
%
%   C(k).name, .cfg (이 프로그램 설정), .conf (RTKLIB 설정 파일), .pos (RTKLIB 결과),
%   .rover, .base, .nav (rnx2rtkp 입력. Hatanaka(.crx) 는 프로그램이 만든 .rnx 캐시)
% RTKLIB 실행 (PowerShell, 저장소 루트에서):
%   & "<RTKLIB_2_4_3>\bin\rnx2rtkp.exe" -k <conf> -o <pos> <rover> <base> <nav>
base_cfg = {'sejn_cnju', 'config/sejn_cnju_dgnss_lsq.json';
            'suwn_ansg', 'config/suwn_ansg_dgnss_lsq.json';
            'chwn_pusn', 'config/chwn_pusn_dgnss_lsq.json'};
% 4 열: rtk.iono. 'none' = RTKLIB ionoopt off, 'est' = 전리층 추정 (RTKLIB est-stec, 파일 *_ion)
% 5 열: rtk.trop_est. 'none' = RTKLIB tropopt off, 'est' = 천정 습윤지연 추정 (RTKLIB est-ztd, 파일 *_trp)
var = {'dual_static',         'dual',   'static',    'none', 'none';
       'dual_kin',            'dual',   'kinematic', 'none', 'none';
       'l1_static',           'single', 'static',    'none', 'none';
       'dual_static_ion',     'dual',   'static',    'est',  'none';
       'dual_kin_ion',        'dual',   'kinematic', 'est',  'none';
       'dual_static_trp',     'dual',   'static',    'none', 'est';
       'dual_kin_trp',        'dual',   'kinematic', 'none', 'est';
       'dual_static_ant',     'dual',   'static',    'none', 'none';
       'dual_static_ion_ant', 'dual',   'static',    'est',  'none'};
% 이름이 _ant 로 끝나면 rtk.ant_corr = 'pco_pcv' (data.antex = data/antex/igs20.atx, RTKLIB anttype '*')
% 전리층·대류권 추정은 서로 독립인 설정이다 (rtk.iono, rtk.trop_est). 여기서는 각각의 효과를 따로 본다.
C = struct('name', {}, 'cfg', {}, 'conf', {}, 'pos', {}, 'rover', {}, 'base', {}, 'nav', {});
for b = 1:size(base_cfg, 1)
    c0 = load_config(base_cfg{b, 2}, root);
    for v = 1:size(var, 1)
        c = c0;
        c.mode = 'rtk'; c.output.name = '';
        c.freq_mode = var{v, 2}; c.rtk.dynamics = var{v, 3}; c.rtk.iono = var{v, 4}; c.rtk.trop_est = var{v, 5};
        if endsWith(var{v, 1}, '_ant')
            c.rtk.ant_corr = 'pco_pcv'; c.data.antex = 'data/antex/igs20.atx';
        else
            c.rtk.ant_corr = 'none';
        end
        if strcmp(var{v, 2}, 'dual'), c.signals.G = {'C1C'; 'C2W'}; else, c.signals.G = 'C1C'; end
        nm = sprintf('%s_rtk_%s', base_cfg{b, 1}, var{v, 1});
        k = numel(C) + 1;
        C(k).name = nm;
        C(k).cfg = c;
        C(k).conf = fullfile('data', 'rtklib', [nm '_rtklib.conf']);
        C(k).pos = fullfile('data', 'rtklib', [nm '.pos']);
        C(k).rover = rnx(c.data.obs);
        C(k).base = rnx(c.data.base_obs);
        C(k).nav = c.data.nav;
    end
end
end

function p = rnx(p)
p = regexprep(p, '\.crx$', '.rnx');
end
