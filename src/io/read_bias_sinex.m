function bs = read_bias_sinex(file)
% READ_BIAS_SINEX  Bias-SINEX (1.00) 파일에서 위성 OSB(관측별 신호 Bias)를 읽는다 (G·R·E·C·J).
%
%   bs = read_bias_sinex(file)
%   출력: bs.code (1×K 셀, 'C1C' 'C1W' 'C2W' 'L1C' …, 모든 시스템의 관측 이름 합집합),
%         bs.val (MAXSAT×K) Bias [m] (행 = 내부 위성번호 sat_id, GPS 는 PRN 그대로; 없으면 NaN),
%         bs.std (MAXSAT×K) [m],  bs.mode ('ABSOLUTE'),  bs.ndup
%         bs.t0 [week, tow] - 값이 유효한 기간의 시작 (위성 레코드의 시작 시각 중 가장 이른 것; 없으면 NaN)
%         bs.clk_ref (GPS 위성 시계 기준 관측 'C1W C2W'),  bs.clk_ref_by.<시스템> (예 E → 'C1C C5Q')
%   같은 관측 이름이 여러 시스템에 있어도 (예 C1C: GPS, Galileo, GLONASS) 행이 위성별이라 한 열에 같이 둔다.
%   주파수는 시스템마다 다르므로 (GLONASS C1C ≠ GPS C1C) 쓰는 쪽에서 위성 시스템에 맞는 열을 골라야 한다.
%
% 레코드 (고정 열):
%   ' OSB  G080 G01           C1C       2026:335:00000 2026:336:00000 ns   -6.2542   0.0001'
%   BIAS 2–4, SVN 7–10, PRN 12–14, STATION 16–24 (위성 Bias는 빈칸), OBS1 26–29, 시작 36–49, 끝 51–64,
%   단위 66–69 (ns), 값 70–91, 표준편차 92–103
% 부호 (Bias-SINEX 규약): 보정된 관측 = 관측 − Bias.  즉 모델에서는 P_obs = ρ + … + c·OSB.
%   실측 확인 (test_ppp_models): SUWN 위성별 C2W − C2X 일 중앙값과 OSB(C2W) − OSB(C2X) 의 차 RMS 6.7 cm,
%   부호를 반대로 두면 46.7 cm.
%   CODE 위성 시계는 C1W, C2W 의 IF 조합 기준이라 α·OSB(C1W) + β·OSB(C2W) = 0 (test_ppp_models 에서 확인).
%   C1C 를 쓰는 수신기는 OSB(C1C) 를 빼면 C1W 와 같은 기준이 된다 (C1C − C1W = DCB 수십 cm 의 위성별 차이).
% 같은 위성·관측에 시간 구간이 여러 개면(주간 파일 등) 마지막 것을 쓰고 개수를 ndup 에 센다 (CODE 일 파일은 1개).

C = gnss_const();
txt = fileread(file);
L = regexp(txt, '\r?\n', 'split');
bs.mode = ''; bs.clk_ref = ''; bs.clk_ref_by = struct();
for k = 1:numel(L)
    ln = L{k};
    if startsWith(ln, ' BIAS_MODE'), bs.mode = strtrim(ln(12:end)); end
    if startsWith(ln, ' SATELLITE_CLOCK_REFERENCE_OBSERVABLES') && numel(ln) >= 43 && any(ln(42) == 'GRECJ')
        bs.clk_ref_by.(ln(42)) = strtrim(regexprep(ln(43:end), '\s+', ' '));   % 'C1W  C2W' → 'C1W C2W' (빈 값 = 기준 없음)
        if ln(42) == 'G', bs.clk_ref = bs.clk_ref_by.G; end
    end
    if startsWith(ln, '+BIAS/SOLUTION'), break; end
end
R = L(startsWith(L, ' OSB ') & cellfun(@numel, L) >= 91);
MS = C.max_sat;
bs.code = {}; bs.val = nan(MS, 0); bs.std = nan(MS, 0); bs.ndup = 0; bs.t0 = [NaN NaN];
for k = 1:numel(R)
    ln = R{k};
    if ~isempty(strtrim(ln(16:24))), continue; end          % 수신기 Bias (STATION 칸) 은 건너뜀
    prn = sat_id(ln(12), str2double(ln(13:14)));            % 내부 위성번호 (지원 밖 시스템 0)
    if prn < 1, continue; end
    ob = strtrim(ln(26:29));
    un = strtrim(ln(66:69));
    v = str2double(ln(70:91)); s = str2double(ln(92:min(103, end)));
    if strcmp(un, 'ns'), v = v * 1e-9 * C.c; s = s * 1e-9 * C.c;
    else, continue;                                        % cyc 단위(위상 Bias) 등은 아직 쓰지 않음
    end
    d = sscanf(ln(36:49), '%d:%d:%d');                       % 연:일:초
    if numel(d) == 3
        [w, t] = cal2gpst(d(1), 1, 1, 0, 0, 0); t = t + (d(2) - 1) * 86400 + d(3); w = w + floor(t / 604800); t = mod(t, 604800);
        if ~(w * 604800 + t >= bs.t0 * [604800; 1]), bs.t0 = [w, t]; end
    end
    j = find(strcmp(bs.code, ob));
    if isempty(j), bs.code{end + 1} = ob; j = numel(bs.code); bs.val(:, j) = NaN; bs.std(:, j) = NaN; end
    if isfinite(bs.val(prn, j)), bs.ndup = bs.ndup + 1; end
    bs.val(prn, j) = v; bs.std(prn, j) = s;
end
end
