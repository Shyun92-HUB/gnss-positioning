function bs = read_bias_sinex(file)
% READ_BIAS_SINEX  Bias-SINEX (1.00) 파일에서 GPS 위성 OSB(관측별 신호 편향)를 읽는다.
%
%   bs = read_bias_sinex(file)
%   출력: bs.code (1×K 셀, 'C1C' 'C1W' 'C2W' 'L1C' …),  bs.val (32×K) 편향 [m] (없으면 NaN),
%         bs.std (32×K) [m],  bs.mode ('ABSOLUTE'),  bs.clk_ref (위성 시계 기준 관측 'C1W C2W'),  bs.ndup
%
% 레코드 (고정 열):
%   ' OSB  G080 G01           C1C       2026:335:00000 2026:336:00000 ns   -6.2542   0.0001'
%   BIAS 2–4, SVN 7–10, PRN 12–14, STATION 16–24 (위성 편향은 빈칸), OBS1 26–29, 시작 36–49, 끝 51–64,
%   단위 66–69 (ns), 값 70–91, 표준편차 92–103
% 부호 (Bias-SINEX 규약): 보정된 관측 = 관측 − 편향.  즉 모델에서는 P_obs = ρ + … + c·OSB.
%   실측 확인 (test_ppp_models): SUWN 위성별 C2W − C2X 일 중앙값과 OSB(C2W) − OSB(C2X) 의 차 RMS 6.7 cm,
%   부호를 반대로 두면 46.7 cm.
%   CODE 위성 시계는 C1W, C2W 의 IF 조합 기준이라 α·OSB(C1W) + β·OSB(C2W) = 0 (test_ppp_models 에서 확인).
%   C1C 를 쓰는 수신기는 OSB(C1C) 를 빼면 C1W 와 같은 기준이 된다 (C1C − C1W = DCB 수십 cm 의 위성별 차이).
% 같은 위성·관측에 시간 구간이 여러 개면(주간 파일 등) 마지막 것을 쓰고 개수를 ndup 에 센다 (CODE 일 파일은 1개).

C = gnss_const();
txt = fileread(file);
L = regexp(txt, '\r?\n', 'split');
bs.mode = ''; bs.clk_ref = '';
for k = 1:numel(L)
    ln = L{k};
    if startsWith(ln, ' BIAS_MODE'), bs.mode = strtrim(ln(12:end)); end
    if startsWith(ln, ' SATELLITE_CLOCK_REFERENCE_OBSERVABLES') && numel(ln) >= 43 && ln(42) == 'G'
        bs.clk_ref = strtrim(ln(43:end));
    end
    if startsWith(ln, '+BIAS/SOLUTION'), break; end
end
R = L(startsWith(L, ' OSB ') & cellfun(@numel, L) >= 91);
bs.code = {}; bs.val = nan(32, 0); bs.std = nan(32, 0); bs.ndup = 0;
for k = 1:numel(R)
    ln = R{k};
    if ln(12) ~= 'G' || ~isempty(strtrim(ln(16:24))), continue; end
    prn = str2double(ln(13:14));
    if ~(prn >= 1 && prn <= 32), continue; end
    ob = strtrim(ln(26:29));
    un = strtrim(ln(66:69));
    v = str2double(ln(70:91)); s = str2double(ln(92:min(103, end)));
    if strcmp(un, 'ns'), v = v * 1e-9 * C.c; s = s * 1e-9 * C.c;
    else, continue;                                        % cyc 단위(위상 편향) 등은 아직 쓰지 않음
    end
    j = find(strcmp(bs.code, ob));
    if isempty(j), bs.code{end + 1} = ob; j = numel(bs.code); bs.val(:, j) = NaN; bs.std(:, j) = NaN; end
    if isfinite(bs.val(prn, j)), bs.ndup = bs.ndup + 1; end
    bs.val(prn, j) = v; bs.std(prn, j) = s;
end
end
