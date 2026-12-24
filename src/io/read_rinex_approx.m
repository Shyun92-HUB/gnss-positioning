function [xyz, marker] = read_rinex_approx(file)
% READ_RINEX_APPROX  RINEX 관측 파일의 헤더만 읽어 근사 좌표를 돌려준다 (관측값은 읽지 않아 하루 파일도 바로 끝남)
%   [xyz, marker] = read_rinex_approx(file)
%   출력: xyz - 'APPROX POSITION XYZ' (1×3 ECEF [m]). 없거나 0 이거나 관측 파일이 아니면 NaN,  marker - 관측소 이름
% 설계 이유: GUI 가 파일을 고르는 즉시 기준국 좌표와 견주는 데 쓴다. CRINEX(.crx)도 헤더는 압축하지 않은 글이라 그대로 읽힌다.
xyz = nan(1, 3); marker = '';
fid = fopen(file, 'r');
if fid < 0, return; end
c = onCleanup(@() fclose(fid));
for k = 1:2000                    % 헤더가 끝나지 않는 파일(관측 파일이 아님)에서 멈추기 위한 한도
    ln = fgetl(fid);
    if ~ischar(ln), return; end
    if numel(ln) <= 60, continue; end
    switch strtrim(ln(61:end))
        case 'MARKER NAME',         marker = strtrim(ln(1:60));
        case 'APPROX POSITION XYZ'
            v = sscanf(ln(1:42), '%f')';
            if numel(v) == 3 && norm(v) > 6e6, xyz = v; end      % 0, 0, 0 으로 비워 둔 파일은 없는 것으로 본다
        case 'END OF HEADER',       return;
    end
end
end
