function write_rinex2_obs(file, obs, types_v2, map, ep_sel)
% WRITE_RINEX2_OBS  (테스트 도구) read_rinex_obs 결과 일부를 RINEX 2.11 관측 형식으로 쓴다.
%
%   write_rinex2_obs(file, obs, types_v2, map, ep_sel)
%   types_v2 - 예: {'C1','L1','S1','P2','L2','S2'}
%   map      - map.(sys) = types_v2 와 같은 길이의 RINEX 3 코드 cell (예: map.G = {'C1C',...})
%   ep_sel   - 쓸 epoch 번호들
%
% 목적: 2.11 실데이터가 없으므로, 3.04 데이터를 2.11 규격(RINEX 2.11 문서의 열 위치)대로
%   다시 써서 2.11 파서를 검증한다. 12개 초과 위성 목록의 연속 줄, 5개 초과 관측의
%   줄바꿈, PRN 앞자리 0 등 2.11 형식의 까다로운 부분이 모두 포함되게 한다.

sys_list = fieldnames(map);
sys_list = [sys_list{:}];
fid = fopen(file, 'w');
fprintf(fid, '%9.2f%11s%-20s%-20s%s\n', 2.11, '', 'OBSERVATION DATA', 'M (MIXED)', 'RINEX VERSION / TYPE');
fprintf(fid, '%-60s%s\n', obs.header.marker, 'MARKER NAME');
fprintf(fid, '%14.4f%14.4f%14.4f%18s%s\n', obs.header.approx_xyz, '', 'APPROX POSITION XYZ');
fprintf(fid, '%14.4f%14.4f%14.4f%18s%s\n', 0, 0, 0, '', 'ANTENNA: DELTA H/E/N');
s = sprintf('%6d', numel(types_v2));
for k = 1:numel(types_v2)
    s = [s sprintf('    %2s', types_v2{k})]; %#ok<AGROW>
end
fprintf(fid, '%-60s%s\n', s, '# / TYPES OF OBSERV');
fprintf(fid, '%10.3f%50s%s\n', obs.header.interval, '', 'INTERVAL');
fprintf(fid, '%-60s%s\n', '', 'END OF HEADER');

for e = ep_sel(:)'
    rows = find(obs.epoch_idx == e & ismember(obs.sys, sys_list));
    [y, mo, d, h, mi, sec] = gpst2cal(obs.ep_week(e), obs.ep_tow(e));
    ids = arrayfun(@(r) sprintf('%c%02d', obs.sys(r), obs.prn(r)), rows, 'UniformOutput', false);
    n = numel(rows);
    line = sprintf(' %02d %2d %2d %2d %2d%11.7f  %1d%3d', mod(y, 100), mo, d, h, mi, sec, 0, n);
    for k = 1:n
        if k > 1 && mod(k - 1, 12) == 0
            fprintf(fid, '%s\n', line);
            line = blanks(32);
        end
        line = [line ids{k}]; %#ok<AGROW>
    end
    fprintf(fid, '%s\n', line);

    for r = rows'
        codes = map.(obs.sys(r));
        f = '';
        for k = 1:numel(types_v2)
            q = find(strcmp(obs.codes, codes{k}), 1);
            v = obs.val(r, q); li = obs.lli(r, q); si = obs.ssi(r, q);
            if isnan(v), fv = blanks(14); else, fv = sprintf('%14.3f', v); end
            if isnan(li), cl = ' '; else, cl = char('0' + li); end
            if isnan(si), cs = ' '; else, cs = char('0' + si); end
            f = [f fv cl cs]; %#ok<AGROW>
            if mod(k, 5) == 0 || k == numel(types_v2)
                fprintf(fid, '%s\n', deblank(f));
                f = '';
            end
        end
    end
end
fclose(fid);
end
