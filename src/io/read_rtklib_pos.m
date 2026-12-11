function sol = read_rtklib_pos(file, leap_sec)
% READ_RTKLIB_POS  RTKLIB .pos 결과 파일을 sol 과 같은 구조로 읽는다 (비교·겹쳐 그리기용).
%
%   sol = read_rtklib_pos(file)
%   sol = read_rtklib_pos(file, leap_sec)    % UTC/JST 출력일 때 GPST-UTC (기본 18 s, 2017 이후)
%
% 지원 형식 (RTKLIB 2.4.x / demo5 의 solution 출력 옵션):
%   시각: 'yyyy/mm/dd hh:mm:ss.sss' (GPST, UTC, JST)  또는  'week tow' (GPST)
%   위치: llh(deg)      lat lon h  Q ns sdn sde sdu sdne sdeu sdun [age ratio ...]
%         xyz-ecef(m)   x y z      Q ns sdx sdy sdz sdxy sdyz sdzx [age ratio ...]
%   (위경도 d°m's" 형식, ENU-baseline 형식은 미지원 → 에러)
% 출력: week, tow (GPST), x (ECEF), Pxyz (N×3×3), q, ns, valid (=q>0), age, ratio, timesys, posfmt
%
% 공분산 복원: RTKLIB 은 공분산 c 를 sqvar(c) = sign(c)·√|c| 로 저장하므로  c = s·|s|.
%   llh 형식은 해 위치의 ENU 공분산이므로 Pxyz = Rᵀ Penu R 로 ECEF 로 돌린다.
% 설계 이유: 비교 함수가 내 해와 RTKLIB 해를 같은 필드(week, tow, x, Pxyz)로 다루게 해서
%   형식 차이가 분석 코드로 새어 나가지 않게 한다.

if nargin < 2, leap_sec = 18; end
txt = fileread(file);
lines = regexp(txt, '\r?\n', 'split');
timesys = 'GPST'; posfmt = '';
data = {};
for k = 1:numel(lines)
    L = lines{k};
    if isempty(strtrim(L)), continue; end
    if L(1) == '%'
        if contains(L, 'latitude(deg)'), posfmt = 'llh';
        elseif contains(L, 'x-ecef(m)'), posfmt = 'xyz';
        elseif contains(L, 'latitude(d''') || contains(L, 'e-baseline'), posfmt = 'unsupported';
        end
        t = regexp(L, '^%\s+(GPST|UTC|JST)\s', 'tokens', 'once');
        if ~isempty(t), timesys = t{1}; end
        continue;
    end
    data{end + 1} = L; %#ok<AGROW>
end
if strcmp(posfmt, 'unsupported') || isempty(posfmt)
    error('read_rtklib_pos:format', '지원하지 않는 .pos 위치 형식입니다 (llh(deg) 또는 xyz-ecef 만): %s', file);
end

N = numel(data);
sol.week = nan(N, 1); sol.tow = nan(N, 1); sol.x = nan(N, 3); sol.Pxyz = nan(N, 3, 3);
sol.q = zeros(N, 1); sol.ns = zeros(N, 1); sol.age = nan(N, 1); sol.ratio = nan(N, 1);
for k = 1:N
    tk = strsplit(strtrim(data{k}));
    if contains(tk{1}, '/')
        ymd = sscanf(tk{1}, '%d/%d/%d'); hms = sscanf(tk{2}, '%d:%d:%f');
        [w, t] = cal2gpst(ymd(1), ymd(2), ymd(3), hms(1), hms(2), hms(3));
        switch timesys
            case 'UTC', t = t + leap_sec;
            case 'JST', t = t + leap_sec - 9 * 3600;
        end
        w = w + floor(t / 604800); t = t - floor(t / 604800) * 604800;
    else
        w = str2double(tk{1}); t = str2double(tk{2});
    end
    sol.week(k) = w; sol.tow(k) = t;
    v = str2double(tk(3:end));
    sol.q(k) = v(4); sol.ns(k) = v(5);
    if numel(v) >= 13, sol.age(k) = v(12); sol.ratio(k) = v(13); end
    s = v(6:11);
    c = s .* abs(s);                                   % sqvar 역변환
    if strcmp(posfmt, 'llh')
        llh = [v(1) * pi / 180, v(2) * pi / 180, v(3)];
        sol.x(k, :) = llh2ecef(llh);
        % s = [sdn sde sdu sdne sdeu sdun] → ENU 순서 [e n u]
        Pe = [s(2)^2, c(4), c(5);
              c(4), s(1)^2, c(6);
              c(5), c(6), s(3)^2];
        R = rot_ecef2enu(llh(1), llh(2));
        sol.Pxyz(k, :, :) = R' * Pe * R;
    else
        sol.x(k, :) = v(1:3);
        % s = [sdx sdy sdz sdxy sdyz sdzx]
        sol.Pxyz(k, :, :) = [s(1)^2, c(4), c(6);
                             c(4), s(2)^2, c(5);
                             c(6), c(5), s(3)^2];
    end
end
sol.valid = sol.q > 0;
sol.timesys = timesys;
sol.posfmt = posfmt;
end
