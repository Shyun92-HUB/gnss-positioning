function C = compare_rtklib(sol, rt, ref)
% COMPARE_RTKLIB  내 해와 RTKLIB 해를 시각 기준으로 짝지어 차이와 누락 epoch 를 집계한다.
%
%   C = compare_rtklib(sol, rt, ref)
%   입력: sol - 내 해 (run_positioning / read_sol_csv),  rt - read_rtklib_pos 결과
%         ref - ENU 회전에 쓸 기준점 ECEF (1×3)
%   출력: C.n_mine        내 유효 해 수
%         C.n_rtk         RTKLIB 해 수 (RTKLIB 은 실패 epoch 를 아예 쓰지 않음)
%         C.n_common      둘 다 있는 epoch  ← 차이 통계는 이것만으로 계산
%         C.n_rtk_missing 내 해는 있는데 RTKLIB 이 뺀 epoch (valsol 카이제곱·GDOP 거부 등)
%         C.n_mine_missing RTKLIB 해는 있는데 내 해가 무효인 epoch
%         C.mine_stat_at_rtk_missing  RTKLIB 누락 epoch 에서 내 해의 상태 집계
%         C.d_enu (n_common×3)  내 해 − RTKLIB 해 [m] (ref 국지좌표)
%         C.stats  error_stats(d_enu),  C.i_mine, C.i_rtk  짝지은 인덱스
%
% 짝짓기: 시각 키 = week·604800 + tow 를 1 ms 로 반올림 (부동소수점 비교 오차 방지).
% 설계 이유(검토 반영): RTKLIB 이 뺀 epoch 를 그냥 버리면 "RTKLIB 이 더 좋아 보이는" 선택
%   편향이 생긴다. 누락 수를 따로 보고하고 통계는 공통 epoch 로만 내야 공정한 비교다.

key = @(w, t) round((w * 604800 + t) * 1000);
km = key(sol.week, sol.tow);
kr = key(rt.week, rt.tow);
vm = sol.valid & all(isfinite(sol.x), 2);
vr = rt.valid & all(isfinite(rt.x), 2);
[in_r, loc] = ismember(km, kr);
both = vm & in_r;
both(both) = vr(loc(both));
C.i_mine = find(both);
C.i_rtk = loc(both);
C.n_mine = sum(vm);
C.n_rtk = sum(vr);
C.n_common = numel(C.i_mine);
C.n_rtk_missing = sum(vm & ~in_r);
rt_has = ismember(kr(vr), km(vm));
C.n_mine_missing = sum(~rt_has);
st = sol.stat(vm & ~in_r);
C.mine_stat_at_rtk_missing = struct();
u = unique(st);
for k = 1:numel(u)
    C.mine_stat_at_rtk_missing.(matlab.lang.makeValidName(u{k})) = sum(strcmp(st, u{k}));
end

llh = ecef2llh(ref(:)');
R = rot_ecef2enu(llh(1), llh(2));
C.d_enu = (sol.x(C.i_mine, :) - rt.x(C.i_rtk, :)) * R';
C.stats = error_stats(C.d_enu);
end
