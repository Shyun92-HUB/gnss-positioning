function nav = nav_rtklib_uniq(nav)
% NAV_RTKLIB_UNIQ  RTKLIB 2.4.3 uniqnav 의 궤도력 정렬·중복 제거를 그대로 흉내 낸다 (RTKLIB 과 비교할 때만).
%
%   nav = nav_rtklib_uniq(nav)
%   입력·출력: read_rinex_nav 의 nav. nav.eph 의 레코드를 (ttr, toe, sat) 순으로 정렬하고,
%             바로 앞에 남긴 레코드와 sat·iode 가 같으면 지운다 (RTKLIB uniqeph: 앞의 것 하나만 남김).
%   nav.gal_bgd = 'rtklib' 도 함께 설정한다 (sat_posclk: Galileo BGD 를 위성의 첫 레코드에서 꺼냄).
%
% 왜 필요한가 (SEJN 2026-335 G+E SPP 에서 확인):
%   Galileo 는 같은 궤도력(IODnav)을 F/NAV(data source 258)와 I/NAV(513/516/517)로 따로 방송해
%   RINEX 에 레코드가 여러 개 있다. RTKLIB 은 data source 를 보지 않고 sat·iode 만 비교하므로,
%   F/NAV 레코드 바로 뒤(전송시각이 몇 초 차이)에 온 같은 IOD 의 I/NAV 레코드를 지운다.
%   그러면 I/NAV 만 쓰는 궤도력 선택(seleph)이 그 10분 동안 오래된 궤도력(최대 1 시간 전)을 쓴다
%   (E32: 위성 위치 35 cm, 시계 18 cm 차이 → 측위 결과 최대 4 cm 차이).
%   이 프로그램의 기본은 data source 까지 보고 중복을 판단한다 (read_rinex_nav). 이 함수는
%   RTKLIB 과 결과를 mm 수준으로 맞춰 "나머지 모델이 같다" 는 것을 확인하는 검증용이다.
%
% 재현할 수 없는 부분: (ttr, toe, sat) 가 모두 같은 레코드(같은 IOD 의 I/NAV 513·516·517 이 같은 전송시각)
%   중 어느 것이 남는지는 RTKLIB 이 쓰는 C qsort(안정 정렬 아님)의 내부 순서에 달려 있다. 이 레코드들은
%   af0 가 반올림 차이로 최대 2.3e-13 s (7 cm) 다를 수 있다 (E11 2026-12-01 20:40). 여기서는 파일 순서를
%   지키므로(안정 정렬), 그런 10분 구간에서 RTKLIB 과 위치가 cm 수준까지 다를 수 있다
%   (SEJN G+E: 2880 epoch 중 약 14%, 최대 3.5 cm). 키가 같을 때 뒤의 것을 남기게 바꿔도 다른 구간에서
%   어긋났다 → 규칙으로 맞출 수 없음을 확인.

e = nav.eph;
n = numel(e.sat);
if n == 0, nav.gal_bgd = 'rtklib'; return; end
key = [e.week * 604800 + e.ttr, e.week * 604800 + e.toe, e.sat];
[~, o] = sortrows(key);        % 안정 정렬: 키가 같으면 파일 순서
keep = false(n, 1);
keep(1) = true;
j = o(1);
for k = 2:n
    i = o(k);
    if e.sat(i) ~= e.sat(j) || e.iode(i) ~= e.iode(j)
        keep(k) = true;
        j = i;
    end
end
idx = o(keep);
fn = fieldnames(e);
for f = fn'
    if size(e.(f{1}), 1) == n
        e.(f{1}) = e.(f{1})(idx, :);
    end
end
nav.eph = e;
nav.gal_bgd = 'rtklib';
end
