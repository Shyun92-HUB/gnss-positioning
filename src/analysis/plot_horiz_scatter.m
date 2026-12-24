function R = plot_horiz_scatter(sets, ref, info, file)
% PLOT_HORIZ_SCATTER  수평 오차 산점도 + 추정 공분산 기반 95% 오차타원 (방식별 작은 그림).
%
%   R = plot_horiz_scatter(sets, ref, info, file)
%   그리는 것 (방식마다 한 패널, 같은 축 범위):
%     점        epoch 별 수평 오차 (E, N)
%     실선 타원 필터가 "말하는" 95% 영역: 평균 수평 공분산 P̄_h 로 그린 원점 중심 타원
%               (eᵀ P̄_h⁻¹ e ≤ χ²(0.95, 2) = 5.99)
%     점선 타원 실제 오차의 95% 영역: 표본 평균·표본 공분산으로 그린 타원 (경험값)
%   출력 R(s).inside = epoch 별 공분산으로 본 "예측 95% 타원 안" 비율
%              (eₖᵀ P_h,k⁻¹ eₖ ≤ 5.99 인 epoch 비율, 모델이 맞으면 ≈ 95%)
% 해석: 실선이 점선보다 훨씬 크면 공분산 과대평가(보수적), 작으면 과소평가(과신).
%   점구름 중심이 원점에서 벗어나 있으면 편향(기준좌표 오차 또는 천천히 변하는 오차).

S = viz_style();
f = figure('Visible', 'off', 'Color', 'w', 'Position', [0 0 420 * numel(sets) 520]);
[tl, R] = draw_horiz_scatter(f, sets, ref);
title(tl, {info.title, ['수평 오차와 95% 오차타원 — 기준: ' info.ref_note]}, 'FontName', S.font, 'FontSize', 12, 'Color', S.ink);
exportgraphics(f, file, 'Resolution', S.dpi);
close(f);
end
