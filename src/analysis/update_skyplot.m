function update_skyplot(sk, i, trail)
% UPDATE_SKYPLOT  위성 배치도를 epoch i 의 상태로 바꾼다 (draw_skyplot 의 sk).
%   i = 0 이면 그 시각의 자료가 없는 것으로 표시한다 (두 결과를 나란히 볼 때 한쪽만 있는 시각)
%   trail - 자취: 'all' 하루 전체 | 'recent' 지난 1시간 | 'none' 없음
if i == 0
    set([sk.dot(isgraphics(sk.dot)), sk.ref(isgraphics(sk.ref)), sk.cross], 'ThetaData', NaN, 'RData', NaN); set(sk.txt, 'Visible', 'off');
    sk.sub.String = '이 시각의 자료 없음'; return;
end
az = sk.az(i, :); r = sk.r(i, :); on = isfinite(r); ex = sk.ex(i, :) & on; rf = sk.rf(i, :) & on;
for g = 1:5
    if ~isgraphics(sk.dot(g)), continue; end
    k = on & ~ex & ~rf & sk.g' == g;
    if any(k), set(sk.dot(g), 'ThetaData', az(k), 'RData', r(k)); else, set(sk.dot(g), 'ThetaData', NaN, 'RData', NaN); end
    if ~isgraphics(sk.ref(g)), continue; end
    k = rf & sk.g' == g;
    if any(k), set(sk.ref(g), 'ThetaData', az(k), 'RData', r(k)); else, set(sk.ref(g), 'ThetaData', NaN, 'RData', NaN); end
end
if any(ex), set(sk.cross, 'ThetaData', az(ex), 'RData', r(ex)); else, set(sk.cross, 'ThetaData', NaN, 'RData', NaN); end
for k = 1:numel(on)
    if on(k), sk.txt(k).Position = [az(k) r(k) 0]; end
    sk.txt(k).Visible = on(k);
end
if strcmp(trail, 'recent')
    t = (sk.week - sk.week(i)) * 604800 + sk.tow - sk.tow(i);
    w = t >= -3600 & t <= 0;
else
    w = true(size(sk.tow));
end
for k = 1:numel(on)
    if ~strcmp(trail, 'none') && numel(sk.trail(k).RData) ~= sum(w) || strcmp(trail, 'recent')
        set(sk.trail(k), 'ThetaData', sk.az(w, k), 'RData', sk.r(w, k));
    end
    sk.trail(k).Visible = ~strcmp(trail, 'none');
end
d = gpst_str(sk.week(i), sk.tow(i), 'iso');
if sk.valid(i), q = sprintf('N_sat %d,  PDOP %.1f', sk.ns(i), sk.pdop(i)); else, q = '해 없음'; end
set(sk.sub, 'String', sprintf('%s %s GPST,  %s', d{1}(1:10), d{1}(12:19), q), 'Interpreter', 'none');
end
