function C = compare_results(A, B)
% COMPARE_RESULTS  처리 결과 하나 또는 둘의 ENU 오차와 통계를 같은 조건으로 계산한다.
%
%   C = compare_results(A, B)        % A, B: struct (name, sol, ref 1×3 ECEF, ref_source). 하나만 볼 때 B = []
%   출력: C.R(k) - name, t (그날 0시부터 [h]), day, enu (N×3), ns, dop (N×4: G, P, H, V), use (통계에 쓴 epoch), stat (error_stats), avail [%], ns_mean, pdop_mean
%                  rtk (고정·실수 구분이 있는지), fix (고정해 epoch, RTK 가 아니면 유효 epoch), fix_pct (전체 epoch 가운데 고정해 [%], RTK 가 아니면 NaN), stat_fix (use 가운데 고정해만의 통계)
%                  ppp (PPP 결과인지)
%                  late (처음 1 시간 뒤의 epoch, after_1h. 둘을 비교하면 둘 다 그런 epoch), stat_late (use 가운데 late 만의 통계)
%         C.t, C.d - 공통 epoch 의 시각 [h] 과 위치 차이 A − B (ENU, M×3). 구할 수 없으면 빈 값
%         C.note  - 비교할 때 주의할 점 (cell)
% 공통 epoch(둘 다 유효)만 통계에 쓴다. 한쪽만 해를 낸 어려운 epoch 이 섞이면, 해를 더 많이 낸 쪽이 나빠 보이기 때문이다.
% 같은 관측소인데 이동국 기준 좌표가 조금 다르면 A 의 좌표로 통일한다 (기준의 차이가 오차의 차이로 보이지 않게).
S = {A}; if ~isempty(B), S{2} = B; end
C = struct('R', [], 't', [], 'd', zeros(0, 3), 'note', {{}});
same = true;
if numel(S) == 2
    db = norm(S{1}.ref - S{2}.ref);
    same = db < 100;
    if ~same
        C.note{end + 1} = sprintf('관측소가 다름 (이동국 기준 좌표 %.1f km 떨어짐): 각자의 이동국 기준 좌표로 계산', db / 1000);
    elseif db > 1e-3
        C.note{end + 1} = sprintf('이동국 기준 좌표가 %.3f m 달라 A 의 좌표로 통일', db);
        S{2}.ref = S{1}.ref;
    end
end
key = cell(1, 2);
for k = 1:numel(S)
    s = S{k}.sol;
    day = floor(s.tow(1) / 86400) * 86400;
    r = struct('name', S{k}.name, 't', ((s.week - s.week(1)) * 604800 + s.tow - day) / 3600);
    r.day = gpst_str(s.week(1), day, 'iso'); r.day = r.day{1}(1:10);
    r.enu = enu_errors(s, S{k}.ref);
    r.ns = double(s.ns); r.ns(~s.valid) = NaN;
    r.dop = s.dop; r.dop(~s.valid, :) = NaN;
    r.use = all(isfinite(r.enu), 2);
    r.avail = 100 * mean(s.valid);
    [r.fix, r.rtk] = fix_split(s); r.fix_pct = NaN; if r.rtk, r.fix_pct = 100 * mean(r.fix); end
    r.late = after_1h(s); r.ppp = isfield(s, 'zwd');
    key{k} = round((s.week * 604800 + s.tow) * 1000);           % 1 ms 단위 정수 시각
    if k == 1, C.R = r; else, C.R(k) = r; end
end
if numel(S) == 2
    [~, ia, ib] = intersect(key{1}, key{2});
    q = C.R(1).use(ia) & C.R(2).use(ib); ia = ia(q); ib = ib(q);
    if isempty(ia)
        C.note{end + 1} = '같은 시각의 epoch 이 없음: 통계는 각자의 모든 유효 epoch 으로 계산';
    else
        n = [sum(C.R(1).use), sum(C.R(2).use)];
        if any(n ~= numel(ia)), C.note{end + 1} = sprintf('통계는 둘 다 유효한 %d epoch 으로 계산 (유효 A %d, B %d)', numel(ia), n); end
        q = C.R(1).late(ia) & C.R(2).late(ib); C.R(1).late(ia) = q; C.R(2).late(ib) = q;
        C.R(1).use(:) = false; C.R(1).use(ia) = true;
        C.R(2).use(:) = false; C.R(2).use(ib) = true;
        if same, C.t = C.R(1).t(ia); C.d = C.R(1).enu(ia, :) - C.R(2).enu(ib, :); end
    end
end
for k = 1:numel(S)
    u = C.R(k).use;
    C.R(k).stat = error_stats(C.R(k).enu(u, :)); C.R(k).stat_fix = error_stats(C.R(k).enu(u & C.R(k).fix, :));
    C.R(k).stat_late = error_stats(C.R(k).enu(u & C.R(k).late, :));
    C.R(k).ns_mean = mean(C.R(k).ns(u)); C.R(k).pdop_mean = mean(C.R(k).dop(u, 2));
end
end
