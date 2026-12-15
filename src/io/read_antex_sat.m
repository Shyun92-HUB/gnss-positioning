function sa = read_antex_sat(file, week, tow)
% READ_ANTEX_SAT  ANTEX 에서 시각 t 에 유효한 GPS 위성 안테나 모델(PCO, 천저각별 PCV)을 PRN 별로 읽는다.
%
%   sa = read_antex_sat(file, week, tow)
%   입력: file - ANTEX 경로 (igs20.atx),  week, tow - 기준 시각 (보통 관측 첫 epoch)
%   출력: sa(1:32) - found, block ('BLOCK IIF'), svn ('G063'), code (셀 'G01' 'G02' 'G05'),
%                    pco (m×3 위성 고정 좌표 [x y z] m), nad (천저각 격자 deg), pcv (m×nn m)
%
% 같은 PRN 번호는 위성이 바뀌며 재사용된다 (예 G01: IIA G032 → IIR-M G049 → … ). ANTEX 는 항목마다
%   VALID FROM / VALID UNTIL 을 두므로 시각 t 를 포함하는 항목을 고른다 (UNTIL 이 없으면 현재까지 유효).
% 위성 PCO 의 크기: z (지구 방향) 성분이 0.4 ~ 2.6 m 로 크다 → 정밀궤도(질량중심)를 쓰는 PPP 에서는 필수.
%   방송궤도는 위상중심 기준으로 만들어져 있어 SPP 에서는 쓰지 않는다.
% 설계 이유: 하루 처리 중 위성 교체는 드물어 시작 시각 하나로 고른다 (교체가 있으면 결과에서 그 위성이 틀어짐 → 관측 범위 확인).

txt = fileread(file);
t0 = time_diff(week, tow, 0, 0);                            % 1980-01-06 기준 [s] (비교용)
sa = repmat(struct('found', false, 'block', '', 'svn', '', 'code', {{}}, 'pco', zeros(0, 3), 'nad', [], 'pcv', []), 32, 1);
st = strfind(txt, 'START OF ANTENNA');
en = strfind(txt, 'END OF ANTENNA');
nl = find(txt == newline);
for k = 1:numel(st)
    p = nl(find(nl > st(k), 1)) + 1;                         % 다음 줄 = TYPE / SERIAL NO (큰 문자열 복사 없이)
    if txt(p + 20) ~= 'G' || ~startsWith(txt(p:p + 5), 'BLOCK'), continue; end
    prn = str2double(txt(p + 21:p + 22));
    if ~(prn >= 1 && prn <= 32), continue; end
    q = en(find(en > p, 1));
    b = antex_block(txt(p:q));
    if isempty(b.valid_from), continue; end
    tf = cal_s(b.valid_from);
    if isempty(b.valid_until), tu = inf; else, tu = cal_s(b.valid_until); end
    if t0 >= tf && t0 < tu
        sa(prn) = struct('found', true, 'block', b.type, 'svn', b.svn, 'code', {b.code}, 'pco', b.pco, ...
            'nad', b.zen, 'pcv', b.pcv);
    end
end
end

function s = cal_s(v)
[w, t] = cal2gpst(v(1), v(2), v(3), v(4), v(5), v(6));
s = time_diff(w, t, 0, 0);
end
