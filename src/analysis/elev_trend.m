function up = elev_trend(epoch, el)
% ELEV_TREND  한 위성의 행마다 뜨는 중(고도각 증가)이면 true, 지는 중이면 false.
%   up = elev_trend(epoch, el)      % 같은 위성의 행들 (순서 무관, 한 epoch 에 여러 행이 있어도 됨)
% 다음 관측 epoch 과의 고도각 차이의 부호를 쓴다. 차이가 0 이면(저장 자릿수, 정지궤도) 앞의 값을 잇는다.
[~, i1, ie] = unique(epoch);
e = el(i1);
if numel(e) < 2, up = true(numel(el), 1); return; end
d = sign(diff(e(:))); d(end + 1) = d(end);
d(d == 0) = NaN;
d = fillmissing(fillmissing(d, 'previous'), 'next');
d(isnan(d)) = 1;
up = reshape(d(ie) > 0, [], 1);
end
