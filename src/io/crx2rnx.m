function out_file = crx2rnx(crx_file, out_file)
% CRX2RNX  Hatanaka 압축(Compact RINEX 3.0) 관측 파일을 일반 RINEX 3 관측 파일로 푼다.
%
%   out_file = crx2rnx(crx_file)            % 같은 폴더에 <이름>.rnx 로 저장
%   out_file = crx2rnx(crx_file, out_file)
%
% 배경 (Hatanaka, 2008, "A Compression Format and Tools for GNSS Observation Data"):
%   GNSS 관측값(의사거리·반송파·SNR)은 시간에 따라 매끄럽게 변하므로, 값을 그대로
%   적는 대신 "고차 차분" 을 적으면 자릿수가 크게 줄어든다. CRINEX 는 다음 세 가지로 압축한다.
%
%   1) 관측값 (정수화: 값 × 1000, 즉 소수 셋째 자리까지)
%      - "n&값"  : 차수 n 인 새 arc 시작(초기화). 값은 그 epoch 의 관측값 자체.
%      - "값"    : 직전 epoch 에 이어지는 k 차 차분, k = min(arc 시작 후 epoch 수, n)
%      - ""(빈칸): 관측 없음 → arc 종료 (다음 등장 시 반드시 "n&" 로 다시 시작)
%      복원식: 저장된 차분 D_0..D_k 에 대해 새 차분 d 를 받으면
%              D_k ← d,  D_{m-1} ← D_{m-1} + D_m  (m = k, k-1, ..., 1),  관측값 = D_0
%      즉 고차 차분을 한 단계씩 "적분" 해 원래 값으로 되돌린다.
%
%   2) epoch 줄과 LLI/SSI 플래그 문자열 — "text diff"
%      직전 문자열 대비 바뀐 글자만 적는다. ' ' = 그대로, '&' = 공백으로 바꿈, 그 외 = 그 글자로 교체.
%      epoch 줄이 '>' 로 시작하면 차분이 아닌 완전한 새 줄이다.
%
%   3) epoch 줄 다음 줄은 수신기 시계 오차(단위 1e-12 s 정수)의 차분 필드(없으면 빈 줄).
%
% 설계 이유:
%   - 외부 실행파일(CRX2RNX) 없이 MATLAB/Python 만으로 데이터를 다룰 수 있게 직접 구현했다.
%   - 결과를 일반 RINEX 파일로 저장해 두면 RTKLIB 비교에도 같은 파일을 쓸 수 있고,
%     관측 파일 읽기(read_rinex_obs)는 압축 여부와 무관하게 하나의 코드로 유지된다.
%   - 정수 연산은 double 로 해도 2^53(≈9e15) 미만이면 정확하다 (반송파 ×1000 ≈ 2e11 수준).
%   - 위성이 직전 epoch 에 없었으면 그 위성의 상태(arc, 플래그)를 새로 만든다.
%
% 지원: CRINEX 3.x (RINEX 3 관측). CRINEX 1.0(RINEX 2 관측)은 실데이터 확보 후 추가 예정.

if nargin < 2 || isempty(out_file)
    [p, n] = fileparts(crx_file);
    out_file = fullfile(p, [n '.rnx']);
end

txt = fileread(crx_file);
L = regexp(txt, '\r?\n', 'split');
if numel(L) < 3 || ~contains(L{1}, 'COMPACT RINEX FORMAT')
    error('crx2rnx:format', 'Hatanaka(CRINEX) 파일이 아닙니다: %s', crx_file);
end
crx_ver = str2double(L{1}(1:min(9, end)));
if crx_ver < 3
    error('crx2rnx:version', ...
        'CRINEX %.1f (RINEX 2 관측용)은 아직 지원하지 않습니다.', crx_ver);
end

% ---------------- 헤더: CRINEX 2줄을 빼고 그대로 복사, 시스템별 관측 종류 수 파악
out = cell(numel(L), 1);
no = 0;
ntype = struct();
cur_sys = '';
i = 3;
while i <= numel(L)
    ln = L{i};
    i = i + 1;
    no = no + 1;
    out{no} = ln;
    lab = header_label(ln);
    if strcmp(lab, 'SYS / # / OBS TYPES') && ln(1) ~= ' '
        cur_sys = ln(1);
        ntype.(cur_sys) = str2double(ln(4:6));
    elseif strcmp(lab, 'END OF HEADER')
        break;
    end
end
if isempty(cur_sys)
    error('crx2rnx:header', 'SYS / # / OBS TYPES 헤더를 찾지 못했습니다.');
end

% ---------------- 본문
epoch = '';                      % 복원된 직전 epoch 줄
clk = new_arc();                 % 수신기 시계 arc
state = containers.Map('KeyType', 'char', 'ValueType', 'any');   % 위성 ID -> 상태
nL = numel(L);
while i <= nL
    ln = L{i};
    i = i + 1;
    if isempty(ln) && i > nL
        break;                   % 파일 끝 개행
    end
    if ~isempty(ln) && ln(1) == '>'
        epoch = ln;              % 완전한 새 epoch 줄
    else
        epoch = text_repair(epoch, ln);
    end

    flag = str2double(epoch(32));
    ns   = str2double(epoch(33:35));
    if flag >= 2 && flag <= 5
        % 이벤트 epoch: 뒤따르는 ns 줄은 압축되지 않은 헤더형 레코드 → 그대로 복사
        no = no + 1; out{no} = epoch(1:35);
        for k = 1:ns
            no = no + 1; out{no} = L{i}; i = i + 1;
        end
        continue;
    end

    % 위성 목록: 42열부터 3글자씩 (CRINEX 3 epoch 줄에만 있는 정보)
    ep_pad = [epoch blanks(max(0, 41 + 3 * ns - numel(epoch)))];
    sats = cell(ns, 1);
    for k = 1:ns
        sats{k} = ep_pad(42 + 3 * (k - 1) : 44 + 3 * (k - 1));
    end

    % 수신기 시계 줄
    [clk, clk_val] = arc_step(clk, strtrim(L{i}));
    i = i + 1;
    hdr = epoch(1:35);
    if ~isnan(clk_val)
        hdr = [hdr sprintf('      %15.12f', clk_val * 1e-12)]; %#ok<AGROW>
    end
    no = no + 1; out{no} = hdr;

    % 위성별 데이터 줄
    new_state = containers.Map('KeyType', 'char', 'ValueType', 'any');
    for k = 1:ns
        sid = sats{k};
        nt = ntype.(sid(1));
        if isKey(state, sid)
            st = state(sid);
        else
            st = new_sat_state(nt);  % 직전 epoch 에 없던 위성 → 새 상태
        end
        [fields, fdiff] = split_fields(L{i}, nt);
        i = i + 1;

        vals = nan(1, nt);
        for j = 1:nt
            [st.arcs(j), vals(j)] = arc_step(st.arcs(j), fields{j});
        end
        st.flags = text_repair(st.flags, fdiff);
        if numel(st.flags) < 2 * nt
            st.flags = [st.flags blanks(2 * nt - numel(st.flags))];
        end
        new_state(sid) = st;

        parts = cell(1, nt);
        for j = 1:nt
            fl = st.flags(2 * j - 1 : 2 * j);
            if isnan(vals(j))
                parts{j} = [blanks(14) fl];
            else
                parts{j} = [sprintf('%14.3f', vals(j) / 1000) fl];
            end
        end
        no = no + 1;
        out{no} = deblank([sid parts{:}]);
    end
    state = new_state;
end

fid = fopen(out_file, 'w');
if fid < 0
    error('crx2rnx:write', '출력 파일을 열 수 없습니다: %s', out_file);
end
fprintf(fid, '%s\n', out{1:no});
fclose(fid);
end

% ========================================================================
function lab = header_label(ln)
if numel(ln) > 60
    lab = strtrim(ln(61:end));
else
    lab = '';
end
end

function a = new_arc()
% 한 관측 필드의 차분 상태. D(1)=값, D(m+1)=m 차 차분 (최근 epoch 기준)
a = struct('order', 0, 'count', 0, 'D', zeros(1, 4), 'active', false);
end

function st = new_sat_state(nt)
st.arcs = repmat(new_arc(), 1, nt);
st.flags = '';
end

function [a, val] = arc_step(a, f)
% 필드 문자열 f 하나로 arc 를 갱신하고 복원된 (정수화) 값을 돌려준다.
if isempty(f)
    a.active = false;           % 관측 없음 → arc 종료
    val = NaN;
    return;
end
amp = find(f == '&', 1);
if ~isempty(amp)
    % "n&값" : 차수 n 의 새 arc
    a.order = str2double(f(1:amp - 1));
    a.count = 0;
    a.D = zeros(1, max(a.order + 1, 4));
    a.D(1) = str2double(f(amp + 1:end));
    a.active = true;
else
    if ~a.active
        error('crx2rnx:arc', '초기화되지 않은 arc 에 차분값이 왔습니다: "%s"', f);
    end
    k = min(a.count + 1, a.order);  % 이번에 받은 값의 차분 차수
    a.count = k;
    a.D(k + 1) = str2double(f);
    for m = k:-1:1                  % 고차 차분 → 저차로 누적(적분)
        a.D(m) = a.D(m) + a.D(m + 1);
    end
end
val = a.D(1);
end

function s = text_repair(old, d)
% text diff 복원: ' ' = 유지, '&' = 공백, 그 외 = 교체. 짧은 diff 는 나머지를 유지.
n = max(numel(old), numel(d));
s = [old blanks(n - numel(old))];
k = find(d ~= ' ');
s(k) = d(k);
s(k(d(k) == '&')) = ' ';
end

function [fields, fdiff] = split_fields(dl, nt)
% 데이터 줄을 공백 하나 단위로 nt 개 필드와 나머지(플래그 diff 문자열)로 나눈다.
% 빈 필드(연속 공백)는 "관측 없음" 이므로 공백을 합치면 안 된다.
fields = repmat({''}, 1, nt);
fdiff = '';
n = numel(dl);
sp = find(dl == ' ');
pos = 1;
s = 1;
for j = 1:nt
    if pos > n
        break;
    end
    while s <= numel(sp) && sp(s) < pos
        s = s + 1;
    end
    if s <= numel(sp)
        e = sp(s);
    else
        e = n + 1;
    end
    fields{j} = dl(pos:e - 1);
    pos = e + 1;
end
if pos <= n
    fdiff = dl(pos:end);
end
end
