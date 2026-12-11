function root = setup_paths()
% SETUP_PATHS  프로젝트의 src/ 하위 폴더와 tests/ 를 MATLAB 경로에 추가한다.
%
%   root = setup_paths()
%   출력: root - 프로젝트 루트 폴더 절대경로 (설정 파일의 상대경로 해석 기준)
%
% 설계 이유: MATLAB 패키지(+pkg) 대신 일반 폴더 + addpath 를 쓴다.
%   Python 으로 옮길 때 폴더 = 모듈(package) 로 1:1 대응시키기 쉽다.

root = fileparts(mfilename('fullpath'));
addpath(genpath(fullfile(root, 'src')));
addpath(fullfile(root, 'tests'));
end
