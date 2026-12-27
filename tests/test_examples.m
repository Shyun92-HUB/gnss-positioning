function test_examples()
% TEST_EXAMPLES  예제 설정 (config/examples) 이 모두 읽히고, 도심 차량 자료의 다중 GNSS EKF 가 끝까지 도는지 검사.
fprintf('test_examples\n');
root = fileparts(fileparts(mfilename('fullpath')));
f = dir(fullfile(root, 'config', 'examples', '*.json')); nm = cell(1, numel(f)); ok = true(1, numel(f)); g = fileread(fullfile(root, 'docs', 'GUIDE.md'), 'Encoding', 'UTF-8');
for k = 1:numel(f)
    c = load_config(fullfile('config', 'examples', f(k).name), root); nm{k} = c.output.name;
    sp = signal_plan(c); q = erase(f(k).name, '.json');
    ok(k) = numel(sp.sys) == numel(c.systems) && strcmp(nm{k}, ['ex_' q]) && contains(g, ['`' q '`']);
end
check(numel(f) >= 9 && all(ok) && numel(unique(nm)) == numel(nm), '예제 설정 %d개: 읽히고, 결과 이름이 겹치지 않고, 안내서에 있음', numel(f));

% 검사에 실패해 EKF 상태가 비워진 epoch (다중 GNSS): 예전에는 시스템 간 Bias 를 꺼내다 멈췄다
c = load_config('config/examples/urban_spp.json', root);
if ~isfile(fullfile(root, c.data.obs)) && ~isfile(c.data.obs), fprintf('  [skip] UrbanNav 자료 없음\n'); return; end
[sol, res, aux] = run_positioning(c); bad = ismember(sol.stat, {'nis', 'gate_fail'}); d = tempname; mkdir(d); w = onCleanup(@() rmdir(d, 's'));
check(any(bad) && any(all(isnan(sol.isb(bad, :)), 2)) && sum(sol.valid) > 0.9 * numel(sol.tow), '상태가 비워진 epoch 가 있어도 끝까지 돎: 검사 실패 %d, 유효 %d / %d', sum(bad), sum(sol.valid), numel(sol.tow));
gt = fullfile(root, 'data', 'raw', 'urbannav', 'UrbanNav_TST_GT_raw.txt'); if ~isfile(gt), return; end
c.output.dir = d; write_outputs(sol, res, aux, c, 0); s = compare_urbannav(fullfile(d, [c.output.name '_meta.json']), gt);
check(s.h_med < 4 && s.h_rms < 7, '기준 궤적과의 수평 오차 중앙값 %.2f m, RMS %.2f m', s.h_med, s.h_rms);
end

function check(ok, msg, varargin)
if ~ok, error(msg, varargin{:}); end
fprintf(['  [ok] ' msg '\n'], varargin{:});
end
