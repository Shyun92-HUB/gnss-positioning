function test_ant_zero_baseline()
% TEST_ANT_ZERO_BASELINE  영기선 시험: RTK 가 수신기 안테나 정보(시스템·주파수별 PCO, 안테나 높이)를
%   위치 해에 정확히 반영하는지 끝에서 끝까지(파일 읽기 → 측정 모델 → 필터 → 고정해) 확인한다.
%
% 방법: 이동국 = 기준국 = CHWN 같은 관측 파일 (실제 기선 0, 실제 안테나 TRM59800.00 SCIS).
%   이동국 안테나만 다른 종류(LEIAR25.R3 LEIT)라고 지정하고 rtk.ant_corr = 'pco' 로 푼다.
%   모델은 위상중심 = 표지 + off 이므로 두 쪽 위상중심이 같으려면
%       r̂ + off_r = r + off_b   →   r̂ − r = off_b − off_r      (ENU, 주파수별, off = PCO + [ΔE ΔN ΔH])
%   단일 주파수에서는 이 값이 정확한 기대값이다. 기대값은 read_antex 를 쓰지 않고 ANTEX 원문을
%   이 파일 안에서 따로 읽어 만든다 (읽기 함수의 오류도 걸러내도록 독립 경로로 둔다).
%   안테나 높이: 헤더 ANTENNA: DELTA H 만 +0.1 m 바꾼 사본을 이동국으로 → r̂ − r = [0 0 −0.1] m.
%
% 왜 단일 주파수로만 보나: 이중 주파수에서는 일부러 틀린 안테나 때문에 L1·L2 가 서로 다른 위치를
%   원한다. 해는 두 값의 가중 타협이 되는데, 모호정수 과정잡음이 사이클 단위라 파장이 긴 L2 의
%   영향이 약해져 단순 평균과 약 2 mm 다르다 (prn_amb = 0 이면 평균과 0.04 mm 이내, 2026-12-21 확인).
%   그래서 주파수마다 단일 주파수로 따로 확인한다.
%
% 한계: igs20.atx 에서 LEIAR25.R3 LEIT·TRM59800.00 SCIS 의 E01, J01, J02 는 GPS 값과 숫자가 같아
%   시스템 구별이 안 된다. 그래서 GPS 와 값이 다른 E07, C02, C06 으로 시스템별 항목을 확인한다.
%   PCV 는 고도각마다 달라 정확한 기대값이 없으므로 여기서는 보지 않는다 (test_antex 에서 함수 단위 확인).
%
% 자료: data/raw/daily/CHWN00KOR_R_20263350000_01D_30S_MO.rnx, data/antex/igs20.atx (없으면 건너뜀).
%   실행 시간을 줄이려고 앞 3 시간(360 epoch)만 잘라 임시 사본으로 쓰고 끝나면 지운다.
fprintf('test_ant_zero_baseline\n');
root = fileparts(fileparts(mfilename('fullpath')));
atx = fullfile(root, 'data', 'antex', 'igs20.atx');
obs = fullfile(root, 'data', 'raw', 'daily', 'CHWN00KOR_R_20263350000_01D_30S_MO.rnx');
if ~isfile(atx) || ~isfile(obs)
    fprintf('  [skip] igs20.atx 또는 CHWN RINEX 3 파일 없음\n'); return;
end
tic;
A = raw_pco(atx, {'TRM59800.00     SCIS', 'LEIAR25.R3      LEIT'});    % 1 기준국(실제), 2 이동국(지정)

% 앞 3 시간 사본, 그리고 ΔH 만 +0.1 m 바꾼 사본
t = fileread(obs);
cut = regexp(t, '\n> 2026 12 01 03 00 ', 'once');
check(~isempty(cut), '관측 파일에서 03:00 epoch 를 찾음 (앞 3 시간 자르기)');
t = t(1:cut);
f3 = [tempname '_chwn3h.rnx']; fdh = [tempname '_chwn3h_dh.rnx'];
cleanup = onCleanup(@() delete_if([f3; {fdh}]));  %#ok<NASGU>
write_text(f3, t);
[i0, i1] = regexp(t, '[^\n]*ANTENNA: DELTA H/E/N', 'once');
ln = t(i0:i1); dh = sscanf(ln(1:42), '%f')';
write_text(fdh, [t(1:i0 - 1) sprintf('%14.4f%14.4f%14.4f', dh(1) + 0.1, dh(2), dh(3)) ln(43:end) t(i1 + 1:end)]);

xyz = [-3260411.2940, 4070678.4190, 3659345.2850];           % CHWN NGII 성과 (표지)
c0 = load_config('config/sejn_cnju_rtk.json', root);
c0.root = root; c0.output.name = '';
c0.data.obs = f3; c0.data.base_obs = f3; c0.data.ref_xyz = xyz; c0.data.base_xyz = xyz;
c0.data.nav = fullfile(root, 'data', 'raw', 'daily', 'BRDC00IGS_R_20263350000_01D_MN.rnx');
c0.data.antex = atx;
c0.freq_mode = 'single';
c0.rtk.dynamics = 'static'; c0.rtk.iono = 'none'; c0.rtk.ar_enable = true; c0.rtk.ant_corr = 'pco';
c0.rtk.ant_type_rover = 'LEIAR25.R3 LEIT'; c0.rtk.ant_type_base = '';

% {시스템, 신호, ANTEX 코드}
cases = {'G', 'C1C', 'G01'; 'G', 'C2W', 'G02'; 'E', 'C7X', 'E07'; 'C', 'C2I', 'C02'; 'C', 'C6I', 'C06'};
fprintf('  %-16s | fix     | 측정 E N U [mm]         | 기대 E N U [mm]         | 차 최대\n', '경우');
for k = 1:size(cases, 1)
    s = cases{k, 1}; c = c0; c.systems = {s}; c.signals = struct(s, {cases(k, 2)});
    d = get_pco(A(1), cases{k, 3}) - get_pco(A(2), cases{k, 3});     % off_b − off_r, [N E U] mm
    one(sprintf('%s %s (%s)', s, cases{k, 2}, cases{k, 3}), c, xyz, d([2 1 3]));
end
% 안테나 높이: 종류는 헤더 그대로(양쪽 같은 PCO), 이동국 ΔH 만 +0.1 m
c = c0; c.systems = {'G'}; c.signals = struct('G', {{'C1C'}});
c.data.obs = fdh; c.rtk.ant_type_rover = '';
one('G C1C ΔH +0.1 m', c, xyz, [0 0 -100]);
fprintf('  (%.0f s)\n', toc);
end

function one(name, c, xyz, ex)
% 한 경우 실행 → 고정해 위치 중앙값의 ENU 이동량을 기대값과 비교 (허용 0.2 mm, 고정률 ≥ 90%)
evalc('s = run_positioning(c);');
fx = s.q == 1 & all(isfinite(s.x), 2);
check(mean(fx) >= 0.9, sprintf('%s: 고정률 %.2f ≥ 0.90', name, mean(fx)));
e = 1e3 * median(ecef2enu(s.x(fx, :), xyz), 1);
fprintf('  %-16s | %3d/%3d | %7.2f %7.2f %7.2f | %7.2f %7.2f %7.2f | %5.2f\n', ...
    name, sum(fx), numel(fx), e, ex, max(abs(e - ex)));
check(all(abs(e - ex) < 0.2), sprintf('%s: 위치 이동 = off_b − off_r (0.2 mm 이내)', name));
end

function A = raw_pco(file, types)
% ANTEX 원문에서 안테나별 주파수 코드와 PCO [N E U] mm 를 읽는다 (read_antex 와 독립된 최소 파서).
%   수신기 안테나 항목은 TYPE / SERIAL NO 줄의 21–40 열(일련번호)이 비어 있다 → 위성 항목과 구별.
L = splitlines(fileread(file));
A = struct('type', types, 'code', {{}}, 'neu', {[]});
k = 0; cur = '';
for i = 1:numel(L)
    ln = L{i};
    if numel(ln) < 61, continue; end
    lab = strtrim(ln(61:end));
    if strcmp(lab, 'TYPE / SERIAL NO')
        k = find(strcmp(types, ln(1:20)), 1);
        if isempty(k) || ~isempty(strtrim(ln(21:40))), k = 0; end
    elseif k > 0 && strcmp(lab, 'START OF FREQUENCY')
        cur = strtrim(ln(4:6));
    elseif k > 0 && strcmp(lab, 'NORTH / EAST / UP') && ~isempty(cur)
        A(k).code{end + 1} = cur; A(k).neu(end + 1, :) = sscanf(ln(1:30), '%f')'; cur = '';
    elseif strcmp(lab, 'END OF ANTENNA')
        k = 0;
    end
end
for k = 1:numel(A)
    check(~isempty(A(k).code), sprintf('ANTEX 원문에 %s 항목 있음', types{k}));
end
end

function p = get_pco(a, cd)
i = find(strcmp(a.code, cd), 1);
check(~isempty(i), sprintf('%s 에 %s 항목 있음', a.type, cd));
p = a.neu(i, :);
end

function write_text(f, t)
fid = fopen(f, 'w');
if fid < 0, error('test_ant_zero_baseline:open', '임시 파일을 만들 수 없음: %s', f); end
fwrite(fid, t); fclose(fid);
end

function delete_if(fs)
for i = 1:numel(fs)
    if isfile(fs{i}), delete(fs{i}); end
end
end
