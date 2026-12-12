function [mh, mw] = trop_nmf(week, tow, llh, el)
% TROP_NMF  Niell 매핑함수(NMF, 1996): 천정 대류권 지연을 경사 방향으로 옮기는 계수.
%
%   [mh, mw] = trop_nmf(week, tow, llh, el)
%   입력: week, tow - GPS 시각 (계절 항의 연중일 계산용)
%         llh       - 1×3 [위도 rad, 경도 rad, 타원체고 m]
%         el        - N×1 고도각 [rad]
%   출력: mh - N×1 건조(정역학) 매핑,  mw - N×1 습윤 매핑   (el ≤ 0 이면 0)
%
% 연분수 형태 (Marini 형):
%   m(el; a, b, c) = (1 + a/(1 + b/(1 + c))) / (sin el + a/(sin el + b/(sin el + c)))
%   건조: a, b, c = 위도별 평균값 − 위도별 진폭 · cos(2π (doy − 28)/365.25)   (남반구는 반년 이동)
%         + 높이 보정 Δm = (1/sin el − m(el; a_ht, b_ht, c_ht)) · h[km]
%   습윤: a, b, c = 위도별 값 (계절 항 없음)
%   계수는 위도 15°, 30°, 45°, 60°, 75° 표를 선형 보간 (15° 미만·75° 초과는 끝값)
%
% 해석: 1/sin el 매핑은 대기를 평평한 판으로 본 근사라 낮은 고도각에서 과대하다
%   (15° 에서 약 1%: 건조 천정 지연 2.3 m 기준 경사 방향 약 8 cm).
%   NMF 는 지구 곡률과 대기 높이 분포를 반영한 경험식이다.
% 설계 이유: RTKLIB 상대측위(rtkpos zdres)는 "천정 건조 지연(Saastamoinen, 습도 0) × NMF 건조
%   매핑" 을 기준국·이동국에 각각 적용한다. 같은 식을 써야 DGNSS 결과를 RTKLIB 과 mm 단위로
%   비교할 수 있다. (RTKLIB rtkcmn.c nmf(), mapf(), interpc() 와 같은 계수·식)

el = el(:);
mh = zeros(size(el)); mw = zeros(size(el));
if llh(3) < -1000 || llh(3) > 20000, return; end
ok = el > 0;
if ~any(ok), return; end

coef = [ ...
    1.2769934e-3, 1.2683230e-3, 1.2465397e-3, 1.2196049e-3, 1.2045996e-3;   % 건조 평균 a
    2.9153695e-3, 2.9152299e-3, 2.9288445e-3, 2.9022565e-3, 2.9024912e-3;   %          b
    62.610505e-3, 62.837393e-3, 63.721774e-3, 63.824265e-3, 64.258455e-3;   %          c
    0.0,          1.2709626e-5, 2.6523662e-5, 3.4000452e-5, 4.1202191e-5;   % 건조 진폭 a
    0.0,          2.1414979e-5, 3.0160779e-5, 7.2562722e-5, 11.723375e-5;   %          b
    0.0,          9.0128400e-5, 4.3497037e-5, 84.795348e-5, 170.37206e-5;   %          c
    5.8021897e-4, 5.6794847e-4, 5.8118019e-4, 5.9727542e-4, 6.1641693e-4;   % 습윤 a
    1.4275268e-3, 1.5138625e-3, 1.4572752e-3, 1.5007428e-3, 1.7599082e-3;   %      b
    4.3472961e-2, 4.6729510e-2, 4.3908931e-2, 4.4626982e-2, 5.4736038e-2];  %      c
aht = [2.53e-5, 5.49e-3, 1.14e-3];       % 높이 보정 계수

lat = llh(1) * 180 / pi;
y = (day_of_year(week, tow) - 28.0) / 365.25 + (lat < 0) * 0.5;
cosy = cos(2 * pi * y);
lat = abs(lat);
ah = zeros(1, 3); aw = zeros(1, 3);
for i = 1:3
    ah(i) = interpc(coef(i, :), lat) - interpc(coef(i + 3, :), lat) * cosy;
    aw(i) = interpc(coef(i + 6, :), lat);
end
e = el(ok);
dm = (1 ./ sin(e) - mapf(e, aht)) * llh(3) / 1e3;   % 타원체고 사용 (RTKLIB 과 동일)
mh(ok) = mapf(e, ah) + dm;
mw(ok) = mapf(e, aw);
end

function m = mapf(el, a)
s = sin(el);
m = (1 + a(1) / (1 + a(2) / (1 + a(3)))) ./ (s + a(1) ./ (s + a(2) ./ (s + a(3))));
end

function v = interpc(c, lat)
i = floor(lat / 15);
if i < 1
    v = c(1);
elseif i > 4
    v = c(5);
else
    v = c(i) * (1 - lat / 15 + i) + c(i + 1) * (lat / 15 - i);
end
end

function doy = day_of_year(week, tow)
% 연중일 (1월 1일 0시 = 1.0, GPS 시각 기준, RTKLIB time2doy 와 동일)
y = gpst2cal(week, tow);
[w0, t0] = cal2gpst(y, 1, 1, 0, 0, 0);
doy = time_diff(week, tow, w0, t0) / 86400 + 1;
end
