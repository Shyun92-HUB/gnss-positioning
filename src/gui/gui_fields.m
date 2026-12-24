function F = gui_fields()
% GUI_FIELDS  GUI 에 나오는 항목 표 (행 = 설정 키 하나). 묶음 '입력 파일'·'출력 파일' 은 본 창, 나머지는 설정 창의 탭.
%
%   F = gui_fields()
%   출력: F - 구조체 배열
%     .key    설정 키 (load_config 의 cfg 안 경로, 예 'data.obs')
%     .label  화면 이름,  .group 묶음 제목
%     .type   'file'  입력 파일 (여러 개면 '; ' 로 구분)    'enum' 선택 상자 (items ↔ vals)
%             'num'   숫자 (vals = [최소 최대])               'xyz'  ECEF 좌표 "X, Y, Z" [m] (빈 칸 허용)
%             'codes' 관측 코드 "C1C" 또는 "C1C, C2W" (items = 고를 수 있는 예, 직접 입력 가능)          'text' 문자열
%             'flag'  저장할 파일 체크 상자 (label = 이름 뒤에 붙는 부분, write_outputs 와 같음. items = 설명)
%     .modes  이 항목을 보여 줄 측위 방식 (빈 셀 = 항상)
%     .tip    도움말
% 이름은 측위 방식과 관계없이 같게 쓴다: '이동국 기준 좌표' (오차 = 측위한 위치 − 이 좌표), '기준국 좌표' (DGNSS, RTK 측위의 입력), '이동국 관측 파일'
% 위성 시스템 선택(systems)은 체크 상자라 gnss_gui 가 signals.* 행에 붙여 그린다.
% 설계 이유: 항목 추가가 표에 한 줄 더하는 일로 끝나고, 화면 문구도 이 파일에 모인다 (다른 언어판 준비).

A = {};                   % 항상
D = {'dgnss'};
DR = {'dgnss', 'rtk'};     % 상대측위: 기준국이 필요한 방식
SD = {'spp', 'dgnss'};    % 추정기를 고를 수 있는 방식 (RTK, PPP 는 EKF 전용)
c = {
 'mode',            '측위 방식',     '측위 방식', 'enum', {'SPP 단독측위', 'DGNSS 코드 차분', 'RTK', 'PPP'}, {'spp', 'dgnss', 'rtk', 'ppp'}, A, ''
 'estimator',       '추정기',        '측위 방식', 'enum', {'LSQ 최소제곱', 'EKF 칼만 필터'}, {'lsq', 'ekf'}, SD, 'LSQ: epoch 마다 따로 계산, EKF: 앞 epoch 을 이어 받아 추정'
 'motion',          '이동국 상태',   '측위 방식', 'enum', {'정지 측위', '이동 측위'}, {'static', 'kinematic'}, A, '정지: 이동국 기준 좌표에서 뺀 오차로 정확도를 계산한다. 이동: 시각마다 정답이 달라 정확도를 계산하지 않고, EKF 는 이동 모델로 고정한다'
 'data.ref_type',   '이동국 기준 좌표 종류',     '측위 방식', 'enum', {'직접 입력', '측위해의 평균 좌표'}, {'input', 'mean'}, A, '평균 좌표를 쓰면 흩어진 정도(정밀도)만 알 수 있고, 한쪽으로 치우친 오차는 보이지 않는다. 결과 A 와 B 를 비교할 때는 A 의 평균 좌표를 둘 다에 쓴다'
 'data.ref_xyz',    '이동국 기준 좌표', '측위 방식', 'xyz',  {}, {}, A, '그림과 표의 오차 = 측위한 위치 − 이 좌표. 불러온 결과에도 적용되고, 측위 계산에는 쓰지 않는다. ECEF X, Y, Z 또는 위도·경도·타원체고로 넣는다. 비우면 측위해의 평균 좌표를 쓴다'
 'data.base_xyz',   '기준국 좌표',   '측위 방식', 'xyz',  {}, {}, DR, '측위 계산에 쓰므로 정확해야 한다. 이 좌표의 오차가 이동국 위치에 그대로 더해진다'
 'data.obs',        '이동국 관측 파일',     '입력 파일', 'file', {}, {}, A, 'RINEX 2.11 / 3.x 관측 (CRINEX .crx 포함). 시간별 파일은 여러 개 선택'
 'data.nav',        '방송궤도력',    '입력 파일', 'file', {}, {}, A, 'RINEX 항법 파일 (BRDC 통합 파일 권장)'
 'data.base_obs',   '기준국 관측 파일', '입력 파일', 'file', {}, {}, DR, '좌표를 아는 기준국의 RINEX 관측. 이동국과 같은 날짜여야 한다. 시간별 파일은 여러 개 선택'
 'freq_mode',       '주파수',        '위성과 신호', 'enum', {'단일 주파수', '이중 주파수'}, {'single', 'dual'}, A, 'SPP 는 단일, PPP 는 이중 주파수만 지원'
 'signals.G',       'GPS',           '위성과 신호', 'codes', {'C1C', 'C2W', 'C2X', 'C5X', 'C1C, C2W', 'C1C, C2X', 'C1C, C5X', 'C1X, C5X'}, {}, A, '예: C1C (단일), C1C, C2W (이중)'
 'signals.E',       'Galileo',       '위성과 신호', 'codes', {'C1X', 'C1C', 'C5X', 'C7X', 'C8X', 'C1X, C5X', 'C1X, C7X', 'C1C, C5Q'}, {}, A, '예: C1X (단일), C1X, C5X (이중)'
 'signals.J',       'QZSS',          '위성과 신호', 'codes', {'C1C', 'C1X', 'C2X', 'C5X', 'C1C, C2X', 'C1X, C5X'}, {}, A, '예: C1C (단일), C1X, C5X (이중)'
 'signals.C',       'BeiDou',        '위성과 신호', 'codes', {'C2I', 'C6I', 'C7I', 'C1X', 'C5X', 'C2I, C6I', 'C2I, C7I', 'C1X, C5X'}, {}, A, '예: C2I (B1I 단일), C1X, C5X (B1C+B2a 이중)'
 'signals.R',       'GLONASS',       '위성과 신호', 'codes', {'C1C', 'C2C', 'C1C, C2C'}, {}, A, '예: C1C. SPP, DGNSS 에서만 지원'
 'elev_mask_deg',   '고도각 마스크 [°]', '위성과 신호', 'num', {}, [0 90], A, '이 각도보다 낮은 위성은 쓰지 않는다'
 'iono',            '전리층',        '보정과 검사', 'enum', {'Klobuchar', '보정 안 함'}, {'klobuchar', 'none'}, {'spp'}, ''
 'trop',            '대류권',        '보정과 검사', 'enum', {'Saastamoinen', '보정 안 함'}, {'saastamoinen', 'none'}, {'spp'}, ''
 'dgnss.iono',      '전리층',        '보정과 검사', 'enum', {'자동 (기선 길이로 판단)', 'Klobuchar', '보정 안 함'}, {'auto', 'klobuchar', 'none'}, D, '자동: 기선이 아래 거리 이상이면 Klobuchar 를 두 수신기에 적용하고, 짧으면 차분으로 없어진다고 본다. 이중 주파수(무전리층 조합)에서는 쓰지 않는다'
 'dgnss.iono_auto_km', '자동 기준 거리 [km]', '보정과 검사', 'num', {}, [0 10000], D, '전리층이 자동일 때 Klobuchar 를 쓰기 시작하는 기선 길이'
 'dgnss.trop',      '대류권',        '보정과 검사', 'enum', {'건조 지연 × NMF', 'Saastamoinen', '보정 안 함'}, {'nmf_hydro', 'saastamoinen', 'none'}, D, '기준국과 이동국에 각각 적용한다. 건조 지연 × NMF 는 RTKLIB 의 상대측위와 같다. 습윤 지연은 추정하지 않으며 차분으로 없어진다고 본다 (NMF: 천정 지연을 위성 방향으로 바꾸는 함수)'
 'dgnss.max_age_s', '기준국 시간차 [s]', '보정과 검사', 'num', {}, [0 3600], D, '허용 한도. 이동국 시각에 가장 가까운 기준국 관측이 이보다 멀면 그 epoch 는 해를 내지 않는다'
 'fde.method',      '이상 위성 제거', '보정과 검사', 'enum', {'w-검정', 'RAIM', '사용 안 함'}, {'wtest', 'raim', 'none'}, SD, ''
 'ekf.dynamics',    'EKF 이동 모델', '보정과 검사', 'enum', {'이동 (위치·속도)', '정지'}, {'pv', 'static'}, SD, 'EKF 를 고른 경우에만 쓴다. 이동 측위면 이동 모델로 고정된다'
 'output.name',     '파일 이름',     '출력 파일', 'text', {}, {}, A, 'results 폴더의 파일 이름 앞부분. 비우면 방식_추정기. 같은 이름의 결과는 덮어쓴다'
 'output.sol_csv',    '_sol.csv',    '출력 파일', 'flag', {'epoch 별 위치'}, {}, A, '분석 그림(run_analysis)은 이 파일을 읽는다'
 'output.res_csv',    '_res.csv',    '출력 파일', 'flag', {'위성별 잔차'}, {}, A, ''
 'output.meta_json',  '_meta.json',  '출력 파일', 'flag', {'설정과 통계'}, {}, A, '어떤 설정으로 얻은 결과인지 남긴다'
 'output.rtklib_pos', '.pos',        '출력 파일', 'flag', {'RTKLIB 형식 위치'}, {}, A, 'RTKPLOT 등에서 열 수 있는 형식'
};
F = struct('key', c(:, 1), 'label', c(:, 2), 'group', c(:, 3), 'type', c(:, 4), ...
    'items', c(:, 5), 'vals', c(:, 6), 'modes', c(:, 7), 'tip', c(:, 8));
end
