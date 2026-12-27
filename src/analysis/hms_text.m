function t = hms_text(s)
% HMS_TEXT  시각 [s] 를 시:분:초 로 적는다. 하루를 넘으면 시가 24 이상이 된다 (예: 90000 → 25:00:00).
s = round(s); t = sprintf('%02d:%02d:%02d', floor(s / 3600), floor(mod(s, 3600) / 60), mod(s, 60));
end
