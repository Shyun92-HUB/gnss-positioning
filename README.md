# GNSS Positioning (MATLAB)

칼만 필터 기반 GNSS 측위 프로그램. GPS 의사거리 **단독측위(SPP)**, **코드 차분 측위(DGNSS)** 를 LSQ와 EKF로, 반송파 위상 **RTK** 를 EKF로 구현했다.

- 입력: RINEX 2.11 / 3.x 관측(CRINEX 포함), 방송 항법
- 모델: 방송궤도·위성시계(상대론, TGD), Sagnac, Klobuchar, Saastamoinen, Niell 매핑(NMF)
- 측위 방식(`mode`): `spp`, `dgnss`(기준국-이동국 단일차분 + 상대 시계, 기선장 기반 전리층 자동 보정), `rtk`(이중차분 위상·코드 EKF, TurboEdit 슬립 검출, LAMBDA 모호정수 고정, 중기선 전리층·대류권 상태, 수신기 안테나 PCO/PCV — 각각 설정으로 선택)
- 주파수(`signals`, `freq_mode`): 코드 선택(L1/L2/L5), DGNSS 이중 주파수 무전리층(IF) 조합, 측위 전 신호 충분성 판단, 해 없음 epoch를 이유별로 집계
- 추정기: LSQ(Bancroft 초기값, χ² 검사), EKF(pv / static, 시계 white / Allan, NIS 검사) — 설정 파일(JSON)로 선택
- 분석: ENU 오차 통계(RMS, 95%), 오차타원, NIS/NEES, RTKLIB 비교
- 검증:
  - SPP: RTKLIB 2.4.3 단독측위와 3개 상시관측소(SEJN, SUWN, CHWN)에서 3D 차이 0.14 mm 이내 일치
  - DGNSS: 6개 기선(18~190 km)에서 RTKLIB 2.4.3 DGPS와 비교. 차이 원인(SPP 사전정보, 선형화 위치)을 반영하면 3D RMS 2 mm, 국토지리정보원 성과 대비 수평 RMS 약 0.4 m
  - 이중 주파수 DGNSS: RTKLIB DGPS(`dual-freq`) 갱신 절차 재현과 차이 중앙값 0.08 mm
  - RTK: 합성 데이터 오고정 0, 고정해 3D RMS 4 mm. 3개 기선(18~35 km)에서 RTKLIB 2.4.3 RTK와 같은 정수로 고정(둘 다 fix인 epoch 위치 차이 중앙값 1~14 mm), 전리층 추정 시 국토지리정보원 성과 대비 오고정 0
  - RTK 1 s: 같은 자료에서 RTKLIB 1 s보다 정지 고정률이 높고(18 km 87.0 → 98.4%, 35 km 33.6 → 76.4%), 오고정 0. LLI 표시를 GF·MW로 확인하고, 자료 간격에 맞춰 측정 분산을 보정한 결과(docs 7.9.9)
  - LAMBDA: TU Delft LAMBDA 4.0과 실데이터 2,875개 문제에서 정수해·ratio 판정 모두 일치

툴박스 없이 기본 MATLAB 으로만 작성했고, Python 이식을 고려한 구조(struct of arrays, 함수 하나 = 파일 하나)다.

## 실행
```matlab
setup_paths
main_run('config/sejn_spp_lsq.json')     % 측위 + 결과 파일
main_run('config/sejn_cnju_dgnss_lsq.json')   % DGNSS (기준국 SEJN → 이동국 CNJU)
main_run('config/sejn_chwn_dgnss_dual_lsq.json')   % 이중 주파수 DGNSS (L1 C1C + L2 C2W, IF 조합)
main_run('config/sejn_cnju_rtk.json')         % RTK L1+L2 (SEJN → CNJU 18 km)
run_analysis({'config/sejn_spp_lsq.json', 'config/sejn_spp_ekf.json'})   % 그림
run_all_tests                             % 모듈 테스트
```
관측 데이터는 저장소에 포함하지 않는다. 받는 곳과 파일명은 [docs/README.md](docs/README.md) 9절 참고.

## 문서
설계, 수식, 설정 항목, 검증 결과, 미해결 과제는 [docs/README.md](docs/README.md)에 정리했다.

## 라이선스와 참고
- 이 저장소의 코드는 [MIT 라이선스](LICENSE)를 따른다.
- 오차 모델, 궤도력 선택, 해 검증 규칙은 [RTKLIB](https://github.com/tomojitakasu/RTKLIB) 2.4.3 (T. Takasu, BSD-2-Clause)의 단독측위·DGPS·RTK 동작을 참고해 MATLAB으로 다시 구현했다. RTKLIB 소스 코드는 포함하지 않는다.
- LAMBDA는 논문(Teunissen 1995, de Jonge & Tiberius 1996)과 RTKLIB `lambda.c`의 순서를 따라 직접 구현했다. TU Delft 공식 LAMBDA 코드는 포함하지 않는다(재배포 불가, 교차검증에만 사용).
- 안테나 모델 파일(IGS `igs20.atx`)은 포함하지 않는다. 받는 곳은 docs/README.md 9.2절.
