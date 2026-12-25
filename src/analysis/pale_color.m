function c = pale_color(c)
% PALE_COLOR  색 c 의 옅은 짝 (흰색을 60 % 섞음). 같은 결과의 실수해를 고정해와 구분해 그릴 때 쓴다.
c = 1 - 0.4 * (1 - c);
end
