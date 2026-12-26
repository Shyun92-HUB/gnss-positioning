function check_inputs(cfg)
% CHECK_INPUTS  측위에 필요한 입력 파일이 있는지 실행 전에 확인하고, 없으면 무엇이 없는지 한 번에 알린다.
%   방식별로 쓰는 파일만 본다. 관측·방송궤도력은 필수, 나머지는 설정에 적혀 있으면 확인.
%   (dgnss, rtk 의 기준국과 ppp 의 SP3 필수 여부는 load_config 가 검사)
c = {'data.obs', '이동국 관측 파일', true; 'data.nav', '방송궤도력', true};
switch lower(cfg.mode)
    case 'dgnss', c = [c; {'data.base_obs', '기준국 관측 파일', false}];
    case 'rtk'
        c = [c; {'data.base_obs', '기준국 관측 파일', false}];
        if ~strcmpi(cfg.rtk.ant_corr, 'none'), c = [c; {'data.antex', '안테나 모델', false}]; end      % 보정을 끄면 읽지 않는다
    case 'ppp'
        c = [c; {'data.sp3', '정밀궤도 SP3', false; 'data.clk', '정밀시계 CLK', false}];
        if ~strcmpi(cfg.ppp.osb, 'off'), c = [c; {'data.bia', '코드 Bias BIA', false}]; end
        if cfg.ppp.sat_ant || ~strcmpi(cfg.ppp.ant_corr, 'none'), c = [c; {'data.antex', '안테나 모델', false}]; end
end
msg = {};
for k = 1:size(c, 1)
    p = cellstr(cfg_get(cfg, c{k, 1}));
    p = p(~cellfun(@isempty, p));
    if isempty(p) && c{k, 3}, msg{end + 1} = [c{k, 2} '을(를) 골라 주세요.']; end %#ok<AGROW>
    if numel(p) > 1 && any(strcmp(c{k, 1}, {'data.clk', 'data.bia', 'data.antex'})), msg{end + 1} = [c{k, 2} '은(는) 파일 하나만 넣어 주세요.']; end %#ok<AGROW>
    for j = 1:numel(p)
        q = p{j};
        if isempty(regexp(q, '^([A-Za-z]:[\\/]|[\\/])', 'once')), q = fullfile(cfg.root, q); end
        if ~isfile(q), msg{end + 1} = sprintf('%s이(가) 없습니다: %s', c{k, 2}, p{j}); end %#ok<AGROW>
    end
end
if ~isempty(msg), error('gui:input', '%s', strjoin(msg, newline)); end
end
