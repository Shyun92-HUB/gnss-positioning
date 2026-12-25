function q = obs_pack(c)
% OBS_PACK  epoch 별로 모은 obs_rows 의 표(cell)를 res.obs_tab 구조로 묶는다: rcv(1 이동국, 2 기준국), epoch, sat, freq, el, az, snr, slip(원인)
T = vertcat(zeros(0, 8), c{:});
q = struct('epoch', T(:, 1), 'sat', T(:, 2), 'freq', T(:, 3), 'el', T(:, 4), 'az', T(:, 5), 'snr', T(:, 6), 'rcv', T(:, 7), 'slip', T(:, 8));
end
