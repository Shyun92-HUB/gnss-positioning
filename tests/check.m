function check(cond, fmt, varargin)
% CHECK  테스트용 단언. 조건이 거짓이면 메시지와 함께 에러를 낸다.
%   check(cond, fmt, ...)  — fmt 는 sprintf 형식
% 설계 이유: matlab.unittest 프레임워크 대신 단순 단언 함수를 써서
%   Python 의 assert / pytest 로 바로 옮길 수 있게 한다.
msg = sprintf(fmt, varargin{:});
if ~all(cond(:))
    error('check:failed', 'FAIL: %s', msg);
end
fprintf('  [ok] %s\n', msg);
end
