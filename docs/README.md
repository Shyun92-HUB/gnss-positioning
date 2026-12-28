# Kalman Filter Notes for GNSS — MATLAB 측위 프로그램

칼만 필터 기반 GNSS 측위 프로그램이다. 설정 파일 하나로 측위 방식(mode)과 추정기(estimator)를 고른다.

- **1단계:** GPS L1 C/A 의사거리 단독측위(SPP)를 최소제곱(LSQ)과 확장 칼만 필터(EKF)로 수행한다. 결과는 기준 좌표, RTKLIB 결과와 비교한다.
- **2단계:** 코드 차분 측위(DGNSS, 단일·이중 주파수), 위성 단위 이상치 제거(FDE)
- **3단계:** 반송파 위상 RTK — 이중차분 EKF, 사이클 슬립 검출, LAMBDA 모호정수 고정, 전리층·대류권 상태 추정, 수신기 안테나 PCO/PCV 보정 (7.9절)
- **4단계 (현재):** PPP — 정밀궤도·시계(SP3, CLK), 위성·수신기 안테나, 코드 Bias(OSB), 고체조석, wind-up, ZWD 상태, float 모호 (7.10절)
- **Python 이식:** 툴박스, 클래스, table을 쓰지 않는다. 데이터는 "배열을 필드로 가진 struct"로 다루고, 설정은 JSON, 결과는 CSV와 JSON으로 저장한다.

| 단계 | 내용 | 상태 |
|---|---|---|
| 1 | 뼈대(설정, 시간, 좌표) | 완료 |
| 2 | 항법 메시지, 위성 궤도·시계 | 완료 |
| 3 | 보정 모델(Sagnac, Klobuchar, Saastamoinen, 가중치) | 완료 |
| 4 | RINEX 관측 읽기(2.11, 3.0x, Hatanaka CRINEX 3) | 완료 |
| 5 | SPP 측정 모델 + LSQ | 완료 |
| 6 | EKF | 완료 |
| 7 | 결과 파일(CSV, JSON, RTKLIB .pos) | 완료 |
| 8 | 분석 그림 | 완료 |
| 9a | RTKLIB 2.4.3 b34 비교 | 완료: LSQ − RTKLIB 최대 0.1 mm |
| 9b | 기준 좌표 검증 | NGII 성과 적용 완료. ITRF 시점 확인용 IGS SINEX 비교는 선택 |
| 10 | DGNSS (단일·이중 주파수), FDE | 완료 (7.6, 7.8) |
| 11 | RTK: float EKF, 슬립 검출, LAMBDA 고정, fix-and-hold | 완료 (7.9) |
| 12 | RTK: 전리층·대류권 상태, 안테나 PCO/PCV, RTKLIB 비교 | 완료 (7.9) |
| 13 | PPP: 정밀궤도·시계, 오차 모델, float EKF, 정지·동적, RTKLIB 비교 | 완료 (7.10) |

---

## 1. 빠른 실행

처음 쓰는 사람을 위한 예제와 화면 설명은 [사용 안내](GUIDE.md)에 있다.

```matlab
cd D:/GNSS_positioning_algorithm
setup_paths
run_all_tests                                   % 모듈 테스트 51개 (RTKLIB 결과 파일이 있으면 약 1시간)

main_run('config/sejn_spp_lsq.json')            % 측위 → results/sejn_spp_lsq_*
main_run('config/sejn_spp_ekf.json')
main_run('config/sejn_spp_ekf_static.json')
main_run('config/sejn_cnju_rtk.json')           % RTK L1+L2 (기준국 SEJN → 이동국 CNJU, 18 km)
main_run('config/suwn_ppp_static.json')         % PPP 정지 (SUWN, CODE 최종 제품 필요: 9.2절)
main_run('config/suwn_ppp_kin.json')            % PPP 동적

run_analysis({'config/sejn_spp_lsq.json', ...   % 저장된 CSV 로 그림·통계표
              'config/sejn_spp_ekf.json', ...
              'config/sejn_spp_ekf_static.json'})
```

명령창 배치 실행(Windows): MATLAB 배치 출력은 CP949로 나오므로 `-logfile`로 저장한 뒤 읽는다.
```powershell
& "C:\Program Files\MATLAB\R2023a\bin\matlab.exe" -batch "cd('D:/GNSS_positioning_algorithm'); setup_paths; exit(run_all_tests)" -logfile run.log
```

---

## 2. 폴더 구조

```
main_run.m              진입점: 설정 → 측위 → 결과 파일
gnss_gui.m              GUI 진입점 (7.16)
setup_paths.m           src/, tests/ 를 경로에 추가
config/                 default.json (모든 기본값) + 실험별 설정 (바꿀 키만)
config/examples/        사용 안내(GUIDE.md)의 예제 설정
src/common/             상수, 설정 읽기, 위성번호, χ² 분위수, 백분위수
src/time/               달력 ↔ (GPS week, tow), 시각 문자열
src/coord/              ECEF ↔ LLH, ENU 회전, 방위각·고도각
src/io/                 RINEX obs/nav, CRINEX 해제, 결과 CSV/JSON/.pos, RTKLIB .pos 읽기, SP3, RINEX CLK, ANTEX, Bias-SINEX
src/orbit/              궤도력 선택, 위성 위치·시계 (방송, 정밀 SP3/CLK 보간), URA 분산
src/models/             Sagnac 거리, Klobuchar, Saastamoinen, NMF, 측정 분산, 안테나 보정 (수신기 ant_model, 위성 sat_ant_off),
                        태양·달 위치, GMST, 고체조석, 위상 wind-up
src/modes/              측위 방식별 측정 모델 (meas_model_spp, _dgnss, _rtk, _ppp; 수신기 쪽 공통 모델 rcv_model)
src/ppp/                PPP 제품 준비 (ppp_products: SP3, CLK, OSB, 위성·수신기 안테나)
src/estimators/         LSQ, EKF (predict/update), 과정 모델, 상태 배치, DOP, w-검정
src/rtk/                슬립 검출, 모호정수·전리층·대류권 상태 관리, LAMBDA, 고정, 안테나 설정
src/engine/             epoch 루프 (run_positioning, RTK 는 run_rtk, PPP 는 run_ppp), 결과 저장 (write_outputs)
src/gui/                GUI 항목 표, 화면 값 ↔ 설정 변환, 입력 파일 확인
src/analysis/           오차·통계, 오차타원, RTKLIB 비교, 그림
tests/                  모듈별 테스트 (run_all_tests)
data/raw/daily/         일간 30 s 관측·항법 파일 (직접 받음; 저장소에 넣지 않음)
data/raw/hourly/        시간별 1 s 관측·항법 파일 (직접 받음; 저장소에 넣지 않음)
data/antex/             IGS 안테나 모델 igs20.atx (직접 받음; 저장소에 넣지 않음, 9.2절)
data/products/          CODE 정밀 제품 SP3, CLK, OSB, SNX (직접 받음; 저장소에 넣지 않음, 9.2절)
data/rtklib/            RTKLIB 설정(.conf, 저장소 포함)과 결과(.pos, 저장소에 넣지 않음)
results/                결과 CSV/JSON/.pos, figures/
```

---

## 3. 처리 흐름과 핵심 수식

### 3.1 epoch 하나의 처리 ([run_positioning.m](../src/engine/run_positioning.m))
1. **위성 위치·시계** ([sat_posclk.m](../src/orbit/sat_posclk.m)): 수신 시각과 의사거리로 송신 시각을 구한다.
   - `t_tx = t_rx − P/c − dts`
   - 방송 궤도력으로 위성 위치와 시계를 계산한다(IS-GPS-200).
     - 케플러 방정식을 뉴턴 반복으로 푼다.
     - 조화 보정항을 더한다.
     - `Ωk = Ω0 + (Ω̇ − ωe)tk − ωe·toe`
   - 위성 시계: `dts = af0 + af1·dt + af2·dt² + F·e·√A·sinE`(상대론 항 포함). TGD는 측정 모델에서 뺀다.
2. **측정 모델** ([meas_model_spp.m](../src/modes/meas_model_spp.m)):
   - 잔차: `v = P − (ρ + c·dtr − c·(dts − TGD) + I + T)`
   - 기하 거리 ρ에는 Sagnac 보정 `ωe(xs·yr − ys·xr)/c`를 넣는다.
   - 전리층 I는 Klobuchar, 대류권 T는 Saastamoinen(표준대기, 습도 0.7, 1/sin el 매핑)이다.
   - 자코비안 H의 행은 `[−eᵀ, 1]`이다(e: 시선 단위벡터).
   - R은 대각행렬이고 RTKLIB `varerr`를 그대로 쓴다:
     `σ² = eratio²(a² + b²/sin el) + 0.3² + σ²_URA + σ²_ion(=(0.5·I)²) + σ²_trop(=(0.3/(sin el + 0.1))²)`
   - 고도각 마스크(15°)를 적용한다.
3. **추정**: LSQ 또는 EKF(아래).
4. **품질 검사**: RTKLIB `valsol`과 같은 기준이다.
   - 가중 잔차제곱합 `vᵀWv > χ²(0.999, m−4)`이면 거부한다.
   - `GDOP > 30`이면 거부한다.
   - 거부된 epoch도 결과 파일에는 남기고 `valid = 0`으로 표시한다. RTKLIB은 이런 epoch를 아예 출력하지 않는다.

### 3.2 LSQ ([lsq_solve.m](../src/estimators/lsq_solve.m))
- 상태 `x = [r(3), c·dtr]`이다.
- 가중 Gauss–Newton 반복으로 푼다:
  - `dx = (W^{1/2}H) \ (W^{1/2}v)`(QR 분해, 정규방정식보다 수치적으로 안정)
  - `‖dx‖ < 1e-4 m`이면 정지한다.
- 공분산은 `P = (HᵀWH)⁻¹`이고, 가중 잔차제곱합은 `vᵀWv ~ χ²(m−4)`이다.
- **초기값:** 직전 epoch 해를 쓴다(warm start, RTKLIB `pntpos`와 같음). 직전 해가 없는 첫 epoch에는 **Bancroft 닫힌 해**([bancroft.m](../src/estimators/bancroft.m))를 쓴다(`lsq.init = "bancroft"`, 기본값). `"zero"`로 두면 RTKLIB처럼 지구 중심(0)에서 시작한다.
  - **Bancroft 방법:** `(P_i − b)² = |s_i − r|²`를 로렌츠 내적 `⟨a,c⟩ = a₁c₁ + a₂c₂ + a₃c₃ − a₄c₄`로 쓰면, `B_i = [s_i, P_i]`, `y = [r, b]`에 대해 `⟨B_i,y⟩ = ⟨B_i,B_i⟩/2 + Λ`, `Λ = ⟨y,y⟩/2`이다.
  - 이것을 행렬로 풀면 `y = v + Λu`(`u = M B⁺1`, `v = M B⁺a`)이고, Λ에 대한 2차식 `⟨u,u⟩Λ² + 2(⟨u,v⟩ − 1)Λ + ⟨v,v⟩ = 0`이 나온다. 두 근 중 지구 표면에 가까운 해를 고른다.
  - 지구 자전은 위성 위치를 `ωe·(P − b)/c`만큼 돌려서 반영하고, b를 갱신하며 두 번 푼다.
  - **검증** (`test_bancroft`):
    - 잡음이 없으면 참값을 2e-8 m 이내로 복원한다.
    - 잡음 σ = 3 m(N = 8)에서 오차 RMS는 LSQ와 같다(비 1.000).
    - SEJN 첫 epoch에서는 대기를 무시했는데도 오차가 4.6 m다.
    - 첫 epoch LSQ 반복은 6회에서 3회로 줄고, 하루 전체 최종 해는 `zero`와 3e-8 m 이내로 같다(SPP, DGNSS 모두).
  - **장점:** 첫 반복부터 고도각 마스크와 대기 보정이 정상 적용된다. 지구 중심에서 출발하면 첫 반복은 고도각 90°, 대기 0으로 계산된다.

### 3.3 EKF ([process_model.m](../src/estimators/process_model.m), [ekf_update.m](../src/estimators/ekf_update.m))

**상태** ([state_map.m](../src/estimators/state_map.m))
- `pv`(기본, 8개): `[r(3), v(3), c·dtr, c·ḋtr]`
- `static`(5개): `[r(3), c·dtr, c·ḋtr]`

**위치·속도 과정 모델**
- `pv`: 백색잡음 가속도(WNA) 모델이다.
  - `F = [I dt·I; 0 I]`
  - `Q = q·[dt³/3 dt²/2; dt²/2 dt]`
  - q는 ENU에서 수평과 수직을 따로 주고 ECEF로 회전한다: `Rᵀ diag(q_h, q_h, q_v) R`
  - 선택 이유: 정지국과 이동체를 같은 모델로 다루고, q 하나로 조절할 수 있다.
- `static`: 위치를 랜덤워크로 둔다. `Q = q_pos·dt·I`

**시계 과정 모델**
- `allan`: 바이어스·드리프트 2상태 모델이다(Brown & Hwang).
  - `S_b = c²h0/2`, `S_d = c²·2π²·h₋₂`
  - `Q = [S_b·dt + S_d·dt³/3, S_d·dt²/2; S_d·dt²/2, S_d·dt]`
  - 잔차 공통성분의 중앙값이 1000 m를 넘으면 시계 점프로 보고 시계 상태를 재설정한다.
- `white`: 매 epoch 시계 바이어스를 큰 분산(1e10 m²)으로 다시 추정한다. 시계 조정이나 점프에 강하다.

**측정 갱신**
- `ν = z − h(x⁻)`, `S = HP⁻Hᵀ + R`, `K = P⁻HᵀS⁻¹`
- Joseph 형식 `P⁺ = (I−KH)P⁻(I−KH)ᵀ + KRKᵀ`를 쓴다. 분산 크기가 크게 다른 상태(시계 1e10 m², 위치 수 m²)가 섞여도 대칭성과 양의 정부호가 유지된다.
- 게이팅: `|νᵢ|/√Sᵢᵢ > 5`인 위성은 제외한다. 절반 넘게 걸리면 사전 상태가 틀린 것으로 보고 LSQ로 재초기화한다.
- `NIS = νᵀS⁻¹ν ~ χ²(m)`

**초기화와 예외 처리**
- 첫 유효 LSQ 해와 그 공분산으로 시작한다. 속도는 0 ± 10 m/s, 드리프트는 0 ± 100 m/s로 둔다.
- 데이터 공백이 60 s를 넘으면 재초기화한다.
- 위성 수가 `min_sats`보다 적으면 예측값을 출력한다.

**위성이 4개 미만이어도 갱신되는 이유:** 예측된 사전 정보가 측정이 부족한 차원을 채운다. 속도와 드리프트는 의사거리로 직접 관측되지 않고, F를 통해 시간에 걸쳐 관측된다. Doppler를 넣으면 직접 관측된다.

### 3.4 일관성 지표
| 지표 | 정의 | 분포 (모델 일치 시) | 의미 |
|---|---|---|---|
| NEES | `eᵀP⁻¹e`, e = 추정 위치 − 기준 | χ²(3) | 공분산 P가 실제 오차와 맞는가 (참값 필요) |
| NIS | `νᵀS⁻¹ν` (EKF 사전 혁신) | χ²(m) | Q, R이 맞는가 (참값 불필요) |
| vᵀWv | LSQ 사후 잔차 | χ²(m−4) | R이 맞는가 |

χ² 분위수는 툴박스 없이 `chi2_inv(p, k) = 2·gammaincinv(p, k/2)`로 계산한다(Python: `scipy.special.gammaincinv`).

---

## 4. 설정 파일

- [config/default.json](../config/default.json)에 모든 키의 기본값이 있다. 실험별 파일에는 바꿀 키만 적으면 된다(재귀 병합).
- 허용되지 않은 값은 에러로 거부한다.

| 키 | 기본값 | 설명 |
|---|---|---|
| `data.obs`, `data.nav` | | 관측(.rnx/.crx, RINEX 2.11/3.0x), 항법 파일 |
| `motion` | `static` | `static` 정지 측위, `kinematic` 이동 측위(정확도를 계산하지 않고 `ekf`·`rtk`·`ppp`의 `dynamics`를 이동 모델로 고정) |
| `data.ref_xyz` | `[]` | 이동국 기준 좌표 ECEF. 비우면 측위해의 평균 좌표를 쓰고 출처를 `solution_mean`으로 남김 |
| `data.ref_type` | `input` | `input` `ref_xyz` 사용, `mean` 측위해의 평균 좌표 사용(흩어진 정도만 보임) |
| `data.ref_label` | `""` | 기준 좌표 출처 (그림 제목과 meta.json에 표시) |
| `data.rtklib_pos` | | RTKLIB 결과(.pos). 파일이 있을 때만 비교 |
| `mode` / `estimator` | `spp` / `lsq` | `ekf` 선택 가능 |
| `systems` | `["G"]` | 사용 시스템. `"G"`, `"E"`(Galileo), `"J"`(QZSS), `"C"`(BeiDou), `"R"`(GLONASS) 중에서 고른다. 첫 시스템이 수신기 시계의 기준이다. 여러 시스템은 `spp`, `dgnss`, `rtk`, `ppp`에서 모두 쓸 수 있다. GLONASS는 `spp`, `dgnss`만 된다 |
| `signals.G` | `C1C` | 의사거리 코드 하나(`"C1C"`) 또는 목록(`["C1C", "C2W"]`). 대역 숫자로 주파수를 정한다(1 = L1, 2 = L2, 5 = L5). 주파수마다 코드 하나를 고정해 모든 위성에 같은 코드를 쓴다 |
| `signals.E`, `signals.J` | `C1X`, `C1C` | Galileo(1 = E1, 5 = E5a, 7 = E5b, 8 = E5, 6 = E6), QZSS(GPS와 같은 대역) 코드. 이중 주파수 Galileo는 I/NAV 시계 기준과 같은 E1+E5b(`["C1X", "C7X"]`) |
| `signals.C` | `C2I` | BeiDou 코드(2 = B1I, 7 = B2I, 6 = B3I, 1 = B1C, 5 = B2a, 8 = B2). `spp`는 방송 TGD1이 정의된 B1I만 지원 (7.12절) |
| `signals.R` | `C1C` | GLONASS 코드(1 = G1, 2 = G2: FDMA, 위성별 주파수 / 4 = G1a, 6 = G2a, 3 = G3: CDMA). `spp`는 G1만 지원 (7.13절) |
| `gal_nav` | `inav` | Galileo 궤도력 종류. `inav`(E1/E5b 시계, RTKLIB 기본) 또는 `fnav`(E1/E5a) |
| `nav_compat` | `none` | `rtklib`: RTKLIB 2.4.3의 궤도력 중복 제거, 군지연(TGD·BGD) 레코드 선택, B1I·G1 전리층 분산 배율을 그대로 흉내 냄. RTKLIB과 비교할 때만 쓴다 (7.11–7.13절) |
| `qzss_isb` | true | QZSS 시계(ISB_J)를 따로 추정. `false`면 GPS 시계를 같이 씀 (RTKLIB 2.4.3과 같음, 첫 시스템이 `G`여야 함) |
| `ekf.q_isb`, `ekf.init_sigma_isb` | 1e-4 m²/s, 100 m | 시스템 간 Bias(ISB) 랜덤워크 PSD, 그 시스템 위성이 없던 상태에서 시작할 때의 σ |
| `freq_mode` | `single` | `single`: 목록의 첫 코드만 사용. `dual`: 앞의 두 코드(서로 다른 대역)로 무전리층(IF) 조합. DGNSS만 지원하고 (다중 GNSS 포함, 7.14.4절), SPP는 L1/E1/B1I/G1 단일만 지원 (7.6절) |
| `signal_check.min_frac`, `on_fail` | 0.9, `warn` | 측위 전 신호 충분성 판단. 사용 가능 위성 ≥ 4개인 epoch 비율이 `min_frac` 미만이면 `warn`(경고 후 진행) 또는 `error`(중단) |
| `elev_mask_deg` | 15 | 고도각 마스크 [°] |
| `snr_mask_dbhz`, `snr_mask2_dbhz` | 0, 0 | 첫 주파수와 둘째 주파수의 SNR 마스크 [dBHz], 0이면 끔 ([snr_mask.m](../src/engine/snr_mask.m)). 네 측위 방식의 이동국과 기준국에 모두 적용한다. 한 주파수만 기준보다 약해도 그 epoch에서 위성을 뺀다. 사이클 슬립 검출은 빼기 전의 관측으로 한다. 관측 파일에 SNR이 없는 신호에는 적용하지 않고 알린다 |
| `iono`, `trop` | `klobuchar`, `saastamoinen` | `none`이면 보정 없이 RTKLIB 기본 오차(5 m, 3 m)를 분산에 넣음 |
| `sat_clock_tgd`, `sagnac` | true | TGD, 지구자전 보정 |
| `weight.type` | `rtklib` | `equal`, `elevation`, `rtklib` |
| `weight.a`, `weight.b`, `weight.eratio` | 0.003, 0.003, 100 | RTKLIB 기본값과 같음 (`err = [100, 0.003, 0.003]`) |
| `weight.efact_glo` | 1.5 | `rtklib` 가중치에서 GLONASS 수신기 잡음 σ 배율 (RTKLIB EFACT_GLO). 다른 시스템은 `efact_gps` |
| `lsq.chi2_alpha`, `lsq.max_gdop` | 0.001, 30 | RTKLIB `valsol` 기준 |
| `ekf.dynamics` | `pv` | `static` 선택 가능 |
| `ekf.q_acc_h`, `ekf.q_acc_v` | 0.01 m²/s³ | 백색잡음 가속도 PSD (수평, 수직) |
| `ekf.q_pos_static` | 1e-8 m²/s | static 위치 랜덤워크 |
| `ekf.clock_model` | `allan` | `white` 선택 가능. SEJN 첫 실행은 `white` |
| `ekf.h0`, `ekf.h_2` | 2e-19, 2e-20 | Allan 계수 (TCXO 기준) |
| `ekf.gate_sigma`, `ekf.max_gap`, `ekf.min_sats` | 5, 60 s, 4 | 게이팅, 재초기화 공백(마지막 측정 갱신 이후 경과 시간), 최소 위성 수(미만이면 예측만 하고 해를 내지 않음, `stat = 'lack'`) |
| `ekf.sat_bias.enable` | false | 위성별 의사거리 Bias 상태(FOGM, 32개) 추가 (7.5절, 확장 실험) |
| `ekf.sat_bias.tau_s`, `scale`, `sigma_m` | 1800, 0.3, 0 | 시정수, 모델 Bias σ 배율 (sigma_m > 0 이면 모든 위성 고정 σ) |
| `ekf.sat_bias.white_a`, `white_b` | 0.092, 0.103 m | Bias를 상태로 뺀 뒤 R 에 남기는 백색잡음 a² + b²/sin²el (SEJN 식별값) |
| `mode` | "spp" | "spp" 또는 "dgnss" (7.6절) |
| `data.base_obs`, `data.base_xyz` | "", [] | DGNSS 기준국 관측 파일, 기준국 좌표 ECEF [m] |
| `dgnss.iono` | "auto" | "auto"(기선장 ≥ iono_auto_km 이면 Klobuchar), "none", "klobuchar" |
| `dgnss.iono_auto_km` | 20 | 전리층 자동 보정을 시작하는 기선장 [km] (중기선 경계) |
| `dgnss.trop` | "nmf_hydro" | 건조 천정지연 × NMF (RTKLIB 상대측위와 같음), "saastamoinen", "none" |
| `dgnss.max_age_s`, `require_phase`, `err_bl` | 30, true, 0 | 기준국 관측 허용 시간차, 사용 주파수 위상 필수 여부(관측 유무 판단용), 기선 비례 분산 계수 |
| `dgnss.if_var_factor` | 3 | 이중 주파수(IF) 측정 분산 배수 (RTKLIB `varerr`와 같음). 이론값은 주파수별 잡음이 같을 때 Σcoef² (L1/L2 8.9) |
| `lsq.validate` | true | LSQ 해의 χ²·GDOP 검사 (RTKLIB `valsol`과 같은 식). DGNSS 설정 파일도 true. RTKLIB DGPS와 비교할 때만 false |
| `ekf.nis_check`, `nis_alpha`, `nis_max_fail` | true, 0.001, 3 | EKF epoch NIS 검사. `νᵀS⁻¹ν > χ²(1−α, m)`이면 갱신하지 않고 무효 처리하고, 연속 실패 시 LSQ로 재초기화 |
| `fde.method` | `wtest` | 위성 단위 이상치 검출·제거 (7.8절). `wtest`(Baarda w-검정, LSQ·EKF), `raim`(RTKLIB `raim_fde`와 같은 방식, LSQ만), `none`. RTKLIB 비교 기준 SPP 설정(`*_spp_lsq.json`)과 RTKLIB 재현 테스트는 `none` |
| `fde.alpha`, `fde.power` | 0.001, 0.8 | 측정 하나의 양측 유의수준 α₀(임계값 k = 3.29), MDB 검출력 γ |
| `fde.trigger`, `fde.max_exclude` | `always`, 2 | `always`: 매 epoch 검사, `global`: χ²(EKF는 NIS) 검사 실패 epoch만. 한 epoch에서 뺄 수 있는 최대 위성 수 |
| `lsq.init` | "bancroft" | 직전 해가 없을 때(첫 epoch)의 LSQ 초기값. "bancroft"(닫힌 해) 또는 "zero"(지구 중심, RTKLIB과 같음) |
| `mode` = `"rtk"` | | 반송파 위상 RTK (7.9절). 추정기는 EKF만. `data.base_obs`, `data.base_xyz` 필요. `freq_mode = "dual"`이면 L1+L2 위상·코드를 조합하지 않고 그대로 쓴다 |
| `data.antex` | `""` | ANTEX 파일 경로 (`rtk.ant_corr` ≠ none, PPP 안테나 보정에 필요) |

RTK 설정 (`rtk.*`, 기본값은 [default.json](../config/default.json)):

| 키 | 기본값 | 설명 |
|---|---|---|
| `dynamics` | `kinematic` | `kinematic`: 위치·속도 WNA (`ekf.q_acc_h/v`), `static`: 위치 랜덤워크. 정지점이면 `static`을 고른다(고정률이 높고 `err_corr_s`의 기본 보정이 켜짐) |
| `err_corr_s` | `auto` | 측정 오차 상관 시간 τ_c [s]. 간격 Δt < τ_c이면 위상·코드 표준편차를 √(τ_c/Δt)배 한다(7.9.9). `auto`는 `dynamics`에 따라 `err_corr_static_s`(30) / `err_corr_kin_s`(0 = 끔). 숫자를 주면 모드와 상관없이 그 값 |
| `q_pos_static` | 0 m²/s | static 위치 과정잡음. 정지점에는 0 (RTKLIB `dynamics = off`와 같음). SPP용 `ekf.q_pos_static`(1e-8)과 따로 둔 이유는 1e-8이면 하루 동안 cm 수준으로 떠돌기 때문 |
| `trop` | `nmf_hydro` | 대류권 사전 모델: 건조 천정지연 × NMF 건조 매핑 (RTKLIB 상대측위와 같음) |
| `iono` | `auto` | 단일차분 경사 전리층 상태. `none`, `est`(항상), `auto`(L1+L2이고 기선 ≥ `iono_auto_km`일 때만, epoch마다 판단) |
| `iono_auto_km` | 20 | 중기선 기준 [km]. DGNSS `dgnss.iono_auto_km`과 같은 값 |
| `std_iono`, `prn_iono` | 0.01 m, 1e-4 m/√s | 전리층 초기 σ와 랜덤워크 PSD의 10 km당 값 (기선 길이에 비례, RTKLIB `stats-stdiono/prniono`와 같은 정의) |
| `trop_est` | `none` | 이동국·기준국 천정 습윤지연 상태. `none`, `est`, `auto`(기선 ≥ `trop_auto_km`). 전리층과 별개 옵션이라 둘 다 켤 수 있다 |
| `trop_auto_km`, `std_trop`, `prn_trop` | 20, 0.3 m, 1e-4 m/√s | 대류권 상태 자동 기준, 초기 σ, 랜덤워크 PSD |
| `ant_corr` | `none` | 수신기 안테나 보정. `pco`(시스템·주파수별 위상중심 오프셋 + 안테나 높이), `pco_pcv`(+ 천정각별 PCV). 안테나 종류·높이는 RINEX 헤더에서 읽는다 |
| `ant_type_rover`, `ant_type_base` | `""` | 헤더 대신 쓸 안테나 종류(예 `"TRM57971.00 NONE"`). 비우면 헤더 값. 높이는 헤더 값 |
| `std_amb0`, `prn_amb` | 30 cycle, 1e-4 | 모호정수 초기 σ, 과정잡음 |
| `max_age_s`, `max_gap`, `min_sats` | 30 s, 60 s, 4 | 기준국 관측 허용 시간차, 필터 재초기화 공백, 최소 위성 수 |
| `reset_on_reject` | true | 게이팅·w-검정으로 빠진 위상 행의 모호정수를 재시작 (놓친 슬립 대응) |
| `ar_enable` | true | 모호정수 고정 사용 여부. `false`면 float만 낸다 |
| `ar_mode` | `continuous` | 고정한 정수를 필터에 쓰는 방식. `continuous`(매 epoch 독립 고정, 필터는 float 유지), `fix_and_hold`(연속 고정 후 정수를 가상 측정으로 필터에 넣음) |
| `ar_subset`, `ar_subset_p0` | `full`, 0.999 | 고정 범위. 전체 고정이 ratio 검정에 실패한 epoch 에서만 쓰인다. `full`(전체만), `success_rate`(LAMBDA 역상관 공간에서 bootstrapping 성공률 ≥ `ar_subset_p0`인 정수 조합만 고정), `elevation`(고도각 낮은 위성부터 빼며 재시도, 비교용) |
| `ar_ratio`, `ar_min_amb`, `ar_elmask_deg` | 3, 3, 15° | ratio 검정 임계값, 최소 고정 대상 수, 고정 대상 고도각 |
| `ar_min_lock`, `ar_max_std` | 0, 0 | 연속 추적 epoch 하한, DD float σ 상한 [cycle] (0이면 끔). 실험 결과 켜면 오고정이 늘어 끔 (7.9.6) |
| `bds_geo_igso_ar` | `float` | 전리층 상태를 추정하는 epoch의 BeiDou GEO·IGSO 처리. `float`: 측정에는 쓰고 모호정수 고정·기준 위성에서 뺌, `exclude`: 측정에서도 뺌, `fix`: 다른 위성과 같이 고정(비교용) (7.15.2c) |
| `fix_res_thres` | 4 | 고정해 잔차 검사: 모든 행 \|v\|/σ ≤ 4여야 fix |
| `hold_min_fix`, `hold_var` | 10, 0.001 cycle² | fix-and-hold 시작 연속 고정 수, 가상 측정 분산 |
| `slip_method` | `turboedit` | `turboedit`(LLI + GF + MW), `gf`(LLI + GF), `lli`(LLI만), `gf_mw`(LLI를 보지 않고 GF + MW). 뒤의 둘은 비교용. `gf_mw`는 한쪽 주파수만 빠진 동안 GF·MW 이력을 유지했다가 다시 잡히면 비교하며, 단일 주파수에서는 끊긴 시간만 본다 |
| `slip_gf_m`, `slip_mw_k`, `slip_mw_*` | 0.05 m, 4, … | GF 예측 잔차 임계값, MW 판정 배수와 평균·분산 추정 설정 |
| `slip_lli` | `verify` | LLI 추적 끊김 표시 처리. `reset`: 표시되면 슬립(RTKLIB과 같음), `verify`: GF·MW로 확인해 연속이면 유지(7.9.3) |
| `slip_lli_gf_m`, `slip_lli_gap_s` | 0.02 m, 10 s | `verify`에서 표시를 무시할 GF 예측 잔차 상한, 마지막 이중 주파수 GF부터 확인할 수 있는 최대 간격(30 s 자료는 넘으므로 `reset`과 같음) |
| `max_out_s` | 150 s | 이보다 오래 끊긴 위성은 모호정수·전리층 상태 재시작 |
| `mode` = `"ppp"` | | PPP (7.10절). `freq_mode = "dual"`(IF) 필수. 슬립 검출 설정 `rtk.slip_*`, `rtk.max_out_s`를 함께 쓴다 |
| `data.sp3`, `data.clk`, `data.bia` | `[]`, `""`, `""` | 정밀궤도 SP3 목록(앞뒤 날 포함 권장), 정밀시계 CLK(비우면 SP3 시계), Bias-SINEX OSB. 여러 날이면 CLK와 OSB도 날마다 하나씩 목록으로 |
| `ppp.dynamics` | `static` | `static`(위치 상수) 또는 `kinematic`(매 epoch 위치 σ = `std_pos_kin`으로 다시 풂) |
| `ppp.q_pos_static`, `std_pos_kin`, `std_clk` | 0, 100 m, 100 m | 정지 위치 과정잡음, 동적 위치·수신기 시계의 매 epoch σ |
| `ppp.std_trop`, `prn_trop` | 0.3 m, 1e-4 m/√s | ZWD 초기 σ, 랜덤워크 |
| `ppp.std_amb0`, `prn_amb` | 30 m, 0 | IF 모호 초기 σ, 과정잡음 |
| `ppp.ant_corr`, `sat_ant`, `osb`, `tide`, `windup` | `pco_pcv`, t, `auto`, t, t | 수신기 안테나, 위성 PCO/PCV, 코드 Bias, 고체조석, wind-up. `osb`: `auto`(`data.bia`가 있으면 보정, 없으면 보정 없이 측위하고 알림), `on`(파일 필수), `off`. 예전 설정의 `true`/`false`는 `on`/`off`로 읽는다 |
| `ppp.min_sats`, `max_gap`, `reset_on_reject`, `init_iter` | 5, 120 s, t, 10 | 최소 위성 수, 이보다 긴 공백이면 재초기화, 거부된 위상 행 모호 재시작, 초기 LSQ 반복 |
| `output.dir`, `output.name` | `results`, | 결과 파일 `<dir>/<name>_*` |
| `output.sol_csv`, `res_csv`, `meta_json`, `rtklib_pos` | t, t, t, f | 출력 파일 선택 |
| `output.figures` | `results/figures` | 분석 그림 폴더 |
| `plot.*` | 자동 (`res_code` ±3 m, `rms_code` 0~1.5 m, `snr` 20~60 dBHz) | GUI 그래프 설정 ([plot_opts.m](../src/analysis/plot_opts.m)): 축 범위 `[최소, 최대]`(`[]` 자동, 한쪽만 자동이면 `null`), `dop_lines`, `line_width`, `ellipse`. 측위 계산에는 쓰지 않는다 |

실험 설정 파일:
| 파일 | 추정기 | 동역학 / 시계 |
|---|---|---|
| [sejn_spp_lsq.json](../config/sejn_spp_lsq.json) | LSQ | |
| [sejn_spp_ekf.json](../config/sejn_spp_ekf.json) | EKF | pv (q = 0.01) / white |
| [sejn_spp_ekf_static.json](../config/sejn_spp_ekf_static.json) | EKF | static (q = 1e-8) / allan |

- **시계 모델:** SEJN 수신기(Trimble NetR9)는 시계를 GPS 시각에 맞춰 조정(steering)하므로 ms 점프가 없다. Allan 계수는 TCXO 기본값을 그대로 썼고, 하루 동안 시계 점프 검출은 0회였다. 외부 원자시계를 쓰는 관측소라면 IGS 관측소 로그에서 주파수 표준을 확인하고 계수를 바꾼다.

---

## 5. 출력 파일

`main_run`이 `results/<name>_*`에 다음 파일을 저장한다([write_outputs.m](../src/engine/write_outputs.m)).

| 파일 | 형식 | 내용 |
|---|---|---|
| `_sol.csv` | epoch당 1행, 36열 (RTK는 42열) | 위치, 속도, 시계, 공분산, DOP, NIS/vᵀWv, 상태 |
| `_res.csv` | epoch×위성 long 형식 | 사후 잔차 `v_m`, 측정 σ `sigma_m`, 정규화 잔차 `vn`, 고도각·방위각, (SPP·DGNSS) 첫 주파수의 신호 세기 `snr_dbhz`, (RTK·PPP) 코드·위상 구분 `type`(1 위상, 2 코드)과 주파수 순번 `freq`, (RTK) 이중차분의 기준 위성 `ref`와 고정해의 잔차 `v_fix_m`(고정한 epoch만, `v_m`은 실수해) |
| `_obs.csv` | 수신기×epoch×위성×주파수 long 형식 (SPP 제외) | 관측 상태: 수신기 `rcv`(1 이동국, 2 기준국), 주파수 순번 `freq`, 고도각·방위각, 신호 세기 `snr_dbhz`, 사이클 슬립 `slip`(0 없음, 1 LLI, 2 GF, 3 신호 끊김, 4 MW). RTK는 이동국과 기준국, PPP는 이동국, DGNSS는 기준국(첫 주파수, 슬립 검사 없음)이다. 고도각 마스크보다 높은 위성을 모두 담는다. `output.res_csv`를 켜면 함께 저장된다 |
| `_meta.json` | JSON | 실제로 쓴 설정 전체, 입력 파일·수신기·안테나, 기준 좌표와 출처, 요약 통계, 실행 시간 |
| `.pos` | RTKLIB 호환 (선택) | RTKPLOT으로 보거나 RTKLIB 결과와 나란히 볼 때 |

`_sol.csv`의 주요 열:
- **시각:** `time_gpst`(ISO 8601, GPST), `week`, `tow_s`
- **상태:** `stat`, `valid`, `q`(RTKLIB 품질: 5 = single, 4 = DGPS, 0 = 무효), `ns`
  - 유효: `ok`, `init`
  - 해 없음(무효)과 이유: `lack`(위성 < 4), `diverge`(LSQ 미수렴), `no_base`(기준국 관측 없음), `chi2`·`gdop`(LSQ 검사), `nis`(EKF NIS 검사), `gate_fail`(EKF 게이팅), `init_*`(EKF 초기화 실패)
  - `main_run`은 해 없음 epoch 수를 이유별로 출력하고, `_meta.json`의 `summary.n_invalid`, `invalid_counts`에도 남긴다([invalid_summary.m](../src/analysis/invalid_summary.m)). 신호 충분성 판단 결과는 `summary.signal`에 남는다.
- **위치:** `x_m`, `y_m`, `z_m`, `lat_deg`, `lon_deg`, `h_m`
- **속도·시계:** `vx_mps` 등(EKF-PV만), `clk_m`, `sd_clk_m`
- **공분산:** `c_ee_m2`, `c_nn_m2`, `c_uu_m2`, `c_en_m2`, `c_eu_m2`, `c_nu_m2`
  - 해 위치 기준 ENU 공분산 원값이다. 회전행렬이 직교이므로 `Pxyz = Rᵀ Penu R`로 정확히 복원된다.
  - RTKLIB은 "부호 붙인 제곱근"(`sdne`)으로 저장하지만, 여기서는 원값을 저장해 변환 없이 읽는다.
- **품질 지표:** `gdop`~`vdop`, `ssr`, `dof`(LSQ), `nis`, `nis_dof`, `nrej`, `reinit`(EKF), `iter`
- **RTK만:** `ratio`, `n_ar`(고정 대상 미지정수 수), `n_fixed`(고정한 수), `n_reset`(재시작한 수), `fix_rejected`(고정 후 잔차 검사로 거부), `iono_est`(전리층 상태 추정)

결측은 `NaN`으로 쓴다. MATLAB `read_sol_csv`와 Python `pandas.read_csv`가 그대로 읽는다.

기본 형식을 RTKLIB .pos가 아니라 CSV + JSON으로 정한 이유:
- .pos에는 시계, 속도, DOP, NIS, 게이팅 수, 위성별 잔차가 들어갈 자리가 없다.
- .pos에는 실행 조건이 기계가 읽을 수 있는 형태로 남지 않는다.
- .pos는 RTKLIB 도구와 맞출 때만 선택 출력으로 쓴다.

---

## 6. 분석 그림 ([run_analysis.m](../src/analysis/run_analysis.m))

`run_analysis`는 저장된 CSV를 읽어 그림만 다시 그린다. 측위는 다시 돌리지 않는다. 여러 날의 결과면 가로축을 마지막 날까지 그린다.

| 파일 (`results/figures/`) | 내용 | 보는 법 |
|---|---|---|
| `sejn_enu_timeseries.png` | E/N/U 오차, 사용 위성 수(N_sat), DOP(PDOP·HDOP·VDOP) 시계열 | 수 시간 주기의 느린 오차 = 시간상관 Bias |
| `sejn_error_hist.png` | 성분별 분포 (확률밀도) + 평균/RMS/95% | 평균이 0에서 떨어짐 = Bias |
| `sejn_horiz_scatter.png` | 수평 산점도, 실선 = 추정 공분산 95% 타원(평균 P), 점선 = 실제 오차 95% 타원 | 실선 ≫ 점선이면 과대평가, 실선 ≪ 점선이면 과신 |
| `sejn_consistency.png` | NEES, NIS/m(LSQ는 vᵀWv/(m−4)), χ² 95% 경계(점선), 1시간 이동평균(실선) | 모델이 맞으면 값의 95%가 경계 안 |
| `sejn_rtklib_diff.png` | LSQ − RTKLIB [mm] (공통 epoch), 누락 epoch 수 표시 | RTKLIB 결과가 있을 때만 생성. 같은 알고리즘(LSQ)만 그림 |
| `sejn_stats.csv` | 방식 × 성분(E, N, U, 수평, 3D) 통계 | 평균, 표준편차, RMS, 95%(\|e\|의 95 백분위수), 최대 |

**오차타원:** `eᵀP⁻¹e ≤ χ²(0.95, 2) = 5.99`. 1차원 95%(1.96σ)를 두 축에 따로 쓰면 2차원 확률은 약 90%밖에 되지 않는다.

**RTKLIB 비교** ([compare_rtklib.m](../src/analysis/compare_rtklib.m)):
- `week·604800 + tow`를 1 ms로 반올림한 시각으로 짝을 맞춘다.
- "RTKLIB 누락 / 내 누락 / 공통" epoch 수를 따로 보고하고, 통계는 공통 epoch로만 낸다.
- RTKLIB이 거부한 epoch를 조용히 빼면 RTKLIB이 더 좋아 보이는 선택 편향이 생기기 때문이다.

---

## 7. 검증 결과

### 7.1 합성 데이터 (모델이 완벽히 맞는 대조군)
- **데이터:** 실제 SEJN 위성 배치를 쓰고, 측정과 과정잡음을 필터 모델 그대로 생성했다.
- **목적:** 구현 오류를 걸러낸다.
- **LSQ** ([test_lsq_synthetic.m](../tests/test_lsq_synthetic.m), 288 epoch):
  - 잡음이 없으면 지구 중심에서 출발해 6~7회 반복 후 오차 1e-7 m로 수렴한다.
  - NEES 평균 3.06 (기대 3), `ΣvᵀWv/Σdof` 1.04 (기대 1)
  - ENU RMS `[2.41 3.16 7.07] m`, 공분산 예측 σ `[2.42 3.19 6.67] m`
- **EKF** ([test_ekf_synthetic.m](../tests/test_ekf_synthetic.m), Monte Carlo 25회 × 120 epoch):
  - pv + allan: 전체 상태 NEES 8.03 (기대 8), 위치 NEES 3.02, NIS/m 0.98
  - static + allan: 전체 상태 NEES 5.01 (기대 5), 위치 NEES 2.90, NIS/m 1.01
  - 앙상블 평균이 epoch의 94~100%에서 χ² 95% 구간 안에 든다.
  - **검정 방식 주의:** 처음에는 실행 한 번의 시간평균으로 검정했는데 static이 탈락했다(5.61 > 상한 5.29). 추정 오차가 시간상관을 가지면 시간평균 구간 χ²(nK)/K가 실제보다 좁아지기 때문이다. 그래서 Bar-Shalom의 Monte Carlo 앙상블 검정으로 바꿨다.

### 7.2 SEJN 2026-12-01 실데이터 (기준: NGII 상시관측소 성과)

**기준 좌표:** 국토지리정보원 상시관측소 안내 페이지의 SEJN 지심좌표를 2026-12-11에 조회했다.
- 값: `[-3110081.5330, 4082094.0980, 3775023.5950] m`. 설정 키는 `data.ref_xyz`와 `data.ref_label`이다.
- 페이지의 경위도좌표(36-31-19.96820, 127-18-11.48360, 181.1960 m)와 1.6 mm 이내로 맞아서, 옮겨 적은 값에 오타가 없음을 확인했다.
- RINEX 헤더 근사좌표와의 차이는 ENU `[1.5, 0.8, 0.3] mm`이다. 헤더에 이미 성과 좌표가 들어 있었던 것이고, 아래 통계는 헤더 기준일 때와 mm 단위까지 같다.
- **좌표계 시점 확인 필요:**
  - 국내 성과는 보통 KGD2002(ITRF2000, 기준 시점 2002.0)이다. 이 경우 2026년 방송궤도(WGS84 ≈ ITRF 현재 시점)와 비교하면 약 25년의 판 이동이 수평 Bias로 남는다. 한반도는 연 약 3 cm 동쪽으로 이동하므로 약 0.7 m다.
  - 실제로 수평 평균 오차는 E +0.64, N +0.22 m인데, 동쪽 성분은 이 크기와 비슷하다. 다만 SPP Bias(대기 잔차 등)와 섞여 있어서 이것만으로는 단정할 수 없다.
  - 같은 주의 IGS SINEX 좌표(현재 시점 ITRF2020)와 비교하면 판별할 수 있다.
- **수직 Bias −2.65 m는 기준 좌표 탓이 아니다.** 좌표계 시점 차이로 생기는 수직 성분은 cm 수준이고, 헤더 좌표와 성과 좌표도 같다. 따라서 수직 Bias는 SPP 자체의 Bias이다. 후보는 Klobuchar 잔여 전리층, 대류권 모델, P1-C1 Bias, 그리고 수직 오차와 시계 추정의 상관이다.

| 방식 | 가용률 | 수평 RMS | 수평 95% | U 평균 | U 표준편차 | U RMS | 위치 NEES | NIS/m 또는 vᵀWv/dof |
|---|---|---|---|---|---|---|---|---|
| LSQ | 100% | 1.00 | 1.67 | −2.65 | 1.83 | 3.22 | 0.40 | 0.021 |
| EKF (pv, white) | 100% | 0.99 | 1.68 | −2.65 | 1.82 | 3.21 | 0.43 | 0.011 |
| EKF (static, allan) | 100% | 0.88 | 1.21 | −3.06 | 0.58 | 3.12 | 457 | 0.030 |

- **위성·DOP:** 사용 위성 평균 8.1개(6~11), HDOP 1.13, VDOP 1.91이다. χ² 거부와 GDOP 거부는 0건이다.
- **수신기 시계:** c·dtr은 −8.4 ~ +1.0 m 범위에서 천천히 변하고, epoch 간 변화는 최대 2.6 m다. NetR9의 시계 조정 때문이다.
- **수직 Bias −2.65 m:** 헤더 근사좌표의 오차인지 대기 모델 잔차인지는 정밀 좌표가 있어야 가릴 수 있다(9단계).

**해석**
1. **EKF(pv, q = 0.01) ≈ LSQ:** 이동체용 과정잡음이라 정지국에서는 사전 정보가 거의 쓰이지 않는다.
2. **static EKF는 매끄럽지만 과신한다.**
   - 수직 표준편차가 1.83에서 0.58 m로 줄었다.
   - 그러나 추정 σ는 0.24 m인데 실제 오차는 약 3 m여서, NEES가 457이다.
3. **R은 과대, 시간상관은 과소로 모델링되어 있다.**
   - NIS가 0.01~0.03이므로 R(RTKLIB 분산)이 실제 epoch별 잡음보다 30~100배 크다.
   - 동시에 측정 오차를 백색잡음으로 보기 때문에, 시간평균으로 줄지 않는 Bias를 static 필터가 줄어든다고 믿는다.
   - 원인: URA와 Klobuchar 오차는 실제로는 위성별로 천천히 변하는 Bias이다.
4. **개선 방향:**
   - Bias를 1차 Gauss–Markov 상태로 추정한다.
   - R을 실제 잡음 수준으로 낮추고 위성별 Bias를 따로 모델링한다.
   - RTK(차분)나 PPP(정밀 보정)로 Bias 자체를 제거한다.

### 7.3 RTKLIB 2.4.3 b34 단독측위와 비교 ([test_rtklib_sejn.m](../tests/test_rtklib_sejn.m))

**조건:** 같은 obs(.rnx 캐시)와 v3 BRDC 파일을 쓰고, `write_rtklib_conf`로 같은 cfg에서 만든 설정 파일을 쓴다.

| 항목 | 결과 |
|---|---|
| epoch | 공통 2880, RTKLIB 누락 0, 내 누락 0 (두 프로그램 모두 χ²·GDOP 거부 없음) |
| 사용 위성 수 | 100% epoch에서 같음 |
| 위치 차이 (LSQ − RTKLIB) | 3D RMS 0.02 mm, 최대 0.10 mm. RTKLIB .pos 출력이 0.1 mm 단위로 반올림된 수준 |
| 위치 공분산 σ 비 | 1.00000 (가중 모델 `varerr` 그대로 재현) |

**처음 비교에서 발견해 고친 차이:** 궤도력 선택 규칙. 1차 비교에서는 99%의 epoch가 0.1 mm 이내였지만, 정각 epoch 12개만 최대 0.44 m 달랐다. 원인은 두 가지였다.
1. **선택 기준 시각:** RTKLIB `satposs`는 수신 epoch 시각(`teph`)으로 궤도력을 고른다. 제 코드는 송신 시각(약 0.07 s 전)으로 골랐다.
2. **동점 처리:** 정각에는 toe가 1시간 전·후인 두 궤도력이 같은 거리(3600 s)에 있다. RTKLIB `seleph`는 (ttr, toe) 순으로 정렬한 목록에서 `t <= tmin` 조건으로 나중에 전송된 궤도력을 남긴다.

두 규칙을 RTKLIB과 같게 맞춘 뒤([select_eph.m](../src/orbit/select_eph.m), [sat_posclk.m](../src/orbit/sat_posclk.m)) 차이가 0.1 mm 이하로 줄었다.
- 교훈: 이웃 궤도력 사이의 위치 차이(0.3~2.8 m)는 방송궤도의 정확도 한계이다. 궤도력을 어떤 규칙으로 고르느냐가 해에 수십 cm 차이를 만든다.

**EKF와 RTKLIB의 차이:** EKF − RTKLIB 차이는 구현 차이가 아니라 필터 효과다. EKF(pv, white)는 수 cm, static은 수 m 수준이다. 그래서 차이 그림(`sejn_rtklib_diff.png`)에는 같은 알고리즘인 LSQ만 그린다.

### 7.4 기준선 정의와 다관측소 검증 (`test_multistation`)

**기준선 = RTKLIB 2.4.3 단독측위 구현 수준** (2026-12-11 결정)
- 모델:
  - GPS L1 C/A, 방송궤도
  - Klobuchar 전리층, Saastamoinen 대류권
  - 고도각 15°
  - RTKLIB `varerr` 가중 (a = b = 0.003, eratio 100)
- 추정기:
  - LSQ (= RTKLIB `pntpos`)
  - EKF: pv + white 시계 기본, static은 비교용. R은 위와 같다.
- 위성별 Bias 상태(7.5)는 기준선에 넣지 않는다.

**데이터:** 같은 날(2026-12-01)의 국토지리정보원 상시관측소 3곳을 처리했다.
- 방송궤도력은 세 곳 모두 같은 IGS BRDC 파일을 쓴다. Klobuchar 계수는 관측소 항법 파일과 반올림 수준까지 같다.
- 기준 좌표는 NGII 성과(2026-12-11 조회)이고, 세 곳 모두 RINEX 헤더 근사좌표와 같다.

| 관측소 | 수신기 (RINEX 헤더) | RINEX | 위도 | 안테나 높이 | RTKLIB 대비 3D 최대 차이 | σ 비 |
|---|---|---|---|---|---|---|
| SEJN 세종 | NetR9 | 3.04 (CRINEX) | 36.52° | 0 | 0.10 mm | 1.00000 |
| SUWN 수원 | NetR9 | 2.11 | 37.28° | 0 | 0.14 mm | 1.00000 |
| CHWN 창원 | Alloy (안내 페이지는 NetR8) | 2.11 | 35.24° | 0.047 m | 0.10 mm | 1.00000 |

- 세 곳 모두 2880 epoch 전부가 RTKLIB과 짝지어졌다 (누락 0). **RINEX 버전과 관측소가 달라도 구현이 일치한다.**
- 안테나 오프셋은 이 프로그램과 RTKLIB 단독측위 모두 적용하지 않는다. 그래서 해는 안테나 기준점(ARP)이고, CHWN은 마커보다 4.7 cm 위가 정상이다 (SPP 수준에서 무시 가능).

**기준 좌표 대비 LSQ 오차 [m]** (EKF pv white도 U 평균과 RMS가 같다)

| 관측소 | E 평균 | N 평균 | U 평균 | U 중앙값 | U std | U RMS | H RMS | H 95% | U<0 | 30분 블록 음수 |
|---|---|---|---|---|---|---|---|---|---|---|
| SEJN | +0.64 | +0.22 | −2.65 | −2.11 | 1.83 | 3.22 | 1.00 | 1.67 | 98.2% | 48/48 |
| SUWN | +0.65 | +0.19 | −2.57 | −2.11 | 1.84 | 3.16 | 1.01 | 1.69 | 96.8% | 48/48 |
| CHWN | +0.75 | +0.17 | −2.19 | −1.71 | 1.78 | 2.82 | 1.04 | 1.70 | 94.6% | 48/48 |

**높이 Bias는 SEJN만의 특징이 아니다.**
- 세 관측소 모두 같은 크기로 나타난다 (−2.2 ~ −2.7 m).
- 시간대 모양도 같다. GPST 04~09시(한국 시각 13~18시)에 가장 크다 (−3.7 ~ −6.3 m). 시간대별 평균의 관측소 간 상관은 0.97~1.00이다.
- 같은 날, 같은 방송궤도·모델에서 공통으로 생기는 오차로 보인다. RTKLIB도 같은 값을 낸다.
- 원인은 아직 확인하지 않았다 (11절: 미해결).
- 수평 평균(E +0.64 ~ +0.75 m)도 세 곳이 비슷하다. 성과 좌표 시점(판 이동)과 관련 있는지는 미확인이다 (7.2).

### 7.5 EKF 확장 실험: 위성별 의사거리 Bias 상태 (FOGM, 기준선 아님)

**문제:** 궤도·시계 오차, 잔여 전리층, 대류권, P1-C1 Bias는 매 epoch 독립인 잡음이 아니라 수십 분 동안 이어지는 Bias이다. 그런데 기존 R에는 이 성분이 백색잡음으로 들어 있다. 그 결과:
- LSQ와 pv EKF는 σ가 실제 오차보다 4배쯤 크다 (NEES 0.4).
- static EKF는 시간평균으로 오차가 줄어든다고 오판한다 (NEES 457).

**1) 데이터로 오차 구조 식별** ([identify_code_errors.m](../src/analysis/identify_code_errors.m), `test_noise_id`)
- 백색잡음: 코드-반송파 차(CMC)의 30 s 차분에서 구했다.
  - σ_w = 0.11 m(천정) ~ 0.33 m(17°).
  - 모델 맞춤 σ_w² = a² + b²/sin²el, a = 0.092 m, b = 0.103 m.
  - RTKLIB 잡음 모델(0.43~0.62 m)보다 작다.
- 위성별 Bias: 기준 좌표 사전잔차에서 epoch마다 위성 공통 성분(중앙값)을 뺀 값으로 구했다.
  - 크기: RMS 0.7~1.6 m. 모델 Bias 분산(URA² + σ²_ion + σ²_trop + cbias²)의 0.22~0.36배다. 그래서 `scale = 0.3`을 쓴다.
  - 시간상관: 38개 위성 호의 자기상관이 5분 0.73, 30분 0.34, 60분 0.05였다. 1/e 시정수 τ ≈ 28분이므로 `tau_s = 1800`을 쓴다.

**2) 모델** ([process_model.m](../src/estimators/process_model.m), [meas_model_spp.m](../src/modes/meas_model_spp.m), [sat_bias_var.m](../src/estimators/sat_bias_var.m))
- 상태에 GPS 32개 위성의 Bias b_s를 추가한다 (`ekf.sat_bias.enable`). pv는 40개, static은 37개 상태가 된다.
- 과정 모델은 1차 Gauss–Markov다.
  - b_{k+1} = φ·b_k + w, φ = e^{−dt/τ}, Var(w) = σ_b²(1−φ²).
  - σ_b² = scale² × (모델 Bias 분산)이다. 위성·고도각마다 다르다.
- 측정 모델은 P = h(x) + b_s + ε다. 이에 따라 H에 Bias 열(값 1)을 추가하고, R은 백색 성분 a_w² + b_w²/sin²el만 남긴다.
- 보이지 않는 위성도 상태를 유지하고 FOGM 전파만 한다. 그러면 평균은 0으로, 분산은 σ_b²로 저절로 돌아가므로 상태를 추가·삭제하는 로직이 필요 없다.

**3) 합성 검증** (`test_ekf_bias_synthetic`, SEJN 위성 배치, 20회 × 240 epoch)
- 모델이 일치하는 필터 A: 위치 NEES 2.69, 경계 안 epoch 100%, NIS/m 1.003.
- 같은 크기의 Bias를 R에 백색잡음으로 넣은 필터 B:
  - NEES 111. 마지막 30분은 149다.
  - 필터 σ_3D는 0.15 m까지 줄어드는데 실제 오차는 1.45 m다.
- 실데이터 static에서 본 과신이 같은 원인으로 재현된다.

**4) SEJN 실데이터** (`test_spp_ekf_bias_sejn`, 기준 NGII 성과)

| 방식 | H RMS | U RMS | U std | σH | σU | NEES | NEES* | NIS/m | 타원 안 |
|---|---|---|---|---|---|---|---|---|---|
| LSQ | 1.00 | 3.22 | 1.83 | 3.88 | 6.41 | 0.40 | 0.17 | 0.021 | 100% |
| EKF pv white | 0.99 | 3.21 | 1.82 | 3.78 | 6.03 | 0.43 | 0.18 | 0.011 | 100% |
| EKF static | 0.88 | 3.12 | 0.58 | 0.14 | 0.24 | 457 | 30.8 | 0.030 | 0.6% |
| **EKF pv + Bias** | 0.99 | 3.18 | 1.79 | 1.12 | 1.81 | **4.82** | **2.02** | 0.303 | 99.5% |
| **EKF static + Bias** | 0.94 | 3.06 | 0.47 | 0.31 | 0.46 | 87 | **4.49** | 0.533 | 2.5% |

NEES*는 하루 평균 오차를 뺀 NEES다. 변동 성분만 본 값이고 기대값은 3이다.

**해석**
- **pv + Bias:** σ가 실제 오차 크기에 맞게 약 3배 줄었다 (NEES 0.43 → 4.8). 정확도는 그대로다. 측위 정확도가 아니라 "필터가 자기 오차를 아는 정도"가 개선됐다.
- **static + Bias:**
  - 변동 성분은 맞게 안다. U std 0.47 m와 σU 0.46 m가 거의 같고, NEES*는 4.5다.
  - 남은 NEES 87은 하루 동안 일정한 평균 오차 ENU [+0.79, +0.39, −3.03] m 때문이다.
  - 위성별 Bias는 서로 독립이어서 위성 수만큼 평균되어 줄어든다. 그래서 **모든 위성에 공통이고 고도각에 따라 달라지는 체계 오차**(예: 천정 방향 전리층·대류권 모델 잔차)는 이 모델로 표현할 수 없다. 이 성분은 수직 위치와 시계로 들어간다.
- **다음 단계 후보:**
  - 공통 천정 잔차 상태를 추가한다 (전리층 경사계수나 대류권 매핑함수를 곱해 적용).
  - 또는 GIM, SP3, DCB로 체계 오차 자체를 줄인다. 수평 평균 +0.8 m는 성과 좌표 시점(판 이동)과도 관련 있을 수 있다 (7.2절).

### 7.6 DGNSS: 코드 기반 차분 측위 (`mode = "dgnss"`, 2026-12-12)

**모델** ([meas_model_dgnss.m](../src/modes/meas_model_dgnss.m))
- 기준국 b(좌표를 안다), 이동국 r, 위성 s의 단일차분(수신기 간): `SD^s = P_r^s − P_b^s`
  = (ρ_r − ρ_b) + c(dtr_r − dtr_b) + ΔI + ΔT + Δε.
  - 위성 시계·궤도 오차·TGD·위성 코드 Bias는 양쪽에 같으므로 소거된다.
  - 전리층·대류권은 기선이 짧을수록 많이 소거된다.
- 상태는 SPP와 같은 `[위치, 시계]`다. 시계가 "수신기 간 상대 시계"가 될 뿐이므로 LSQ와 EKF를 그대로 쓴다.
- 분산은 `σ²_SD = 2·eratio²(a² + b²/sin²el_r)`이다(RTKLIB `varerr`와 같고, 2는 두 수신기의 잡음).
- 보정은 RTKLIB DGPS와 같다.
  - 전리층: 없음.
  - 대류권: 건조 천정지연(Saastamoinen, 습도 0) × Niell 매핑([trop_nmf.m](../src/models/trop_nmf.m))을 양쪽에 각각 적용.
  - L1 위상이 양쪽에 있는 위성만 쓴다(RTKLIB `validobs`).
  - 고도각 마스크는 양쪽에 적용한다.
- **RTKLIB 이중차분(DD)과의 관계:** 단일차분 + 상대 시계 상태 + 대각 R의 최소제곱해는 DD + `D R Dᵀ` 공분산의 해와 수학적으로 같다. 시계를 추정해 없애는 것과 차분으로 없애는 것은 같기 때문이다.
- 설정: `data.base_obs`, `data.base_xyz`(기준국 성과), `dgnss {max_age_s, iono, iono_auto_km, trop, require_phase, err_bl}`, `lsq.validate`(χ²·GDOP 검사, RTKLIB DGPS처럼 false).
- **전리층 자동 보정 (`dgnss.iono = "auto"`, 기본값):**
  - 단일 주파수에서 기선장이 `dgnss.iono_auto_km`(기본 20 km, 중기선 이상) 이상이면 Klobuchar를 기준국과 이동국에 각각 적용한다. 미만이면 적용하지 않는다.
  - 기선장은 현재 추정 위치와 기준국 좌표로 계산하고, 참값은 쓰지 않는다.
  - 근거: 차분 후 남는 전리층 `ΔI ≈ M_I·∇VTEC·b + VTEC·M_I'(el)·(b/R)cos(az − az_b)`는 기선장 b에 비례한다. 단기선에서는 코드 잡음보다 훨씬 작다.
  - 20 km는 관례적인 단기선/중기선 경계다. 우리 데이터에서 개선이 확인된 것은 190 km뿐이고, 35~87 km는 중립이었다(아래 실험).
  - `"none"`(RTKLIB DGPS와 같음, RTKLIB 비교 테스트에서 사용)과 `"klobuchar"`(항상 적용)도 선택할 수 있다.

**검증 (`test_dgnss_basic`, `test_dgnss_rtklib`)**
- **제로 기선** (SEJN 파일을 기준국과 이동국에 함께 넣음): 2880/2880 epoch에서 해 = 기준국 좌표 (최대 2.5e-8 m), 상대 시계 = 0.
- **RTKLIB 2.4.3 DGPS와 비교:**
  - 그대로 비교하면 3D RMS가 15~24 mm, 최대 0.31 m다. 원인 두 가지를 확인했다.
    1. RTKLIB은 동역학 off일 때 매 epoch 이동국 SPP 해를 분산 30² m²의 사전정보로 쓴다. 그래서 RTKLIB 해 ≈ `x_dg + P(P + 900 I)⁻¹(x_spp − x_dg)`이고, 기하가 나쁜 epoch에서 수십 cm 끌려간다. 이 식을 반영하면 3D RMS는 1.9~2.3 mm, 최대는 5~10 mm다.
    2. RTKLIB은 1회 갱신이라 대류권을 SPP 위치(높이 약 −2.6 m)에서 계산한다. 그래서 남는 U 차이가 (SPP U − DGNSS U)에 비례한다(상관 0.97). 이를 회귀로 빼면 0.35 mm가 남는다.
  - 내 구현은 사전정보 없는 순수 LSQ로 두었다. SPP 해의 오차가 DGNSS 해에 섞이지 않게 하기 위해서다.
  - RTKLIB은 이동국 SPP가 χ² 검사에 실패한 epoch(SEJN→CNJU 22개)를 건너뛴다. 그 epoch에서 내 해의 |U| 중앙값은 17 m다(CNJU 저고도 G07 다중경로). 이 해들은 이상치다.
- **정확도** (기준 = 이동국 NGII 성과, RTKLIB과 공통 epoch):

| 기준국→이동국 | 기선 | U 평균 | H RMS | U RMS | \|U\| 50% | \|U\| 95% |
|---|---|---|---|---|---|---|
| SEJN→CNJU | 18.3 km | +0.16 | 0.49 | 1.19 | 0.53 | 1.80 |
| SUWN→ANSG | 34.7 km | −0.03 | 0.43 | 0.75 | 0.48 | 1.46 |
| CHWN→PUSN | 34.8 km | −0.18 | 0.41 | 0.82 | 0.55 | 1.61 |
| SEJN→ANSG | 54.5 km | −0.02 | 0.42 | 0.70 | 0.45 | 1.38 |
| SEJN→SUWN | 86.5 km | +0.01 | 0.38 | 0.62 | 0.40 | 1.22 |
| SEJN→CHWN | 190.0 km | +0.40 | 0.45 | 0.88 | 0.60 | 1.68 |

- **이상치 epoch를 뺀 통계** (χ² 검정 α = 0.001, 참값 미사용, `vᵀWv > χ²(0.999, m−4)`):
  - 제외되는 epoch는 SEJN→CNJU 20개(0.7%)뿐이고, 나머지 5개 기선은 0개다.
  - RTKLIB이 건너뛴 22개 epoch 중 17개가 χ²에도 걸린다.
  - SEJN→CNJU U RMS: 전체 2.17 m → χ² 통과 0.88 m (|U| 최대 46.0 → 6.3 m). RTKLIB과 공통인 epoch는 1.19 m(최대 34.8 m)다. RTKLIB은 SPP가 통과하면 DGPS 해를 검사하지 않으므로, 이상치 epoch 일부가 남는다.
  - 중앙값과 95% 값은 세 집합 모두 같다(0.53 / 1.74~1.80 m). 이상치는 RMS와 최대값만 바꾼다.
  - **기본값 (2026-12-12):** DGNSS 설정 파일은 `lsq.validate = true`로 χ² 검사와 GDOP 검사를 켠다. 걸린 epoch는 `stat = 'chi2'` 또는 `'gdop'`이고 무효로 표시한다. RTKLIB 비교(`test_dgnss_rtklib`)에서만 끈다.
- **RTKLIB 2.4.3의 이상치 처리** (소스 `pntpos.c`, `rtkpos.c`, `options.c` 확인, 2026-12-12):
  - **SPP `valsol`:** `nv > nx`일 때 `vv = Σ(v/σ)² > chisqr[nv − nx − 1]`이면 실패한다. 이어서 GDOP가 `pos2-rejgdop`(maxgdop)을 넘으면 실패한다. epoch 단위 검사라 어느 위성이 문제인지는 찾지 않는다. `chisqr[]` 표(α = 0.001)와 maxgdop 기본값 30은 `rtkcmn.c`에 있으며, 이번에 다시 확인하지는 않았다(SPP 비교에서 이 값으로 0.1 mm 일치).
  - **SPP RAIM FDE (`pos1-posopt5`, 기본 off):** `estpos`가 실패하고 위성이 6개 이상일 때만 동작한다.
    - 위성을 한 개씩 빼고(leave-one-out) 다시 푼다. 한 번에 한 위성만 뺄 수 있다.
    - 남은 위성이 5개 이상이고 `valsol`을 통과하는 후보 중 사후 잔차 RMS가 가장 작은 해(100 m 이하)를 채택한다.
  - **SPP `estpos`·`rescode`:** 잔차 크기로 위성을 빼는 장치는 없다. 고도각 마스크와 SNR 마스크는 반복 2회째부터 적용한다. 초기값은 `sol->rr`(직전 해)이고, `MAXITR = 10`, 수렴 조건은 `‖dx‖ < 1e-4`다. `valsol`에 실패한 해도 `sol->rr`에 남아 다음 epoch의 초기값이 된다(우리는 통과한 해만 초기값으로 씀. 최종 해에는 영향 없음).
  - **DGPS·RTK (`rtkpos.c`):**
    - 갱신 전 위성별 혁신 `|v| > pos2-rejionno`(maxinno, 30 m)이면 그 위성을 뺀다.
    - 갱신 후 `valpos`는 4σ를 넘는 잔차를 경고만 하고 해는 버리지 않는다.
    - DGPS 해 자체에 대한 χ² 검사는 없다. 동역학 off에서는 이동국 SPP가 실패하면 그 epoch를 건너뛰는 것이 사실상 유일한 epoch 검사다.
- **DGNSS EKF** (`test_dgnss_ekf`, 2026-12-12):
  - 상대 시계는 white 모델이다. 매 epoch 재추정하므로 RTKLIB 이중차분과 같은 정보 구조가 된다.
  - **EKF pv (q = 0.01 m²/s³):** 30초 예측의 위치 분산이 `q·dt³/3 = 90 m²`라 사전정보가 매우 약하다. 그래서 6개 기선 모두 LSQ와 cm 단위로 같다. NIS/m(≈0.09)이 LSQ의 vᵀWv/(m−4)(≈0.2)의 약 절반인 것은 자유도 정의 차이(m 대 m−4) 때문이다.
  - **처음 문제:** EKF에는 epoch 단위 이상치 검사가 없어서, SEJN→CNJU에서 46 m급 해가 그대로 나왔다. 위성별 게이팅(5σ)은 S = HPH' + R이 커서 한 번도 동작하지 않았다.
  - **해결 — epoch NIS 검사** (`ekf.nis_check`, 기본 true):
    - `ε = νᵀS⁻¹ν > χ²(1 − nis_alpha, m)`이면 그 epoch는 갱신하지 않고 예측값만 유지한 채 무효(`stat = 'nis'`)로 둔다.
    - 연속 `nis_max_fail`(3)회 실패하면 다음 epoch에 LSQ로 재초기화한다. 이중 주파수 작업(7.6.1)에서 공백 판단을 "마지막 측정 갱신 이후 경과 시간"으로 바꿨으므로, 30 s 간격에서는 갱신 없는 epoch가 2개 이어지면(60 s 초과) 먼저 재초기화된다.
    - 적용 후 SEJN→CNJU EKF pv는 무효 13 + 재초기화 검사 실패를 합쳐 가용 99.3%(LSQ와 같음), U RMS 0.87 m, 높이 오차 5 m 초과 epoch 2개(최대 6.3 m)다.
    - SPP EKF 결과는 바뀌지 않았다(R이 보수적이라 걸린 epoch 없음).
  - **EKF static:** U 표준편차가 0.24 m(18 km)와 0.11 m(190 km)로 평활된다. 그러나 NEES가 8과 91이라 과신한다. 남는 오차가 상관된 다중경로와 Bias(190 km U +0.36 m)이기 때문이다(SPP static과 같은 현상, 7.5).
- **대류권·전리층 보정 on/off 실험** (2026-12-12, 스크립트 실행 결과이며 아직 테스트로 만들지 않음. 기본 해의 χ² 통과 epoch 기준):
  - **이론:** 차분 후 남는 지연은 두 항이다. (가) 천정 지연 차이 `M·ΔZ`는 높이 오차로 간다. (나) 고도각 차이 항 `Z·M'(el)·Δel`, `Δel ≈ (b/R)cos(az − az_b)`는 기선 방향 축척 오차로 간다.
  - **(A) 대류권 보정을 끄면:**
    - ΔU = −0.67 mm/m × Δh (상관 −0.92). ΔZHD = −0.27 mm/m × Δh의 2.5배다. 낮은 이동국이 높게 나온다.
    - 기선 방향으로 +1.31~1.40 mm/km 늘어난다(6개 기선 모두). 직교 방향은 0이다.
    - 차분 후 ΔT는 190 km에서 RMS 0.22 m, 최대 0.94 m다(이론 추정 약 1.0 m).
  - **(B) 전리층(Klobuchar)을 켜면:**
    - 기선 방향으로 약 −0.9 mm/km 줄어든다.
    - 190 km에서는 기본 해의 기선 방향 Bias +0.18 m가 0.00 m가 되고, U는 +0.40 → +0.33 m, U RMS는 0.88 → 0.84 m다.
    - 짧은 기선에서는 변화가 수 cm이고, 좋아지지 않는다.
  - **(C) 대류권 모델 비교** (2026-12-24, GPS C1C, 네 설정 모두 유효한 2880 epoch. 스크립트 실행 결과). `nmf_hydro`(기본)와 `saastamoinen`(습도 0.7)의 위치 차이는 3D RMS 1~3 cm로, 코드 잡음에 비해 무시할 수 있다. 습도를 0으로 두면 1 cm 안으로 줄어 차이의 대부분은 습윤 성분이다.

    | 기선 | `nmf_hydro` 수평 / 높이 RMS | `saastamoinen` | `none` | 두 모델의 차이 (습도 0일 때) |
    |---|---|---|---|---|
    | SEJN→CNJU 18.3 km | 0.436 / 0.872 m | 0.436 / 0.870 m | 0.437 / 0.880 m | 1.1 (0.1) cm |
    | CHWN→PUSN 34.8 km | 0.420 / 0.827 m | 0.421 / 0.825 m | 0.410 / 0.838 m | 1.1 (0.2) cm |
    | SEJN→CHWN 190.0 km | 0.410 / 0.841 m | 0.411 / 0.834 m | 0.493 / 0.918 m | 2.9 (0.9) cm |
  - **해석:** 기본 설정의 190 km 기선 방향 Bias는 보정하지 않은 전리층의 기하 항일 가능성이 크다(정황 일치, 원인 확정은 아님). U +0.33 m는 남는다.
- **해석:**
  - SPP의 공통 높이 Bias(−2.2 ~ −2.7 m, 7.4)는 기선 87 km까지 평균 ±0.2 m 이내로 소거된다. 190 km에서는 +0.40 m가 남는다.
  - Bias가 차분으로 사라진다는 것은 그 원인이 공간적으로 넓게 상관된 오차라는 뜻이다(방송 전리층 모델 오차, 궤도·시계 등). 다만 원인을 특정한 것은 아니며, 높이 Bias 문제는 여전히 미해결로 둔다(11절).
  - 수평 평균 +0.6 m Bias(SPP)도 사라진다. 성과 좌표의 시점 차이가 원인이었다면 두 관측소에 공통이라 소거되었을 수 있다.
  - 남는 오차는 기선 길이보다 코드 잡음·다중경로가 지배한다. 단일차분 잡음은 두 수신기 잡음의 합이라 SPP보다 √2배 크다. 그래서 짧은 기선이 더 정확하지는 않다. SEJN→CNJU가 가장 나쁜 것은 CNJU 저고도 다중경로 때문이다(CNJU 17.5° 구간의 위성별 Bias σ_b가 5.0 m, SEJN은 1.6 m).

#### 7.6.1 주파수 선택과 이중 주파수 DGNSS (`test_dgnss_dual`, 2026-12-12)
- **설정:** `signals.G`로 코드를, `freq_mode`로 단일/이중을 고른다([signal_plan.m](../src/common/signal_plan.m)).
  - 단일: 고른 코드 하나(L1, L2, L5). 전리층 보정을 켜면 Klobuchar(L1) × (f_L1/f)².
  - 이중: 무전리층 조합 `P_IF = (f1²P1 − f2²P2)/(f1² − f2²)`. L1/L2 계수 [2.546, −1.546], 잡음 증폭 √Σcoef² = 2.98. L1/L5 계수 [2.261, −1.261], 증폭 2.59.
  - 전리층 1차 항이 소거되므로 `dgnss.iono`(자동 판정 포함)는 쓰지 않는다.
- **Bias:** 위성 쪽 주파수별 Bias(TGD 등)는 기준국-이동국 차분으로 소거된다. 수신기 쪽 Bias는 모든 위성에 공통이어야 상대 시계에 흡수되므로, 주파수마다 코드 하나를 고정하고 위성마다 L2W/L2C를 섞지 않는다.
- **분산:** RTKLIB `varerr`와 같이 단일 주파수 분산 × `if_var_factor`(3).
  - 실측 vᵀWv/(m−4)가 단일 0.14~0.21에서 이중 0.42~0.67로 약 3.1배 커진다. 3배를 이미 곱했으므로 실제 분산 증폭은 약 9.4배다. 이론값 Σcoef² = 8.9(주파수별 잡음이 같을 때)와 맞는다.
- **신호 충분성 판단** ([signal_avail.m](../src/engine/signal_avail.m), [check_signal_header.m](../src/engine/check_signal_header.m)):
  1. 헤더: 요청 코드가 이동국·기준국 파일에 없으면 측위 전에 오류로 멈추고, 파일에 있는 코드 목록을 보여 준다(예: ANSG에 C5X 요청).
  2. 위상: RINEX 2.11은 L2 위상 열이 하나뿐(L2W)이라 L2C(C2X)와 짝이 맞지 않는다. 위상은 관측 유무 판단용으로만 쓰므로 같은 대역의 다른 위상으로 대신한다.
  3. 데이터: epoch마다 고도각 ≥ 마스크(기준국 위치), 궤도력 정상, 선택한 모든 주파수의 관측이 양쪽에 있는 위성 수를 센다. 위성 ≥ 4 epoch 비율(해 가능), ≥ 5 비율(이상치 검사 가능), 주파수별 신호 보유 위성과 없는 위성 목록을 보고한다. ≥ 4 비율이 `signal_check.min_frac`(0.9) 미만이면 경고하거나 멈춘다.
  - 예: SEJN→CNJU L1+L5는 L5 위성이 21개(11개 없음)라 평균 4.9개, ≥ 4개 93.6%, ≥ 5개 59.7%. 기본 기준 90%로는 "충분"이지만 이상치 검사가 어려운 epoch가 40%다.
- **해를 내지 않는 경우:** 위성 < 4이면 LSQ(`lsq.min_sats`)와 EKF(`ekf.min_sats`, 기본 4) 모두 해를 내지 않는다(`stat = 'lack'`). EKF는 예측만 이어 가고, 마지막 측정 갱신 이후 `max_gap`(60 s)이 지나면 LSQ로 재초기화한다.
  - 해 없음 epoch는 이유별로 센다. SEJN→CNJU L1+L5 LSQ: 250 epoch(위성 부족 187, GDOP 51, χ² 10, 미수렴 2). 측위 전 판단의 위성 < 4 epoch는 183개였다(이동국 고도각이 조금 달라 차이가 남).
- **정확도 (L1 vs L1+L2W IF, χ² on, 기준 = 이동국 NGII 성과, m):**

  | 기선 | km | L1 H/U RMS | IF H/U RMS | U RMS 비 | L1 U 평균 | IF U 평균 |
  |---|---|---|---|---|---|---|
  | SEJN→CNJU | 18.3 | 0.44 / 0.88 | 1.41 / 2.70 | 3.07 | +0.14 | +0.26 |
  | SUWN→ANSG | 34.7 | 0.44 / 0.75 | 1.30 / 2.20 | 2.94 | −0.04 | −0.19 |
  | CHWN→PUSN | 34.8 | 0.42 / 0.83 | 1.40 / 2.59 | 3.13 | −0.18 | −0.46 |
  | SEJN→ANSG | 54.5 | 0.41 / 0.70 | 1.21 / 2.04 | 2.93 | +0.01 | −0.10 |
  | SEJN→SUWN | 86.5 | 0.38 / 0.62 | 1.16 / 1.89 | 3.04 | +0.05 | +0.08 |
  | SEJN→CHWN | 190.0 | 0.41 / 0.84 | 1.33 / 2.59 | 3.08 | +0.33 | +0.78 |

  - 이 데이터(190 km 이하, 2026-12-01)에서는 모든 기선에서 이중 주파수가 약 3배 나쁘다. 차분 후 남는 전리층(190 km에서도 0.1~0.2 m)보다 IF 잡음 증폭이 훨씬 크기 때문이다. 단일/이중 선택을 사용자에게 맡긴 이유다. 전리층 활동이 큰 날이나 더 긴 기선에서는 결과가 달라질 수 있다(미확인).
  - 이중 주파수의 U 평균 Bias(190 km +0.78 m)는 RTKLIB도 같다(+0.775 m). 구현이 아니라 IF가 키우는 오차(주파수별 안테나 위상중심 차이, P2 다중경로 등)로 보이며 원인은 확인하지 않았다(11절).
  - L5 단일(C5X): SEJN→CNJU U RMS 1.92 m, U 평균 +0.01 m, 해 없음 222 epoch(위성 부족). 위성이 적어 L1보다 나쁘다(스크립트 확인, 테스트 아님).
- **RTKLIB 2.4.3 DGPS (`pos1-ionoopt = dual-freq`, `-GL1C -GL2W`) 비교:**
  - **RTKLIB 동작 (소스 확인):** DGPS 한 epoch는 이동국 SPP 해를 사전정보(분산 30²)로 두고 IF 이중차분으로 1회 갱신한다. 이때 `pntpos`는 측위 모드가 single이 아니면 `ionoopt`를 BRDC, `tropopt`를 SAAS로 바꾼다. 그래서 이중 주파수 설정이어도 사전정보 SPP는 L1 + Klobuchar다.
  - **재현 비교:** 같은 절차를 내 측정 모델로 재현하면(사전정보 = 내 L1 SPP), 6개 기선 모두 RTKLIB 해와 차이 중앙값 0.08~0.09 mm, 최대 0.44~0.67 mm다(위성 수가 같은 epoch).
    - 사전정보를 IF SPP로 잘못 넣으면 중앙값 24 mm가 남았다. 이중 주파수는 측정 분산이 커서 사전정보 영향이 단일 주파수보다 크다.
  - **위성 구성 차이:** RTKLIB는 P2(C2W)가 없는 위성에서 C2(L2C)를 대신 쓴다(`rinex.c decode_obsdata`: 값이 하나만 있으면 우선순위를 보지 않음). 내 쪽은 그 위성을 뺀다. 이런 epoch가 기선별 0~205개다.
  - 정확도 수준에서도 U 평균이 RTKLIB와 0.03~0.06 m 이내로 같다.

#### 7.6.2 RTKLIB DGPS와의 설계 차이: SPP 사전정보
- **차이:**

  | | 이 프로그램 (DGNSS LSQ) | RTKLIB DGPS (동역학 off) |
  |---|---|---|
  | 추정 | 가중 최소제곱, 수렴까지 반복 | 칼만 갱신 1회 (`niter = 1`) |
  | 초기값 | 첫 epoch Bancroft, 이후 직전 DGNSS 해 (출발점일 뿐, 해에 섞이지 않음) | 매 epoch 이동국 SPP 해 |
  | SPP 해의 역할 | 쓰지 않음 | 사전정보 (위치 분산 30², `rtkpos.c udpos`) |
  | 해 | 그 epoch 차분 측정만으로 결정 | `x ≈ x_DGNSS + P(P + 30²I)⁻¹(x_SPP − x_DGNSS)` |

  - RTKLIB의 사전정보 SPP는 이중 주파수 설정이어도 L1 + Klobuchar다(`pntpos`가 single 이외 모드에서 `ionoopt = BRDC`로 바꿈).
- **영향 (RTKLIB 해 − 이 프로그램 해):** 단일 주파수 3D RMS 15~24 mm(최대 0.31 m), 이중 주파수 SEJN→ANSG RMS 42 mm(최대 0.42 m). 측정 분산이 클수록(P가 클수록) SPP 쪽으로 더 끌려간다. U 평균은 SPP 높이 Bias 쪽으로 0.02~0.06 m 움직인다.
- **이 설계가 이론적으로 타당한 이유:**
  - 같은 측정만 쓰면 RTKLIB와 같다. SPP 사전정보를 넣어 RTKLIB 절차를 재현하면 0.1 mm 이내로 일치한다(7.6, 7.6.1).
  - 측정 모델과 R이 맞다면, 수렴한 가중 최소제곱 해는 그 epoch 측정만으로 얻는 최선의 선형 불편 추정이다(가우스 잡음이면 최대우도). P = (HᵀWH)⁻¹도 일관된다.
- **일부러 포기한 것:**
  - SPP 정보: SPP가 독립이고 Bias가 없다면 섞는 쪽이 조금 더 정밀하다. 그러나 실제 SPP에는 공통 높이 Bias(−2.2 ~ −2.7 m, 7.4)가 있다. 섞지 않아야 DGNSS 해가 SPP 오차에 오염되지 않고, 차분 측위 자체의 성능을 따로 볼 수 있다.
  - 시간 정보: epoch마다 독립으로 푼다. 이전 epoch 정보와 동역학은 EKF가 담당한다(SPP 사전정보보다 물리적으로 타당).
  - 잡음 모델의 한계(R이 σ 기준 약 2.2배 보수적, 다중경로의 시간 상관)는 RTKLIB와 같고 이 설계와는 무관하다.

### 7.8 위성 단위 이상치 검출·제거 FDE (`test_fde`, 2026-12-13)
- **문제:** epoch 단위 검사(LSQ χ², EKF NIS)는 위성 하나가 나빠도 epoch 전체를 버린다(SEJN→CNJU L1에서 20 epoch).
- **방법:** Baarda w-검정(data snooping) ([wtest.m](../src/estimators/wtest.m), [fde_lsq.m](../src/estimators/fde_lsq.m), [ekf_update.m](../src/estimators/ekf_update.m))
  - LSQ 사후 잔차: `Q_v = R − H P Hᵀ`, `w_i = (W v̂)_i / √(W Q_v W)_ii` (W 대각이면 `v̂_i/√(Q_v)_ii`), 리던던시 `r_i = (Q_v W)_ii`, `Σr_i = m − n`
  - EKF 사전 혁신: `w_i = (S⁻¹ν)_i / √(S⁻¹)_ii`. 기존 게이팅 `|ν_i|/√S_ii`와 달리 공통 사전 위치 오차로 생기는 혁신 사이 상관을 고려한다. 사전 정보가 약하면 LSQ와 같은 판정이 된다.
  - 판정: `max|w_i| > k = Φ⁻¹(1 − α₀/2)`(α₀ = 0.001 → 3.29)이면 그 위성을 빼고 다시 푼다. 한 번에 하나씩 빼고, 최대 `max_exclude`(2)개까지 뺀다.
  - 식별 조건은 `m − n ≥ 2`다. 리던던시가 1이면 모든 |w_i|가 같아 어느 위성인지 구별할 수 없다.
  - 최소 검출 Bias `MDB_i = σ_i √(λ₀ / r_i)`, `λ₀ = (k + Φ⁻¹(γ))² = 17.07`(γ = 0.8): 이 크기의 Bias는 80% 확률로 검출된다.
  - 측정 모델은 고치지 않는다. [exclude_model.m](../src/estimators/exclude_model.m) 래퍼가 측정 행을 빼므로 SPP, DGNSS, 단일·이중 주파수에 공통이다.
  - `raim`: RTKLIB `pntpos raim_fde`와 같다. 품질 검사에 실패하고 위성이 6개 이상일 때 위성을 하나씩 빼고, 통과한 해 중 `√(vᵀWv/m)`가 최소인 해를 고른다(LSQ만).
- **합성 데이터 (SEJN 기하, 모델과 같은 잡음, 288 epoch × 4 시행):**
  - Bias 없음: 측정당 |w| > k 비율 0.0011(기대 0.0010), epoch 오경보 0.0078(기대 0.0080)
  - Bias = MDB(12.9~48 m, 중앙값 18 m): 검출률 0.817(기대 0.80) → MDB 정의 확인
  - Bias = 3·MDB: 식별률 99.4%. 98.6% 시행에서 "Bias 위성을 알고 뺀 해"와 같다. 나머지 1.4%는 잘못 식별(w 통계량끼리 상관)하거나 오경보로 하나 더 뺀 경우다. 3D 오차 95%는 17.7 m로, 알고 뺀 해 17.2 m와 비슷하다. RMS는 이 드문 실패가 지배한다.
- **실데이터:**

  | SEJN→CNJU L1 | 유효 | 무효 | H/U RMS | 제외 위성 수 | 주로 제외 |
  |---|---|---|---|---|---|
  | LSQ none | 2860 | 20 | 0.44 / 0.88 | 0 | |
  | LSQ wtest always | 2880 | 0 | 0.44 / 0.87 | 23 | G07 17, G18 4 |
  | LSQ wtest global / raim | 2880 | 0 | 0.44 / 0.88 | 20 | G07 16, G18 4 |
  | EKF none → wtest | 2860 → 2880 | 20 → 0 | 0.43/0.87 → 0.43/0.86 | 23 | G07 17, G18 4 |

  - 빠지는 위성은 저고도다(고도각 중앙값 17°, 사용 위성 43°). 최종 해 기준 잔차는 중앙값 41 m로, CNJU 저고도 다중경로로 보인다.
  - 나머지 5개 기선: L1은 제외 0이다. L1+L2 IF는 기선당 0~2개 제외, 무효 epoch는 CHWN→PUSN 1 → 0이다. RMS 변화는 없다(±0.01 m).
  - `global`과 `raim`은 이 데이터에서 같은 위성을 뺀다. `always`는 χ²를 통과한 epoch에서도 3개를 더 뺀다.
- **검출 한계 (남는 6.3 m 높이 오차):**
  - 그 epoch는 위성 7개(자유도 3)이고, 최대 |w| = 2.70(G07, 고도각 18°) < 3.29다.
  - 리던던시가 작아 G07의 MDB가 약 9 m다. 몇 m Bias는 잔차에 남지 않고 해(높이)로 흡수된다.
  - 실데이터 사용 위성 w의 표준편차가 0.43이다(모델이 맞으면 1). R이 σ 기준 약 2.3배 보수적이라 실제 검출력은 이론보다 낮다. R을 실제 잡음에 맞추면 검출력이 오르지만, 시간 상관 다중경로 때문에 오경보도 늘 수 있다(미시험).
- **기본값 (2026-12-13):** `fde.method = "wtest"`다. 위 결과에서 손해 없이 무효 epoch를 살렸기 때문이다.
  - RTKLIB과 해를 직접 맞추는 곳은 `none`으로 둔다. RTKLIB DGPS(`relpos`)에는 위성 단위 제외가 없고, SPP의 `raim_fde`도 기본 off이기 때문이다.
    - 해당 설정과 테스트: `*_spp_lsq.json`, `test_dgnss_rtklib`, `test_dgnss_dual`의 RTKLIB 재현 비교
  - 그래서 이 절 이전(7.2~7.6)의 DGNSS 무효 epoch 수(예: SEJN→CNJU χ² 20 epoch)는 FDE 없는 값이다. 지금 기본 설정으로 돌리면 0이다.

### 7.9 RTK: 반송파 위상 상대측위 (`mode = "rtk"`, 2026-12-13)

#### 7.9.1 측정 모델 ([meas_model_rtk.m](../src/modes/meas_model_rtk.m))
- **단일차분(SD)** 은 이동국 − 기준국, **이중차분(DD)** 은 위성 s − 기준 위성 r (이동국 고도각 최대 위성). 주파수 f마다:
  - 위상: `Δ∇Φ_f = Δ∇ρ + Δ∇T − γ_f Δ∇I + λ_f (N_f^s − N_f^r) + ΔΔant_f + ε`
  - 코드: `Δ∇P_f = Δ∇ρ + Δ∇T + γ_f Δ∇I + ΔΔant_f + e`
  - `γ_f = (f₁/f_f)²`, I는 L1 기준 경사 전리층 [m]
- 위성 시계·궤도 오차와 수신기 시계가 이중차분에서 소거되므로 시계 상태가 없다. 대류권 사전 모델은 건조 천정지연 × NMF(`rtk.trop`)다.
- **측정 공분산:** SD 분산 `σ²_SD = 2(a² + b²/sin²el)`(이동국 고도각, 코드는 × eratio²)이다. 같은 기준 위성을 공유하므로 DD 행끼리 상관된 `R = diag(σ²_SD,s) + σ²_SD,r·11ᵀ = D R_SD Dᵀ`를 쓴다.
- **기준국 epoch:** \|Δt\| ≤ `max_age_s`. 위치는 기준국 좌표 고정(`data.base_xyz`, 표지 기준).

#### 7.9.2 상태와 필터 ([run_rtk.m](../src/engine/run_rtk.m), [state_map.m](../src/estimators/state_map.m))
| 상태 | 수 | 과정 모델 | 초기값 |
|---|---|---|---|
| 위치 (+ 속도) | 3 (+3) | static: 랜덤워크 `q_pos_static`, kinematic: WNA | 코드 DGNSS LSQ 해 |
| SD 모호정수 N_f^s | 32 × nf | 상수 + `prn_amb²·dt` | `SDφ − SDP/λ`, σ = 30 cycle |
| SD 경사 전리층 I^s (선택) | 32 | 랜덤워크 `(prn_iono·bl/10 km)²·dt` | 0, σ = `std_iono·bl/10 km` |
| 천정 습윤지연 Z_r, Z_b (선택) | 2 | 랜덤워크 `prn_trop²·dt` | 0.15 m, σ = `std_trop` |

- 모호정수를 DD가 아닌 **SD 상태**로 두면 기준 위성이 바뀌어도 상태를 옮길 필요가 없다. DD는 측정 행렬에서 만든다(RTKLIB과 같은 구성).
- 위성이 안 보이면 그 상태의 P 행·열을 0으로 둔다. 칼만 이득도 0이 되어, 상태 벡터 크기를 바꾸지 않고 위성 출몰을 처리한다.
- **EKF 갱신:** [ekf_update.m](../src/estimators/ekf_update.m)을 SPP·DGNSS와 함께 쓴다(게이팅, w-검정, Joseph 형식). 행은 위성 번호가 아니라 (위성, 주파수, 위상/코드) 식별자로 구분한다.
- **거부된 위상 행:** 그 위성의 모호정수를 재시작한다(`reset_on_reject`). 슬립 검출이 놓친 슬립일 수 있기 때문이다.

#### 7.9.3 사이클 슬립 검출 ([detect_slip.m](../src/rtk/detect_slip.m), 이동국·기준국 각각)
1. **LLI:** `(LLI & 3) ≠ 0`
2. **GF 조합** `λ₁φ₁ − λ₂φ₂`: 기하·시계·대류권이 소거된다. RTKLIB은 1차 차분을 쓰지만, 30 s 간격에서는 전리층 변화 때문에 오경보가 하루 150~230건이었다. 그래서 직전 두 epoch로 선형 예측한 잔차를 쓴다(95% 20 → 11 mm). 임계값은 0.05 m.
3. **MW 조합** (TurboEdit, Blewitt 1990): 광대역 모호정수 + 잡음만 남는다. GF가 못 보는 (9,7), (4,3) 같은 슬립을 잡는다. 지수 망각 평균·분산과 `|r| > k σ √(1 + 1/n)`으로 판정한다.
4. **공백:** 새로 보이거나 `max_out_s`(150 s)보다 오래 끊기면 재시작한다.
- 합성 슬립 시험(`test_slip`): \|ΔGF\| > 0.1 m는 모두 그 epoch에 검출되고, ΔWL = 2는 90% 이상, ΔWL = 1은 50% 이상 검출된다(MW). 오경보율은 0.1% 미만이다. (1,1)처럼 ΔWL = 0이고 ΔGF가 54 mm인 슬립은 경계라서 검출이 잡음에 좌우된다.
5. **LLI 확인** (`slip_lli = "verify"`, 기본): 1 s 자료에서 약한 위성(SNR 31~34 dBHz)의 LLI 표시가 2~3초마다 반복됐다. 바로 앞 1 s에서 GF가 5 cm 넘게 변한 경우는 0~10%였다(Trimble Alloy인 CHWN만 63%). 표시의 약 80%는 L2(또는 L1)가 몇 초 끊겼다가 돌아올 때 났다.
   - 추적 끊김 표시(bit 0)만 있고, GF 예측 잔차 ≤ 2 cm이고, 충분히 쌓인 MW(10개 이상)도 연속이면 표시를 무시하고 모호정수를 유지한다.
   - 표시가 한쪽 주파수만 있는 epoch에 나면 그 위상을 이번 측정에서 빼고(hold), 다음 이중 주파수 epoch에서 공백을 건너 GF·MW로 확인한다.
   - 확인은 마지막 이중 주파수 GF가 `slip_lli_gap_s`(10 s) 이내일 때만 한다. 그래서 **30 s 자료에서는 LLI 표시를 모두 슬립으로 본다**(`reset`과 같음; 한쪽 주파수가 빠진 동안 GF·MW 이력을 지우지 않는 점만 다르고, `test_rtk_rtklib`의 하루 30 s 결과는 그대로다). 30 s 간격은 슬립 아닌 GF 예측 잔차 99.9%가 24~34 mm라 2 cm 확인이 약하고, 30 s 허용으로 시험하면 SUWN→ANSG 이동 + 전리층(하루 30 s)에서 오고정이 0 → 10개(높이 +16~19 cm)가 됐다.
   - 두 검사를 함께 피하는 가장 작은 슬립은 (1,1)인데 ΔGF = −5.4 cm라 2 cm 조건에서 걸린다. 반 사이클 표시(bit 1), 단일 주파수, MW 이력 부족처럼 확인할 수 없으면 슬립으로 본다.
   - 합성 시험(`test_slip`): 표시만 있으면 유지, (0,1)·(1,0)·(9,7)·(1,1)·(4,3) 실제 슬립은 모두 슬립.
- 1 s 실데이터 결과는 7.9.9.

#### 7.9.4 모호정수 결정 ([lambda_ils.m](../src/rtk/lambda_ils.m), [rtk_fix.m](../src/rtk/rtk_fix.m))
1. **대상 선택:** 이번 epoch 위상 행에 쓰인 위성·주파수만 고른다. 고도각 ≥ `ar_elmask_deg`이고 기준 위성은 뺀다.
2. **DD 변환:** `a = D x`, `Q_a = D P Dᵀ`
3. **LAMBDA:** LᵀDL 분해 → 정수 Z 변환(역상관) → 축소 타원체 탐색으로 최적·두 번째 후보를 구한다. 직접 구현했고 순서는 RTKLIB `lambda.c`와 같다. TU Delft 공식 코드는 재배포가 금지라 `external/`에 받아 둔 경우에만 교차검증한다.
   - **TU Delft LAMBDA 4.0과 교차검증** (2026-12-15, 저장소 밖 스크립트):
     - SEJN→CNJU 30 s 실데이터에서 실제로 넘어간 (a, Q_a) 2,875개(8~18차원): 정수해 모두 같음, sqnorm 상대차 최대 2e-12, ratio ≥ 3 판정 2,150 / 2,150 같음.
     - 무작위·현실형 문제(4~40차원) 2,000개: 탐색 반복 상한을 1e7로 올리면 모두 같음.
     - 한계: RTKLIB과 같은 반복 상한 `LOOPMAX = 10000` 때문에 24차원 이상에서는 탐색이 중단될 수 있다(무작위 문제에서 info = −2). GPS 단일 시스템(≤ 20차원)에서는 문제가 없다. G+E 이중 주파수 실데이터(24~34차원)에서도 중단은 0번이었다(7.15.2).
4. **ratio 검정:** `s₂/s₁ ≥ ar_ratio`(3). 실패하면 `ar_subset`에 따라 부분 고정을 시도한다(기본 `full`은 시도하지 않음, 7.15.5).
5. **조건부 해:** `x̌ = x − P Dᵀ Q_a⁻¹ (a − ǎ)`, `P̌ = P − P Dᵀ Q_a⁻¹ D P`
6. **고정해 잔차 검사:** 고정해로 다시 계산한 모든 측정 행이 \|v\|/σ ≤ `fix_res_thres`(4)일 때만 fix로 낸다(7.9.8).
7. **ar_mode** (`ar_enable` = true일 때): `continuous`는 필터 float를 건드리지 않는다. `fix_and_hold`는 `hold_min_fix`번 연속 고정 후 DD 정수를 분산 `hold_var`의 가상 측정으로 필터에 넣는다.

#### 7.9.5 중기선 오차: 전리층·대류권 상태, 안테나 보정
- **전리층** ([rtk_ion.m](../src/rtk/rtk_ion.m)): SD 경사 전리층을 위성마다 상태로 둔다. 위상에는 −γ, 코드에는 +γ로 들어간다. 초기 σ와 과정잡음은 기선 길이에 비례한다(RTKLIB `est-stec`과 같은 방식).
  - `auto`는 L1+L2이고 기선 ≥ 20 km일 때만 켠다. L1 단일 주파수에서 켜면 전리층과 위치·모호정수를 구별하지 못해 고정률이 무너진다(SEJN→CNJU에서 확인).
- **대류권** ([rtk_trop.m](../src/rtk/rtk_trop.m)): 이동국·기준국 천정 습윤지연 2개를 둔다. DD 계수는 `Δm_w,r Z_r − Δm_w,b Z_b`(NMF 습윤 매핑)이다.
- **수신기 안테나** ([read_antex.m](../src/io/read_antex.m), [ant_model.m](../src/models/ant_model.m), [rtk_ant_setup.m](../src/rtk/rtk_ant_setup.m)):
  - 주파수별 보정 `d_f = −e·(PCO_f + 안테나 높이) + PCV_f(천정각)`을 위치 모델에 더한다(RTKLIB `antmodel`과 같은 식, NOAZI PCV).
  - 위치 해와 기준국 좌표는 모두 **표지(마커)** 기준이다.
  - 안테나 종류와 높이는 RINEX 헤더 `ANT # / TYPE`, `ANTENNA: DELTA H/E/N`에서 읽는다. ANTEX에 없는 안테나면 에러를 낸다(조용히 보정을 빼면 cm Bias가 남기 때문).
  - 같은 종류의 안테나끼리는 단기선에서 거의 소거된다. 종류가 다르면 L1/L2 PCO 차이가 커서 IF 성격의 해(전리층 추정)에서 크게 증폭된다. 예: TRM59800 SCIS는 L2 − L1 높이 PCO가 +30.5 mm, TRM55971은 −5.8 mm다. IF 조합 PCO_U는 각각 39.5 mm, 73.2 mm로 차가 33.7 mm다.

#### 7.9.6 검증
**합성 데이터** (SEJN 기하, 기선 2.66 km, 잡음 = 필터 모델, `test_rtk_float`, `test_rtk_fix`):

| 경우 | float 수렴 (3D < 5 cm) | NEES | 평균 NIS/m | 첫 고정 | 고정률 | 오고정 | 고정해 3D RMS (같은 epoch float) |
|---|---|---|---|---|---|---|---|
| L1 정지 | 16.0분 | 0.94 | 0.99 | 1.5분 | 0.992 | 0 | 4.1 mm (89 mm) |
| L1+L2 정지 | 11.0분 | 3.59 | 0.99 | 0분 | 0.992 | 0 | 4.0 mm (319 mm) |
| L1+L2 이동 | 25.5분 | 1.03 | 0.87 | 0분 | 0.992 | 0 | 13.6 mm (182 mm) |
| L1+L2 슬립 + hold | | | | 0분 | 1.000 | 0 | 3.6 mm |

- 슬립은 LLI 없이 넣었다. 그 epoch에 검출되고 그 위성만 재시작된 뒤 다시 올바른 정수로 고정된다.
- ratio 임계값을 10⁶으로 두면 고정하지 않는다(float 유지).
- **영기선**(SEJN 같은 파일을 이동국·기준국으로): 위치 = 기준국, DD 잔차 0
- **LAMBDA**(`test_lambda`): 무작위 문제에서 최적해·두 번째 해가 전수 탐색과 같다. 정수 이동 불변성이 성립하고, 16차원에서 ILS 거리가 bootstrapping 이하다.

**실데이터와 RTKLIB 2.4.3 b34 비교** (`test_rtk_rtklib`, 2026-12-01 하루 30 s, 기준 NGII 성과)
- 3개 기선을 썼다: SEJN→CNJU 18 km, SUWN→ANSG 35 km, CHWN→PUSN 35 km.
- RTKLIB 설정은 `write_rtklib_conf`가 같은 cfg로 만든다(10절).
- 오고정 = fix인데 NGII 대비 3D > 15 cm인 epoch

| 기선 | 경우 | fix 우리 / RTKLIB | 둘 다 fix 위치차 50% / 95% [mm] | 오고정 우리 / RTKLIB | U 평균 우리 / RTKLIB [cm] |
|---|---|---|---|---|---|
| SEJN→CNJU 18 km | L1+L2 정지 | 1883 / 2105 | 3.2 / 7.7 | 0 / 0 | −0.08 / +0.22 |
| | L1+L2 이동 | 2086 / 2163 | 1.2 / 4.0 | 0 / 0 | −0.13 / −0.22 |
| | L1 정지 | 2393 / 2520 | 4.2 / 10.1 | 0 / 0 | −0.45 / +0.00 |
| | L1+L2 정지 + 전리층 | 2773 / 2398 | 3.0 / 4.0 | 0 / 0 | −0.23 / −0.47 |
| SUWN→ANSG 35 km | L1+L2 정지 | 1351 / 1729 | 6.9 / 16.7 | 0 / 0 | −1.32 / −1.74 |
| | L1+L2 정지 + 전리층 | 1917 / 1848 | 3.6 / 6.1 | 0 / 0 | +5.34 / +5.83 |
| | L1+L2 이동 + 전리층 | 1429 / 1575 | 5.1 / 23.4 | 0 / 40 | |
| | 정지 + 전리층 + 안테나 | 2085 / 1917 | 2.2 / 4.8 | 0 / 0 | +2.57 / +2.74 |
| CHWN→PUSN 35 km | L1+L2 정지 | 924 / 1068 | 13.7 / 27.7 | 0 / 0 | +4.76 / +4.35 |
| | L1+L2 정지 + 전리층 | 1321 / 1024 | 1.6 / 3.7 | 0 / 0 | +1.51 / +1.70 |
| | L1+L2 이동 + 전리층 | 910 / 701 | 6.4 / 20.9 | 0 / 0 | |

- **구현 일치:** 둘 다 fix인 epoch의 위치 차이 중앙값이 1~14 mm(전리층 추정 시 1.6~5.6 mm)다. 높이 평균도 0.5 cm 이내(L1 단일 1.4 cm)로 같다. 같은 정수로 고정하고 같은 모델 Bias를 가진다는 뜻이다.
- **전리층 무시 설정의 fix 수:** RTKLIB보다 4~22% 적다. 원인 후보를 시험했다.
  - LLI 처리: 같음
  - 연속 추적 하한(`ar_min_lock`): 오고정 증가
  - 분산 기준 제외(`ar_max_std` 1~0.2 cycle): fix ±1%, 오고정 증가
  - 원인은 아직 찾지 못했다. 고정 조건은 우리가 더 엄격하다(고정해 잔차 검사).
- **거부된 위상 행 분석:** float epoch의 84~96%는 ratio < 3 때문이다.
  - 위상 행 거부는 35 km가 18 km의 2배, L2가 L1의 2~2.5배다. UTC 00~09시(한국 낮)에 몰린다.
  - 35 km 기선의 UTC 00~06시 고정률은 0.02였다(RTKLIB 0.24~0.47). float epoch의 44~72%가 거부·재시작 후 10 epoch 안에 있다.
  - → **이중차분 전리층 잔차**가 원인이다. 전리층 상태를 넣자 위상 거부가 기선당 1~12건으로 줄고 fix가 늘었다(아래).
- **전리층 추정 효과** (정지, fix 수): SEJN→CNJU 1883 → 2773, SUWN→ANSG 1351 → 1917, CHWN→PUSN 924 → 1321. 오고정은 0이다. RTKLIB `est-stec`과 같은 파라미터에서 우리 fix 수가 더 많고, RTKLIB은 SUWN→ANSG 이동에서 오고정 40개가 나왔다.
  - 튜닝(`std_iono`, `prn_iono`)은 (0.01 m, 1e-4)가 세 기선에서 가장 좋았다.
- **안테나 보정 효과** (pco_pcv, U 평균 우리 / RTKLIB):
  - 같은 안테나 기선은 변화가 0.2 cm 이하다.
  - SUWN(TRM59800 SCIS) → ANSG(TRM55971)는 전리층 무시 −1.32 → +2.16, 전리층 추정 +5.34 → +2.57 cm다. 두 해의 차이가 6.7 → 0.4 cm로 줄었다. RTKLIB(`anttype = *`)도 같은 양만큼 바뀐다(+2.08, +2.74).
  - 남는 +2~3 cm 공통 Bias의 원인은 확인하지 않았다(NGII 성과 기준점 정의, 대류권 등).
- **대류권 상태만 켠 경우:** 두 프로그램 모두 오고정이 늘고 높이 표준편차가 2~3배가 됐다.
  - 오고정 우리 / RTKLIB: SEJN→CNJU 이동 31/24, SUWN→ANSG 정지 10/34, CHWN→PUSN 정지 35/59
  - 전리층 + 대류권 + 안테나를 모두 켜면 CHWN→PUSN 정지 U가 +0.57 cm로 가장 좋다. 하지만 SUWN→ANSG는 +4.88 cm로 나빠지고 SEJN→CNJU 정지는 오고정 4개가 나왔다.

#### 7.9.7 기본값과 그 근거
| 설정 | 기본값 | 근거 |
|---|---|---|
| `rtk.iono` | `auto` (L1+L2, ≥ 20 km) | 35 km 기선에서 fix 수 +40%, 오고정 0. 18 km에서도 fix가 늘지만 DGNSS와 같은 중기선 기준을 쓴다 (사용자 결정) |
| `rtk.trop_est` | `none` | 하루 30 s, 35 km 이하 데이터에서 오고정 증가. 장기선·고도차가 큰 기선용 옵션으로 남김 |
| `rtk.ant_corr` | `none` | ANTEX 파일이 저장소에 없어서 기본으로 켤 수 없다. 안테나 종류가 다른 기선에서는 `pco_pcv`를 권장 (`data.antex` 필요) |
| `rtk.ar_mode` | `continuous` | 잘못 고정한 정수가 필터에 남지 않는다. `fix_and_hold`는 고정률이 높지만 오고정이 전파될 수 있다 |
| `rtk.q_pos_static` | 0 | 정지점 RTK. 1e-8이면 하루 동안 U RMS가 1.89 → 0.48 cm로 차이 난다 (SEJN→CNJU) |
| `rtk.slip_lli` | `verify` (확인 간격 10 s) | 1 s 자료에서 모호정수 재시작 약 40% 감소, 오고정 0. 30 s 자료는 확인 간격을 넘어 LLI 표시를 모두 슬립으로 본다. 30 s 허용 시 오고정이 생겨 10 s로 정함 (7.9.3, 7.9.9) |
| `rtk.err_corr_s` | `auto` (정지 30 s, 이동 0) | 1 s 정지 고정률이 30 s로 솎은 자료보다 높아짐, 오고정 0. 30 s 자료에서는 배수 1이라 결과가 바뀌지 않는다. 이동 모드는 측정에 바로 반응해야 하고 상관 시간이 속도에 따라 짧아지므로 끈다 (7.9.9, 사용자 결정) |

#### 7.9.8 RTKLIB과 다르게 한 점
- **GF 슬립 검정:** 1차 차분 대신 선형 예측 잔차(30 s 간격 오경보 감소)
- **MW 검정:** RTKLIB 2.4.3 RTK(`rtkpos.c`)는 LLI, GF, Doppler 검출만 쓴다.
- **고정해 잔차 검사**(`fix_res_thres`): 우리 판단으로는 RTKLIB `valpos`가 경고만 한다(소스로 다시 확인하지는 않음).
- **거부된 위상 행의 모호정수 재시작**(`reset_on_reject`): 슬립 검출이 놓친 슬립에 대비해 추가했다.
- **고정 대상:** 이번 epoch 측정에 쓰인 위상 행만이다. 고도각 마스크 아래로 내려가 측정에 안 쓰인 활성 상태는 넣지 않는다.
- **LLI 확인**(`slip_lli = "verify"`): RTKLIB은 LLI 표시가 나면 항상 모호정수를 재시작한다.
- **시간 상관 오차 보정**(`err_corr_s`): RTKLIB은 자료 간격과 상관없이 같은 측정 분산을 쓴다.

#### 7.9.9 1 s 자료 (`test_rtk_1s`, 2026-12-15)
- **자료:** 2026-12-01 00~03 h GPST, 6개 관측소 시간별 1 s 파일(RINEX 2.11) 3개씩, 10,800 epoch. 여러 파일은 `data.obs`에 목록으로 주면 시각 순으로 이어 읽는다([obs_concat.m](../src/io/obs_concat.m), `test_obs_concat`). 같은 시각의 30 s 일간 파일과 관측값이 일치한다(같은 위성 3,068개 중 3,065개).
- **경우:** 3개 기선 × L1+L2 이동·정지, 전리층 추정(`_ion` 경우). RTKLIB은 같은 conf로 1 s 파일을 와일드카드(`CNJU335?.26O`)로 읽었다.
- **발견 1 (재시작):** 같은 자료를 1 s 그대로 처리하면 30 s로 솎았을 때보다 모호정수 재시작이 10~16배 많았다. 대부분 약한 위성의 LLI 표시다 → LLI 확인(7.9.3).
- **발견 2 (과신):** 재시작을 40% 줄여도 고정률은 그대로였다. RTKLIB도 같은 3시간에서 30 s(일간 파일) 대비 1 s 고정률이 크게 낮았다(SUWN→ANSG 정지 72.8 → 33.6%).
  - 다중경로 같은 오차는 수십 초 상관이 있는데 필터는 1 s마다 독립 측정으로 받는다. float 해가 치우친 값에 과신해 ratio가 낮아진다(SEJN→CNJU 이동 ratio 중앙값 1 s 5.3, 30 s 15.2).
  - **보정:** τ_c 동안의 n = τ_c/Δt개 측정을 독립 측정 1개 분량으로 보고 표준편차를 `k = √max(1, τ_c/Δt)`배 한다([run_rtk.m](../src/engine/run_rtk.m)). Δt ≥ τ_c면 k = 1이다.
  - 1 s에서 k를 키우는 시험: SUWN→ANSG 정지 43.7% (k = 1) → 78.4% (√5) → 76.4% (√30), 오고정 0.

고정률 (오고정은 모든 경우 0, 단 RTKLIB SUWN→ANSG 이동 8개):

| 기선 | 경우 | RTKLIB 1 s | 우리 1 s, RTKLIB 식 (`reset`, τ_c 0) | **우리 1 s 기본** | 우리 30 s 솎음 (기본) |
|---|---|---|---|---|---|
| SEJN→CNJU 18 km | 이동 | 86.1% | 79.5% | **79.1%** | 90.0% |
| | 정지 | 87.0% | 90.7% | **98.4%** | 93.9% |
| SUWN→ANSG 35 km | 이동 | 25.6% | 22.9% | **23.1%** | 48.1% |
| | 정지 | 33.6% | 42.9% | **76.4%** | 64.2% |
| CHWN→PUSN 35 km | 이동 | 0% | 0% | **0%** | 17.8% |
| | 정지 | 33.3% | 39.9% | **56.8%** | 51.9% |

- 기본값은 정지 τ_c = 30 s(k = √30), 이동 τ_c = 0이다. 그래서 이동 모드 1 s는 LLI 확인 효과만 있고 고정률은 RTKLIB 식과 거의 같다.
- τ_c = 30 s는 "1 s 자료에 30 s 자료와 같은 정보량을 준다"는 뜻이다. 10 s와 30 s의 차이는 경우마다 엇갈렸고(6 경우 합 비슷), 35 km와 오고정 쪽은 30 s가 나았다.
- 이동 모드에 τ_c를 켜면(10 s) SUWN→ANSG 이동에서 3D > 15 cm인 fix가 368개 나왔다. 오차가 연속 분포(최대 20 cm)이고 안테나 종류 차이의 높이 Bias(+7.7 cm)에 잡음이 더해진 것이다. 안테나 보정(`pco_pcv`)을 켜면 5개(최대 15.6 cm)로 줄고 고정률은 76.2%다.
- **이동 모드에 끈 이유:** 이동국이 움직이면 반사 기하가 빨리 바뀌어 상관 시간이 `τ ≈ d_c/|v|`(d_c는 파장 몇 개, 약 1 m)로 짧아진다. 시속 72 km면 0.05 s라 1 s 자료도 거의 독립이다. 또 분산을 키우면 예측을 더 믿어 가속·정지 때 해가 늦게 따라간다. 이번 '이동' 시험은 정지 관측소라 이를 검증하지 못했다.
- 한계: τ_c 방식은 정보량만 맞추는 근사다. 다중경로를 상태(1차 마르코프)로 추정하는 것이 원래 방법이다. τ_c 값은 6개 관측소 3시간 자료로만 정했다.

#### 7.9.10 SNR 마스크 ([snr_mask.m](../src/engine/snr_mask.m), `test_snr_mask`, 2026-12-26)

SEJN→SUWN 86.5 km, 하루, 30 s, GPS C1C+C2W, 이동 모델, `slip_method = "turboedit"`. 기준은 NGII 상시관측소 성과.
RMS는 유효한 모든 epoch의 값이다.

| 고도각 마스크 | SNR 마스크 L1 / L2 [dBHz] | 평균 위성 수 | 고정률 | 수평 RMS | 수직 RMS |
|---|---|---|---|---|---|
| 15° | 끔 | 7.91 | 75.8 % | 18.3 mm | 39.1 mm |
| 15° | 35 / 끔 | 7.76 | 80.7 % | 17.6 mm | 39.1 mm |
| 15° | 35 / 20 | 7.58 | 84.8 % | 16.7 mm | 39.0 mm |
| 15° | 38 / 끔 | 6.92 | 85.5 % | 18.6 mm | 40.7 mm |
| 15° | 끔 / 25 | 7.05 | 81.9 % | 23.6 mm | 51.5 mm |
| 15° | 38 / 25 | 6.55 | 84.5 % | 23.5 mm | 52.3 mm |
| 20° | 끔 | 7.05 | 89.2 % | 17.6 mm | 38.1 mm |

- 약하게 걸면 고정률이 오르지만, 세게 걸면 위성 수가 줄어 실수해가 나빠진다.
- 하늘이 트인 상시관측소에서는 SNR이 거의 고도각으로 정해진다. 고도각 마스크만 20°로 올려도 고정률이 비슷하게 오르므로,
  이 자료의 이득은 상당 부분 저고도 위성을 뺀 효과다. 고도각이 높아도 신호가 약해지는 도심·차량 자료에서는 아직 시험하지 않았다.
- 그래서 기본값은 끔이다. 하루, 한 기선의 결과이므로 추천값으로 삼지 않는다.
- SPP와 DGNSS(코드)에서는 이득이 없었다: 38 dBHz에서 DGNSS 수평 RMS 0.384 → 0.415 m, SPP 1.014 → 1.064 m.
- 끄면 SPP(LSQ, EKF), DGNSS, RTK, PPP 모두 마스크를 넣기 전의 코드와 해·잔차가 완전히 같다.

### 7.10 PPP: 정밀 단독측위 (`mode = "ppp"`, 2026-12-13)

기준국 없이 정밀궤도·시계(CODE 최종 제품)와 이중 주파수 반송파 위상으로 cm 수준 위치를 구한다. 모호는 실수(float)로 추정한다.

#### 7.10.1 정밀궤도·시계 ([read_sp3.m](../src/io/read_sp3.m), [read_rinex_clk.m](../src/io/read_rinex_clk.m), [peph_posclk.m](../src/orbit/peph_posclk.m), [sat_posclk_prec.m](../src/orbit/sat_posclk_prec.m))
- **SP3 (5분):** 앞뒤 날 파일을 이어 붙여 날짜 경계에서도 보간 창을 유지한다. 위치는 11점 Lagrange 보간이다. 노드마다 지구 자전만큼 돌린 뒤 보간한다(RTKLIB `pephpos`와 같은 방법).
- **CLK (30 s):** 위성 시계는 앞뒤 두 epoch를 선형 보간한다. 시계는 매끄럽지 않아서 다항식 보간이 맞지 않는다.
- **상대론 주기항:** 정밀 시계에는 이 항이 빠져 있어서 `−2 r·v/c²`를 더한다. 방송식 `F e √A sin E`와 같은 값이다(차 0.05 ns).
- **기준점:** SP3 위치는 위성 **질량중심**이고, 방송궤도는 **안테나 위상중심** 기준이다.

| 검증 (`test_peph`) | 결과 |
|---|---|
| 위치 보간 (15분 간격으로 줄여 5분 원값과 비교) | RMS 0.7 mm, 최대 3.4 mm |
| 30 s CLK ↔ 5분 SP3 시계 | RMS 17 ps, 최대 42 ps (1.3 cm) |
| 시계 보간 (60 s 간격으로 30 s 중간점) | 99% 4.9 cm → 관측 간격과 같은 30 s CLK가 필요 |
| 방송 − 정밀 (32개 위성, 하루) | 진행 방향 RMS 1.38 m, 궤도면 수직 0.52 m, 시계 0.76 ns |

#### 7.10.2 오차 모델 ([sat_ant_off.m](../src/models/sat_ant_off.m), [tide_solid.m](../src/models/tide_solid.m), [phase_windup.m](../src/models/phase_windup.m), [read_bias_sinex.m](../src/io/read_bias_sinex.m))
| 항목 | 식·방법 | 크기 | 검증 |
|---|---|---|---|
| 위성 PCO | 공칭 자세: `e_z = −r_s/|r_s|`, `e_y ∝ e_z × e_sun`, `e_x = e_y × e_z`. ANTEX 위성 항목은 VALID FROM/UNTIL로 고른다 | z 성분 0.6~1.5 m | 방송 − 정밀 반경 평균 −1.37 → 0.00 m, SISRE 1.47 → 0.33 m |
| 위성 PCV | 천저각 0~17°, IF 조합 | 수 mm | — |
| 고체조석 | IERS 2010 1단계(2·3차, 위상 밖 항) + K1 항(RTKLIB과 같은 단순화). 태양·달 위치는 해석식 | 높이 ±20 cm, 수평 ±5 cm | 천체 천정 `K2 h2 + K3 h3`, 수평선 `−K2 h2/2`. 일식·월식 때 태양–달 각 0.35°, 179.68° |
| 위상 wind-up | Wu et al. (1993). 위성별로 누적값을 이어 붙인다 | 위성 한 번 지날 때 약 0.7 cycle (IF 7 cm) | 위성 θ 회전 → θ/2π cycle, 360° 회전 → 1 cycle |
| 코드 Bias (OSB) | 보정 관측 = 관측 − OSB. CODE 위성 시계는 C1W·C2W IF 기준이다 | C1C − C1W −0.31 ~ +0.72 m | IF(C1W, C2W) OSB = 0. SUWN C2W − C2X 실측과 일치 (부호 반대 시 RMS 46.7 cm → 6.7 cm) |
| 수신기 PCO/PCV | RTK와 같은 `ant_model` (ANTEX, RINEX 안테나 높이) | cm | 7.9.5 |

**IF 조합 주의:** IGS20의 GPS Block IIIA는 L1과 L2 PCO z가 0.5 m 다르다(예 G01 1.186 / 0.682 m). IF 조합 z는 1.965 m가 되며, L1 값만 쓰면 0.78 m 틀린다. 그래서 주파수별 PCO로 IF 조합을 만든다.

#### 7.10.3 측정 모델과 필터 ([meas_model_ppp.m](../src/modes/meas_model_ppp.m), [run_ppp.m](../src/engine/run_ppp.m))
```
P_IF = ρ + c·dtr − c·dts + T + d_r + d_s + ε_P                       (P_k ← P_k − OSB_k)
Φ_IF = ρ + c·dtr − c·dts + T + d_r + d_s + λ_IF·φ_w + B + ε_Φ        (λ_IF = c/(f1+f2) ≈ 10.7 cm)
ρ = |r_s + Δr_PCO − (r + Δr_tide)| + Sagnac,   T = ZHD·m_h + ZWD·m_w (Saastamoinen 건조 천정, NMF)
σ²_Φ = amp²(a² + b²/sin²el),  σ²_P = eratio²·σ²_Φ,  amp = √Σcoef² = 2.98
```
- **상태:** 위치(3), 수신기 시계, ZWD, 시스템 간 Bias ISB(시스템 수 − 1), 위성별 IF 모호 B([m], 사용 시스템의 모든 위성). G 단독이면 ISB가 없고 상태 배치는 예전과 같다(7.10.7).
- **시계:** 매 epoch 새 미지수다(σ = `std_clk`). 시계 모델이 필요 없고 시계 점프에도 강하다(RTKLIB `ppp.c`와 같음).
- **위치:** `static`은 상수다(`q_pos_static = 0`). `kinematic`은 매 epoch 분산을 `std_pos_kin²`으로 다시 푼다(백색).
- **ZWD:** 랜덤워크 `prn_trop = 1e-4 m/√s`
- **모호:** 새 위성이나 슬립이면 `B₀ = Φ_IF − P_IF − λ_IF φ_w`, σ = `std_amb0`로 초기화한다. 게이팅이나 w-검정으로 빠진 위상 행의 위성도 다시 시작한다.
- **슬립 검출:** RTK와 같은 `detect_slip`(LLI + GF + MW)을 쓰고, 설정 `rtk.slip_*`을 공유한다.
- **초기화:** IF 코드 LSQ(Gauss–Newton)로 위치와 시계를 구한다.

#### 7.10.4 기준 좌표와 좌표계 (SUWN)
- **기준:** CODE 주간 SINEX(IGS20, 2026-335 주)의 SUWN 표지 좌표(σ ≈ 0.2 mm)에 SNX 편심 UNE 1.570 m를 더한 ARP다. RINEX 표지가 ARP이기 때문이다(헤더 ΔH = 0).
- **NGII 성과와의 차이:** NGII 성과는 KGD2002(ITRF2000, 2002.0 epoch)의 ARP 높이 좌표다. IGS20(2026.92) − NGII 차이는 E +0.729 m, N −0.260 m(수평 0.774 m, 방위 110°), U 0.005 m다.
- **이 차이가 합당한지:** 유라시아판 강체 운동(ITRF2014 PMM)은 이 위치에서 27.5 mm/yr, 방위 115°다. 24.92년이면 0.684 m라서 방향과 크기가 맞는다. 남는 9 cm의 후보는 아무르판 운동, 2011 도호쿠 지진 동시 변위, ITRF2000 → IGS20 차이다.
- **결론:** 상대측위(DGNSS, RTK)는 영향이 없다. PPP는 위성 궤도의 좌표계(IGS20, 관측 epoch)로 위치가 나오므로 **IGS20 epoch 좌표와 비교해야 한다**.

#### 7.10.5 검증 (`test_ppp`)
**합성 데이터:** 보정 항을 끈 독립 순방향 모델로 3시간 관측을 만들었다. L1에 10 cycle 슬립을 하나 넣었다.

| 항목 | 결과 |
|---|---|
| 2.5시간 뒤 위치 오차 | E −6.6, N +1.9, U +4.2 mm |
| ZWD 오차 | +9.6 mm |
| 슬립 | GF로 검출하고 복구함 |
| NIS/dof 평균 | 0.94 (기대 1) |

**SUWN 2026-12-01 정지 PPP:** GPS L1C+L2W IF, 고도각 10°, CODE 최종 제품. 기준은 IGS20 ARP다.

| 경과 | E | N | U (mm) | RTKLIB 2.4.3 ppp-static E / N / U |
|---|---|---|---|---|
| 0.5시간 | +37.3 | +21.3 | −33.2 | +213.3 / +63.4 / −216.2 |
| 2시간 | −1.2 | +2.7 | −21.9 | −9.8 / +3.6 / −13.8 |
| 6시간 | +0.1 | +3.8 | −15.7 | +10.6 / +5.2 / −20.8 |
| 24시간 | **−0.7** | **+0.7** | **−5.8** | −8.4 / +1.4 / −6.0 |

- **수렴:** 10 cm 0.17시간(RTKLIB 1.42), 5 cm 1.32시간(RTKLIB 1.72)
- **내 − RTKLIB (6~24시간):** 평균 E −4.7, N −0.3, U −3.3 mm, RMS 8.0 / 0.5 / 5.0 mm
- **E 4 mm 차이 원인 (미확인):** OSB를 끄거나(RTKLIB 2.4.3은 Bias-SINEX를 못 읽음) 슬립 검출을 RTKLIB처럼 LLI+GF로 바꿔도 그대로였다. 남은 후보는 초기화, 분산 계수(RTKLIB 3², 여기 2.98²), 위성 자세 처리다.
- **사후 잔차 RMS:** 위상 0.64 cm, 코드 1.04 m. NIS/dof는 0.14로, RTKLIB 기본 가중이 이 수신기에는 보수적이다.

**SUWN 동적 PPP:** 정지국을 이동체처럼 처리했다(매 epoch 위치를 새로 풂).

| 구간 | 내 PPP RMS E / N / U | 95% 3D | RTKLIB ppp-kine RMS E / N / U | 95% 3D |
|---|---|---|---|---|
| 0~1시간 | 5.6 / 16.6 / 15.9 cm | 41.7 cm | 17.4 / 30.6 / 55.6 cm | 143.2 cm |
| 1~3시간 | 1.9 / 0.6 / 1.7 cm | 4.0 cm | 5.0 / 3.7 / 7.8 cm | 18.8 cm |
| 3~24시간 | **0.8 / 0.8 / 2.1 cm** | **4.2 cm** | 3.0 / 2.3 / 5.6 cm | 12.2 cm |

3~24시간 평균 σ는 E 1.4, N 1.7, U 3.9 cm다. 모든 epoch에서 |오차| ≤ 2σ였다(σ가 보수적).

**LLI 슬립 표시 (SUWN, Trimble NetR9, RINEX 2.11):**
- L2의 LLI 4(24,144회)는 AS(P코드 암호화) 표시라서 슬립이 아니다. `LLI & 3`으로 판정하므로 이미 제외된다.
- 실제 슬립 표시(bit 0, 1,339회)는 약한 신호에서 켜진다(SNR 중앙값 32.6 dBHz, 전체 44.0). 그중 7.6%는 GF가 5 cm 넘게 뛰었다.
- LLI를 무시하면 5 cm 수렴이 1.32 → 3.02시간으로 늦어지고, 위상 잔차는 0.64 → 0.83 cm로 커진다. 그래서 LLI를 따른다.

#### 7.10.6 기본값 (`ppp`)
| 설정 | 기본값 | 근거 |
|---|---|---|
| `dynamics` | `static` | 정지점. `kinematic`은 매 epoch 위치를 다시 푼다 |
| `ant_corr`, `sat_ant`, `osb`, `tide`, `windup` | `pco_pcv`, `osb`는 `auto`, 나머지는 켬 | 모두 cm~m 크기라 PPP에서는 끌 이유가 없다(합성 시험에서만 끔) |
| `std_amb0`, `prn_amb` | 30 m, 0 | 슬립이 없으면 모호는 상수다. 초기값은 코드 잡음(IF 약 1 m)보다 충분히 크게 둔다 |
| `std_trop`, `prn_trop` | 0.3 m, 1e-4 m/√s | RTKLIB 기본과 같은 크기 |
| `min_sats` | 5 | 미지수 위치 3 + 시계 + ZWD |
| `data.sp3` | 3개(앞뒤 날 포함) | 날짜 경계 부근 11점 보간 창 |
| `std_isb0`, `prn_isb` | 30 m, 1e-4 m/√s | ISB 초기값은 초기화 LSQ에서 구한다. 하루 변동이 수 cm라서 작은 랜덤워크로 둔다 |

#### 7.10.7 다중 GNSS PPP: G+E (`systems = ["G", "E"]`, 2026-12-22)
- **측정 모델:** 위성마다 자기 시스템의 두 주파수로 IF 조합을 만든다(`signal_rows`: 위성별 주파수·계수·λ). 수신기 시계는 GPS 기준이고, Galileo 행에는 `ISB_E`를 더한다.
  ```
  P_IF,E = ρ + c·dtr + ISB_E − c·dts + T + d_r + d_s + ε_P,   Φ_IF,E 도 같음 (+ B)
  ```
  ISB는 두 시스템 시계 기준의 차이(시스템 시각 차 + 수신기 하드웨어 지연 차)다. 위성 시계 기준(CODE: G C1W/C2W, E C1C/C5Q) 차이도 여기에 흡수된다.
- **제품:** CODE 최종(COD0OPSFIN)은 G·R·E만 있다. CLK는 모든 시스템의 AS 레코드를, Bias-SINEX는 시스템별 시계 기준(`clk_ref_by`)과 OSB를 읽는다. 위성 PCO는 시스템별 ANTEX 주파수 코드(G01/G02, E01/E05/E07)로 고른다. 제품에 없는 시스템을 설정하면 에러로 알린다.
- **초기화:** IF 코드 LSQ에 그 epoch에 있는 시스템의 ISB만 넣는다. 없는 시스템의 ISB는 `std_isb0`로 시작한다.

**SUWN 2026-12-01 정지 PPP (IGS20 기준, CODE 최종)**

| 경우 | 위성 | 1시간 E/N/U (mm) | 24시간 E/N/U (mm) | 10 cm / 5 cm 수렴 | 코드 잔차 RMS |
|---|---|---|---|---|---|
| G, CODE OSB | 8.6 | +39.0 / +12.7 / −62.2 | −0.7 / +0.7 / −5.8 | 0.17 / 1.32 h | 1.04 m |
| G+E (E1+E5a), CODE OSB | 8.6 + 7.4 | −19.0 / +3.9 / −13.3 | **−0.8 / +1.8 / −4.3** | 0.17 / 0.28 h | G 1.04, E 0.77 m |
| E 단독 (E1+E5a), CODE OSB | 7.4 | −34.9 / +0.9 / −23.0 | −3.4 / +3.3 / −0.2 | (12.7~13.1시간 위성 4기로 재초기화) | 0.76 m |

- ISB(E − G)는 1시간 이후 2.03~2.17 m로 안정했다. OSB 없는 E1+E5b에서는 1.52~1.85 m다(코드 Bias 일부가 ISB로 흡수되어 값이 달라지고, 위치에는 영향이 없다). 위상 잔차 RMS는 세 경우 모두 0.64~0.67 cm다.
- Galileo를 더하면 24시간 위치는 거의 같고(2 mm 이내), 초반 오차와 5 cm 수렴이 줄었다(관측소 하나, 하루라서 일반화는 못 한다).

**OSB 제품 비교 (CODE / CAS / 없음).** CODE OSB에는 Galileo E5b(C7*)와 GPS L5 Bias가 없다. CAS(`CAS0OPSRAP_..._OSB.BIA`, 코드 Bias만)에는 있다. CAS OSB도 시계 기준 IF(G C1W/C2W, E C1C/C5Q)가 0이고, 공통 신호의 DCB 차이는 Galileo 4~5 cm, GPS C2W − C1W 22 cm(RMS)였다.

| OSB | G 24시간 E/N/U | G 10 cm 수렴 | G+E 24시간 E/N/U | G+E 5 cm 수렴 | GPS 코드 잔차 |
|---|---|---|---|---|---|
| 없음 (기본 PPP) | −2.3 / +0.8 / −6.0 mm | 0.96 h | −1.5 / +1.9 / −4.5 mm | 0.48 h | 1.21 m |
| CODE | −0.7 / +0.7 / −5.8 mm | 0.17 h | −0.8 / +1.8 / −4.3 mm | 0.28 h | 1.04 m |
| CAS | −0.6 / +0.7 / −5.8 mm | 1.18 h | −0.8 / +1.8 / −4.3 mm | 0.20 h | 1.09 m |

- 수렴한 뒤 위치는 OSB와 거의 무관하다(2 mm 이내). 코드 Bias는 위성별 상수에 가까워 float 모호와 시계에 흡수되기 때문이다.
- 코드 잔차는 위성 시계와 한 묶음으로 추정한 CODE OSB가 가장 작다. 그래서 같은 기관의 궤도·시계·OSB를 함께 쓰는 것을 기본으로 둔다. PPP-AR에는 위상 OSB가 필요하므로 같은 기관 제품이 필수다.
- `ppp.osb = "off"`이거나 `"auto"`에서 `data.bia`를 비우면(기본 PPP) Bias 보정 없이 돌고, CODE OSB에 없는 코드(E5b, L5)도 쓸 수 있다.

**Galileo E1+E5a vs E1+E5b (SUWN, OSB 없음, IGS20 기준)**

| 경우 | 24시간 E/N/U (mm) | 10 cm / 5 cm 수렴 | E 코드 잔차 |
|---|---|---|---|
| G+E, E1+E5a | −1.5 / +1.9 / −4.5 | 0.19 / 0.48 h | 0.76 m |
| G+E, E1+E5b | −1.6 / +1.7 / −5.2 | 0.21 / 0.53 h | 0.87 m |

E5b의 코드 잔차가 큰 이유는 두 가지다. IF 잡음 증폭 √Σcoef²이 E1+E5b 2.81, E1+E5a 2.59로 1.085배여서 0.76 → 0.82 m가 설명되고, 나머지는 보정하지 않은 E5b − E5a Bias(위성별 −0.2~+0.4 m)로 본다. 24시간 위치 차이는 1 mm 안팎이다.

**RTKLIB 2.4.3 비교 (기본 PPP 조건: OSB 없음, G L1C+L2W, E E1+E5b).** RTKLIB 2.4.3의 Galileo 두 번째 주파수는 E5b뿐이고 Bias-SINEX를 읽지 못한다.
- **SUWN (RINEX 2.11):** G+E는 정상 해 21개 뒤 00:10:30(TOW 173430)에 NaN이 나고 멈춘다. E 단독은 해가 없다. 위성·수신기 안테나, wind-up, 조석을 모두 끄거나, CLK 없이 또는 방송궤도로 돌려도 같다. 같은 날 RINEX 3 파일(CHWN)로는 정상이라, RINEX 2.11 Galileo 관측 처리 문제로 보인다(소스로 확인하지 못함). 우리 프로그램은 같은 파일로 G+E, E 단독 모두 정상이다.
- **CHWN (RINEX 3, Trimble Alloy, 참값 없음):** 우리 − RTKLIB, 2시간 이후

| | 평균 E/N/U (mm) | RMS E/N/U (mm) | 24시간 최종해 (우리 G+E 기준) |
|---|---|---|---|
| G | −2.0 / +0.2 / +0.2 | 8.0 / 0.9 / 6.4 | 우리 +2.7 / 0.0 / +3.2, RTKLIB −9.6 / +0.9 / +2.4 |
| G+E | −7.6 / +12.0 / +19.9 | 13.7 / 13.1 / 24.4 | 우리 0, RTKLIB −1.0 / −5.3 / −22.6 |

  - G는 SUWN 비교와 같은 수준으로 맞는다.
  - G+E에서는 Galileo를 더했을 때 우리 해는 3 mm 움직였고, RTKLIB 해는 U가 2.3 cm 움직였다. SUWN에서 우리 G+E(E5a·E5b 모두)가 IGS20과 5 mm 안에서 맞았으므로 RTKLIB 2.4.3의 Galileo 처리 차이로 본다. 후보는 ISB 처리, Galileo 수신기 안테나 주파수 항목이며 확인하지 못했다.
  - 둘 다 RINEX 헤더 안테나 높이(CHWN ΔH 0.047 m)를 적용한 표지 좌표다.
  - CHWN Galileo 단독은 RTKLIB 2.4.3 해가 자기 G 해보다 U −0.53 m 벗어나고 1~2분 공백이 47번 있다(우리 E 단독 − 우리 G: U −2.8 cm). RTKLIB 2.4.3 Galileo 처리 문제로 보고, G+E의 −2.3 cm도 같은 원인으로 본다.
  - CHWN 수렴 시간은 참값이 없어 24시간 해를 기준으로 쟀는데, 1.3~2시간에 3D 오차가 10 cm·5 cm 근처에서 평평하게 움직여 기준을 1 cm 바꾸면 RTKLIB이 1.07 → 1.63시간(10 → 9 cm), 2.01 → 7.08시간(5 → 4 cm)으로 바뀐다. 그래서 CHWN 수렴 시간은 비교 지표로 쓰지 않는다.

**RTKLIB-EX 2.5.1 (미해결, 추후 확인):** SUWN에서 같은 조건으로 돌리면 GPS도 IGS20 대비 6시간 U −127 mm, 24시간 N −30 mm로 RTKLIB 2.4.3보다 나쁘고, Galileo 단독은 U가 +3 m 수준이다. 설정(기본값에 맡긴 항목) 또는 RINEX 2.11 처리 문제로 보이며 확인하지 않았다. 그래서 RTKLIB 계열은 지금 Galileo PPP 비교 기준으로 쓰지 않는다. 구현 정확성의 근거는 IGS20 참값 비교다.

**시험 (`test_ppp` 5절):** SUWN G+E (a) E1+E5a·CODE OSB, (b) E1+E5b·OSB 없음 — 24시간 뒤 E, N, U < 2 cm, 10 cm 수렴 < 1시간, 1시간 뒤 ISB 변동 < 0.5 m. `test_ppp_models`는 CODE OSB의 Galileo 시계 기준(C1C C5Q)과 E OSB 값을 확인한다.

#### 7.10.8 다중 GNSS PPP 2단계: BeiDou·QZSS (CODE MGEX, 2026-12-22)
- **제품:** CODE OPS에는 G·R·E만 있어서 CODE MGEX 최종(COD0MGXFIN, SP3 5분, CLK 30 s, OSB)을 쓴다. 2026-335 제품의 위성은 G 32, R 23, E 30, **C 30 (모두 BDS-3, GEO 없음)**, **J 3 (J02–J04)**이다.
  - PRN C06–C08, C11–C14는 2026년에 BDS-3 위성으로 다시 배정됐다(ANTEX: C06 = BEIDOU-3I C220, 2026-04-10부터). OSB 파일의 SVN도 모두 C2xx다.
- **시계 기준 (OSB 헤더):** BeiDou **C1P/C5P (B1C + B2a)**, QZSS **C1L/C5Q (L1 + L5)**. 설명 문서 CODE.ACN에는 BeiDou C2I/C6I(B1I + B3I)로 적혀 있어 제품과 다르다. OSB에는 BeiDou C1P·C5P·C1X·C5X만 있고 C2I·C6I는 없다.
- **코드 변경:** 없음. 시스템별 IF·ISB·ANTEX 코드(C01/C05, J01/J05)·OSB 처리가 1단계에서 이미 일반화되어 있다. CHWN 수신기 안테나(TRM59800.00 SCIS)도 ANTEX에 C01·C05·J05 항목이 있다.

**CHWN 2026-12-01 정지 PPP (CODE MGEX, IGS20 참값 없음 → G 단독 24시간 해와 비교)**

| 경우 | 위성 | 코드 잔차 (m) | 5 cm 수렴* | 24시간 해 − G E/N/U (mm) |
|---|---|---|---|---|
| G, OSB | 8.1 | 1.05 | 3.08 h | 0 |
| G+C B1C+B2a, OSB | 8.1 + 6.0 | G 1.05, C 1.10 | 1.86 h | −3.8 / −0.5 / −9.6 |
| G+C B1C+B2a, OSB 없음 | 8.1 + 6.0 | G 1.21, C 1.11 | 1.86 h | −4.5 / −0.5 / −9.5 |
| G+C B1I+B3I, OSB 없음 | 8.1 + 9.3 | G 1.21, **C 2.92** | 0.93 h | −1.9 / +0.9 / +10.5 |
| G+J L1+L5, OSB | 8.1 + 1.6 | J 0.82 | 1.80 h | −1.1 / −0.5 / −0.5 |
| G+E+C+J, OSB | 8.1 + 7.2 + 6.0 + 1.6 | 1.05 / 1.11 / 1.10 / 0.82 | 1.50 h | −3.8 / −1.3 / −9.4 |

\* 각자 24시간 해 기준 (참고값, 7.10.7 CHWN 수렴 주의).

- **시계 기준 실측 확인:** B1C+B2a의 BeiDou 코드 잔차(1.10 m)는 GPS와 같은 수준이다. B1I+B3I는 2.92 m이고 ISB가 28 m로, 시계 기준과 다른 조합의 위성별 Bias가 남는다. 그래서 BeiDou는 B1C+B2a(CHWN은 C1X+C5X)를 쓴다.
- **ISB (E/C/J − G):** 1.53~1.66, 7.96~8.16, −3.56~−2.50 m.
- **QZSS:** G 해와 0.5 mm 이내. 평균 1.6기라 영향이 작다.
- **미해결: BeiDou를 더하면 U가 −1 cm 움직인다** (Galileo 3 mm, QZSS 0.5 mm). CHWN은 참값이 없어 어느 쪽이 맞는지 판단할 수 없다. 후보는 BDS-3 위성 PCO, IGSO 위성 자세(yaw), 표본 한계(하루·한 관측소)이며 확인하지 않았다. SUWN RINEX 2.11에는 BeiDou가 없다. IGS20 좌표가 있고 RINEX 3에 BeiDou가 있는 관측소로 검증해야 한다.
- **제품 차이 (G 단독, CHWN):** OPS와 MGEX의 24시간 해 차이는 3 mm 이내, 5 cm 수렴은 2.90 → 3.07 h. 코드 잔차 1.21 → 1.05~1.07 m는 OSB 효과다.

**시험 (`test_ppp` 6절):** CHWN G+E+C+J — 모든 epoch 해, 시스템별 코드 잔차 < 1.5 m, 24시간 해가 같은 제품 G 단독과 2 cm 이내.

### 7.11 다중 GNSS 1단계: Galileo·QZSS 단독측위 (`systems = ["G", "E"]`, 2026-12-15)

#### 7.11.1 궤도력 ([read_rinex_nav.m](../src/io/read_rinex_nav.m), [select_eph.m](../src/orbit/select_eph.m), [eph2posclk.m](../src/orbit/eph2posclk.m), [sat_posclk.m](../src/orbit/sat_posclk.m))
- RINEX 3 항법에서 G·E·J 레코드를 읽는다. Galileo는 `eph.src`(data source), `eph.tgd`(BGD E5a/E1), `eph.tgd2`(BGD E5b/E1)를 따로 둔다.
- Galileo 궤도력 선택 (RTKLIB `seleph`와 같음):
  - `gal_nav = "inav"`이면 data source 비트 9, `"fnav"`이면 비트 8 레코드만 쓴다.
  - `toe < t`(AOD > 0)인 레코드만 쓰고, |t − toe| ≤ 14400 s 이다. GPS·QZSS는 7201 s.
- 케플러 계산의 지구 중력상수와 자전속도는 시스템마다 다르다: Galileo `μ = 3.986004418e14`, `ωe = 7.2921151467e-5`. 상대론 항도 각 시스템의 μ로 계산한다.
- 단일 주파수 E1의 군지연 TGD 자리에는 궤도력 시계 기준에 맞는 BGD를 쓴다: I/NAV → BGD E5b/E1, F/NAV → BGD E5a/E1.
- 궤도력 분산은 Galileo SISA를 RTKLIB `sisa_index`와 같은 방식으로 지수로 바꾼 뒤 σ로 되돌린다([sisa_variance.m](../src/orbit/sisa_variance.m)). 그래서 3.12 m는 지수 106, σ 2.96 m가 된다.
- QZSS 건강 비트 0(L6)은 무시한다.
- GPS 결과는 바뀌지 않는다: GEJ로 읽어도 GPS 위치·시계가 G만 읽을 때와 비트 단위로 같다.
- CODE 정밀궤도와 비교 (SEJN 날짜, I/NAV, ANTEX PCO로 E1/E5b IF 위상중심 보정): 반경 평균 +0.18 m, SISRE RMS 0.33 m (2577개).

#### 7.11.2 수신기 시계와 시스템 간 Bias ([state_map.m](../src/estimators/state_map.m), [rcv_clock.m](../src/estimators/rcv_clock.m), [sys_clk_cols.m](../src/estimators/sys_clk_cols.m))
- 의사거리에는 시스템마다 다른 수신기 시계가 들어간다. 원인은 수신기 내부 코드 지연 차이와 시스템 시각 차이(GGTO)다.
- LSQ 상태는 `[r, c·dtr_G, c·dtr_E, …]`로, 시스템마다 시계를 하나씩 둔다.
  - 어떤 epoch에 한 시스템의 위성이 없으면 그 열은 0이다. [lsq_solve.m](../src/estimators/lsq_solve.m)은 그 상태를 그 epoch 풀이에서 빼고, 자유도를 `m − (쓴 상태 수)`로 계산한다.
  - RTKLIB은 같은 상태에 "0, 분산 0.01 m²" 가짜 관측을 넣는다. χ² 자유도는 같다.
- EKF 상태는 `[…, c·dtr, c·ḋtr, ISB_E, …]`로, 기준 시스템 시계와 ISB를 둔다.
  - ISB = `c·dtr_s − c·dtr_기준`이다. 하루 동안 거의 일정해서 작은 랜덤워크(`ekf.q_isb`)로 둔다.
  - 기준 시계를 수신기 시계 모델(Allan/white)로 따로 다룰 수 있다.
  - 초기화는 LSQ 시계를 선형 변환해 공분산까지 옮긴다([ekf_init.m](../src/estimators/ekf_init.m)).
- 결과 `sol.isb`(m)와 `sol.ns_sys`(시스템별 위성 수)에 저장한다.

#### 7.11.3 신호 계획 ([signal_plan.m](../src/common/signal_plan.m), [signal_rows.m](../src/common/signal_rows.m))
- 시스템마다 코드와 주파수를 따로 정한다(`sp.by.G`, `sp.by.E`).
- 관측 표의 열 배치(주파수 k마다 [P, S, L])는 모든 시스템이 같다. 그래서 주파수 수는 시스템 공통이다.
- 관측 읽기는 시스템별 코드 목록을 같은 열로 받는다([read_rinex_obs.m](../src/io/read_rinex_obs.m)의 `opts.codes` struct).
- E1+E5b IF 계수는 [2.422, −1.422], 잡음 증폭은 2.81배다.

#### 7.11.4 검증: SEJN 2026-12-01 G+E SPP (`test_multi_gnss`)

| 경우 | 위성 수 | 수평 RMS | 수직 RMS | ISB_E 평균 / 표준편차 |
|---|---|---|---|---|
| LSQ G | 8.1 | 0.997 m | 3.217 m | – |
| LSQ G+E | 15.0 | 0.877 m | 3.149 m | −1.90 / 0.20 m |
| EKF G | 8.1 | 0.995 m | 3.213 m | – |
| EKF G+E | 15.0 | 0.877 m | 3.151 m | −1.90 / 0.17 m |

- 2880 epoch 모두 해가 나온다. 수평 RMS가 12% 줄어든다.
- 수직 Bias(약 −2.7 m)는 GPS만 쓸 때와 거의 같다. 위성 기하보다 모델 쪽 원인이라는 해석과 맞는다 (SPP 높이 Bias는 아직 풀지 않은 과제).
- RTKLIB 2.4.3 G+E(`pos1-navsys = 9`, 같은 파일·가중치)와 비교한 결과 사용 위성 수는 100% 같다.
  - **기본(`nav_compat = "none"`)**: 평균 차이 U −2.0 cm, 최대 26 cm.
  - **`nav_compat = "rtklib"`**: 80% 이상 epoch에서 1 mm 이내, 최대 3.5 cm.

- QZSS를 더한 G+E+J (QZSS 평균 2.6개):

| 경우 | 수평 RMS | 높이 평균 / RMS | RTKLIB G+E+J(`navsys = 25`)와 차이 |
|---|---|---|---|
| 기본 (QZSS 시계 별도) | 0.882 m | −2.68 / 3.127 m | U 평균 −34 cm, 최대 1.8 m |
| `qzss_isb = false` | 0.912 m | −2.36 / 2.772 m | U 평균 −2 cm, 최대 25 cm |
| `qzss_isb = false`, `nav_compat = "rtklib"` | 0.913 m | −2.34 / 2.757 m | 86% epoch < 1 mm, 최대 3.3 cm |

- 추정한 ISB_J(QZSS − GPS)는 −1.12 m(표준편차 0.34 m)로, 하루 동안 거의 일정하다.
  - RTKLIB은 QZSS 시계 상태가 없어서, 이 Bias가 위치로 흡수된다.
  - QZSS 위성은 한국에서 높은 고도각에 있다. 그래서 Bias가 주로 높이에 들어가고, 높이 평균이 약 0.3 m 올라간다.
  - 높이 RMS가 좋아 보이는 것은 SEJN의 −2.7 m 높이 Bias와 우연히 반대 방향이기 때문이다. 정확도가 좋아진 것은 아니다.
  - 그래서 기본은 QZSS 시계를 따로 둔다. 다른 관측소에서 ISB_J가 비슷하게 나오는지 확인한 뒤 다시 판단한다.

#### 7.11.5 RTKLIB 2.4.3과 다르게 한 점 (원인 추적 결과)
1. **Galileo BGD**
   - RTKLIB `gettgd`는 고른 궤도력이 아니라 위성의 첫 레코드(전송시각이 가장 이른 것)에서 BGD를 꺼낸다.
   - SEJN 2026-12-01에서는 그 첫 레코드가 30기 모두 I/NAV다(RTKLIB 중복 제거 뒤에도 같음). 그래서 RTKLIB도 I/NAV 시계에 맞는 BGD(E1, E5b)를 쓴다. 다만 하루 중 가장 이른 값이다.
   - 다른 날짜에서는 첫 레코드가 F/NAV인 위성이 하루 1~5기 나오고, 그 위성은 BGD가 0이 된다(7.11.6의 3번).
     - 처음에는 "첫 레코드가 대부분 F/NAV라서 BGD가 0"이라고 적었다. 2026-12-17 검증(7.11.6)에서 틀린 것으로 확인해 고쳤다.
   - BGD(E1, E5b)는 같은 I/NAV 안에서도 하루 최대 1.2 ns(0.35 m) 바뀐다. 위성마다 다른 값이라 ISB(모든 Galileo 위성에 공통)에 흡수되지 않는다. 그래서 중복 제거 차이(2번)와 함께 위치가 수 cm~26 cm 달라진다.
   - 여기서는 고른 궤도력 레코드, 즉 같은 시각의 BGD를 쓴다. 2026-12-01에는 측위 정확도 차이가 없었지만, 첫 레코드가 F/NAV인 날에는 RTKLIB 쪽 위성별 Bias가 최대 2 m까지 생긴다(7.11.6).
2. **궤도력 중복 제거**
   - RTKLIB `uniqnav`는 (ttr, toe, sat)로 정렬한 뒤, 바로 앞 레코드와 sat·IOD가 같으면 지운다. data source는 보지 않는다.
   - 그래서 같은 IOD의 F/NAV 바로 뒤에 온 I/NAV 레코드가 지워지면, 그 10분 동안 I/NAV 선택이 1시간 전 궤도력으로 물러난다. 예: E32에서 위치 35 cm, 시계 18 cm 차이.
   - 여기서는 data source까지 보고 중복을 판단한다([read_rinex_nav.m](../src/io/read_rinex_nav.m)).
3. **QZSS 시계**: RTKLIB `rescode`의 시계 상태는 GPS, GLO, GAL, CMP, IRN뿐이고 QZSS는 GPS 시계를 쓴다. 여기서는 기본으로 QZSS 시계를 따로 둔다 (`qzss_isb`).
4. 비교 검증용으로 1·2를 그대로 흉내 내는 `nav_compat = "rtklib"`([nav_rtklib_uniq.m](../src/orbit/nav_rtklib_uniq.m))을 두었다.
   - 남는 차이는 (ttr, toe, sat)가 모두 같은 I/NAV 레코드(513·516·517) 중 어느 것이 남는지에서 온다. 이 선택은 C `qsort`의 정렬 순서에 달려 있다.
   - 이 레코드들은 af0가 반올림 차이로 최대 2.3e-13 s(7 cm) 다르다. 키가 같을 때 뒤의 것을 남기도록 바꿔 봐도 다른 구간에서 어긋났다. 그래서 규칙으로 맞출 수 없다고 판단했다.

#### 7.11.6 Galileo BGD 검증 (`test_multi_gnss`, 2026-12-17)
Galileo OS SIS ICD의 규칙은 "E1 단일 주파수 사용자는 시계 기준에 맞는 BGD를 뺀다"이다. I/NAV 시계(E1/E5b 기준)면 dts_E1 = dts − BGD(E1, E5b), F/NAV 시계(E1/E5a 기준)면 dts − BGD(E1, E5a)다. 이것을 두 가지로 확인했다.

1. **방송 BGD vs CODE 위성 코드 Bias(OSB)**
   - OSB 파일에 E5b(C7) Bias가 없어서 BGD(E1, E5a)로 비교했다. 참값 = (OSB_C1X − OSB_C5X)/(1 − (f_E1/f_E5a)²).
   - 방송 − 참값은 30기 평균 −3.09 ns, 위성 간 표준편차 0.45 ns(13 cm)다. BGD 자체는 위성마다 0~13.4 ns(최대 4 m)다.
   - 평균 차이는 OSB 기준(datum)의 차이로, 모든 위성에 공통이라 수신기 시계·ISB가 흡수한다. 위성 간 차이가 13 cm 안에서 맞으므로, 방송 BGD는 실제 위성 Bias를 맞게 담고 있고 부호 약속도 맞다.
2. **SEJN E1(C1X) 의사거리 잔차** (기준좌표 고정, epoch마다 공통 수신기 시계를 뺌, 잔차 4981개)

| BGD 처리 | 잔차 RMS (전체 / 고도각 > 30°) | 위성별 평균 잔차의 표준편차 (최대) |
|---|---|---|
| 고른 I/NAV 레코드의 BGD(E1, E5b) (기본) | 0.830 / 0.575 m | 0.486 m (1.21 m) |
| BGD 없음 | 1.613 / 1.561 m | 1.390 m (3.49 m) |
| 첫 레코드의 BGD (RTKLIB 2.4.3) | 0.824 / 0.567 m | 0.470 m (1.20 m) |

- BGD를 빼지 않으면 잔차가 두 배가 된다. ICD 식과 부호가 맞다는 뜻이다.
- 고른 레코드와 첫 레코드는 1 cm 안에서 같다. BGD의 하루 변화(≤ 0.35 m)가 다른 오차(다중경로, 전리층 모델)보다 작기 때문이다. 기본을 바꿀 근거는 없다.
- SUWN(같은 날짜, 기준좌표는 CODE SINEX 마커 + 안테나 높이 1.57 m)에서도 같다: 잔차 RMS 0.745(기본) / 1.591(BGD 없음) / 0.741 m(RTKLIB).

3. **다른 날짜에서 RTKLIB 첫 레코드 확인** (IGS BRDC 항법 파일 7일치, 2026-001·182·274·305·334·335·336)
   - F/NAV 레코드의 BGD(E1, E5b) 칸은 모든 날짜에서 100% 0이다(F/NAV 메시지에 없는 값).
   - RTKLIB 중복 제거 뒤 첫 레코드가 F/NAV인 위성이 **7일 중 6일**에서 나왔다. 하루 1~5기다. 12-01(335)만 0기였다.
   - 그 레코드는 모두 전날 23:42~23:57 또는 당일 00:12~00:37에 전송된 것이다. 하루 파일에 들어 있는 경계 부근 레코드 가운데 F/NAV가 가장 이르면 이렇게 된다.
   - 그런 위성은 RTKLIB에서 E1 군지연이 하루 내내 0이 된다. 본래 BGD와의 차이는 0.21~2.16 m이고, 0.5 m를 넘는 위성이 6일 동안 날마다 1~4기였다(최대: 2026-305 E19, 2.16 m).
   - 같은 날 SEJN·SUWN 결과가 RTKLIB과 같았던 것은 335일이 이 경우가 없는 날이었기 때문이다. 다른 날짜에서는 RTKLIB의 Galileo 단독측위가 위성별 수 m Bias를 가질 수 있다. 여기서는 고른 I/NAV 레코드의 값을 쓰므로 이 문제가 없다.
   - **측위로 확인: DAE2(IGS 대전, Javad, RINEX 4.00) 2026-12-02**. F/NAV 첫 레코드 위성은 E02·E08·E19·E23·E36이다. 기준좌표는 RINEX 헤더 근사좌표(검증 안 됨)를 썼다.

| | E 단독 수평 RMS | E 단독 높이 RMS | G+E 수평 RMS | E1 잔차 RMS (위성별 평균 최대) |
|---|---|---|---|---|
| 기본 (고른 I/NAV 레코드의 BGD) | **0.595 m** | 3.036 m | 0.661 m | **0.753 m** (1.26 m) |
| RTKLIB 흉내 (첫 레코드) | 0.951 m | 3.397 m | 0.677 m | 0.963 m (2.00 m) |
| RTKLIB 2.4.3 실제 | 0.951 m | 3.398 m | 0.677 m | |

   - 흉내 모드와 실제 RTKLIB은 91.7% epoch에서 1 mm 이내다(최대 E 5.6 cm, G+E 1.7 cm). 그래서 흉내가 맞고, 차이의 원인이 BGD 레코드 선택이라는 것이 확인된다.
   - 문제 위성의 평균 잔차(우리 / RTKLIB 첫 레코드): E08 −0.33 / −2.00 m, E19 +0.03 / −1.67 m, E02 +0.36 / −0.78 m, E36 −0.21 / +0.87 m.
   - RTKLIB은 Galileo 단독 수평 RMS가 60% 나빠지고, 우리와 위치가 최대 7.9 m(중앙값 1.5 m) 다르다. G+E에서는 GPS가 섞여서 영향이 작다(수평 0.661 vs 0.677 m).
   - I/NAV 레코드에도 BGD(E1, E5b)가 0인 것이 하루 12~413개 있다. 모두 BGD가 0 근처(다른 레코드 중앙값 |·| ≤ 1.4 ns, 양자화 간격 0.23 ns)인 위성이라 실제 방송 값으로 판단했다. 0으로 보고 빼더라도 오차는 0.4 m 이하다. 확정하지는 않았다.

### 7.12 다중 GNSS 2단계: BeiDou B1I 단독측위 (`systems = ["G", "E", "C"]`, 2026-12-15)

#### 7.12.1 궤도력과 궤도 계산 ([read_rinex_nav.m](../src/io/read_rinex_nav.m), [eph2posclk.m](../src/orbit/eph2posclk.m))
- **시각**: BeiDou 시각(BDT)은 GPST보다 14 s 늦고, BDT 주 = GPS 주 − 1356이다. toc·toe·ttr을 모두 GPST로 바꿔 저장한다. 궤도 회전식에 쓰는 BDT 주중 초 toe는 `eph.toes`에 따로 둔다.
- **칸 뜻**: AODE → `iode`, AODC → `iodc`, TGD1(B1I/B3I) → `tgd`, TGD2(B2I/B3I) → `tgd2`, SatH1 → `health`.
- **상수**: μ = 3.986004418e14 m³/s², ωe = 7.292115e-5 rad/s (CGCS2000).
- **GEO(PRN 1–5, 59–63)**: 경사각이 거의 0이라 방송 궤도 요소를 5° 기울인 좌표계에서 정의한다.
  - Ωk = Ω0 + Ω̇·tk − ωe·toes 로 관성계형 좌표 r_GK를 만든다.
  - r = Rz(ωe·tk)·Rx(−5°)·r_GK 로 지구고정 좌표로 바꾼다.
- **궤도력 선택**: |t − toe| ≤ 21601 s (RTKLIB MAXDTOE_CMP + 1).
- **시계만 다시 맞춘 레코드**:
  - BeiDou는 궤도(toe, AODE)는 그대로 두고 시계(toc, af0, af1)만 바꾼 레코드를 보낸다. 예: C28 toe 07:00, toc 07:12, af0 차 1.6 ns.
  - 예전 중복 키 (sat, week, toe, IODE, src)는 이것을 사본으로 지웠다. toc를 키에 넣어 남긴다.
  - select_eph는 같은 toe 중 ttr이 늦은 것을 고르므로 새 시계를 쓴다. RTKLIB `seleph`와 같은 결과다.
- 방송 위성시계의 기준 신호는 B3I다. 그래서 B1I 의사거리에는 dts − TGD1을 쓴다.

#### 7.12.2 측정 모델 ([meas_model_spp.m](../src/modes/meas_model_spp.m))
- 신호는 B1I(`C2I`, 1561.098 MHz)만 쓴다. 대역 숫자 `2`는 BeiDou에서 L2가 아니라 B1I다.
- 전리층: GPS Klobuchar 계수로 L1 지연 I를 구하고 s = (f_L1/f_B1I)² = 1.0184 배로 옮긴다.
- 전리층 분산:
  - 지연이 s배이면 그 오차 분산은 s²배다. 기본은 s²를 쓴다.
  - RTKLIB 2.4.3은 분산에 s를 한 번만 곱한다(trace로 확인). `nav_compat = "rtklib"`일 때만 그렇게 한다.
- 수신기 시계는 Galileo와 같은 방식으로 시스템마다 하나(LSQ) 또는 ISB_C(EKF)를 둔다.

#### 7.12.3 검증: SEJN 2026-12-01 (`test_beidou`)
- 이웃한 두 궤도력으로 가운데 시각 위치를 계산하면 GEO 최대 0.47 m, IGSO/MEO 최대 0.57 m 차이다. 회전식이나 BDT 변환이 틀리면 km 단위로 어긋난다.
- GEO 4개: 고도 35773–35799 km, |위도| ≤ 1.5°, 동경 80–160°.
- CODE 정밀궤도에는 BeiDou가 없어 정밀궤도 비교는 아직 하지 않았다.

| 시스템 (LSQ) | 위성 수 | 수평 RMS | 높이 평균 / RMS | ISB 평균 (표준편차) |
|---|---|---|---|---|
| G | 8.1 | 0.997 m | −2.65 / 3.217 m | |
| C | 10.1 | 0.924 m | −2.18 / 3.081 m | |
| G+C | 18.2 | 0.850 m | −2.49 / 3.057 m | C 5.73 (0.20) m |
| G+E | 15.0 | 0.877 m | −2.68 / 3.149 m | E −1.90 (0.20) m |
| G+E+C | 25.1 | 0.802 m | −2.54 / 3.043 m | E −1.90, C 5.74 (0.17) m |
| G+E+C (EKF) | 25.1 | 0.801 m | −2.54 / 3.036 m | E −1.90, C 5.75 (0.12) m |

- RTKLIB 2.4.3 비교 (`nav_compat = "rtklib"`):
  - G+C (navsys 33): 2880 epoch 모두 3D 차이 < 1 mm (최대 0.1 mm). BeiDou 궤도·시계·TGD1·전리층 처리가 RTKLIB과 같다.
  - G+E+C (navsys 41): 86.0% epoch < 1 mm, 최대 2.2 cm. 남는 차이는 7.11.5의 Galileo 동순위 레코드 문제다.
- 기본 설정 G+C는 RTKLIB과 최대 1.1 cm 다르다. 전리층 분산 배율(s² vs s) 차이 때문이다.
- BeiDou만으로도 위성 10개, 수평 RMS 0.92 m로 GPS 단독보다 낫다. 높이 Bias는 −2.2 m로 GPS(−2.65 m)보다 작지만 여전히 남는다.

### 7.13 다중 GNSS 3단계: GLONASS G1 단독측위 (`systems = ["G", "R", "E", "C"]`, 2026-12-17)

#### 7.13.1 궤도력과 궤도 계산 ([read_rinex_nav.m](../src/io/read_rinex_nav.m), [geph2posclk.m](../src/orbit/geph2posclk.m), [select_geph.m](../src/orbit/select_geph.m))
- **레코드**: 케플러 요소가 아니라 기준 시각 tb의 위치·속도·달해 섭동 가속도(PZ-90.11)와 −τn, γn, 건강, 채널 번호 k를 보낸다. `nav.geph`에 따로 읽는다.
- **시각**: RINEX는 GLONASS 시각을 UTC로 적는다. 머리말의 윤초(18 s)를 더해 GPST로 바꾼다. 윤초가 없으면 `opts.leap_sec`로 받는다.
- **궤도**: 지구고정 좌표계 운동방정식(중력 μ, J2, 원심력·코리올리 힘, 방송 가속도)을 4차 Runge-Kutta, 60 s 간격으로 적분한다 (GLONASS ICD 부록 A.3.1.2, RTKLIB `geph2pos`).
- **시계**: dts = −τn + γn·(t − tb). 방송 시계에 상대론 항이 이미 들어 있어 따로 더하지 않는다.
- **선택**: |t − tb| ≤ 1800 s 중 가장 가까운 것. 궤도력이 hh:15, hh:45에 오므로 정각·30분 epoch는 두 레코드와 거리가 같다. 이때 RTKLIB처럼 새 레코드를 쓴다.
- **분산·건강**: 궤도·시계 분산 5² m² (RTKLIB ERREPH_GLO), 건강 플래그가 0이 아니면 뺀다.

#### 7.13.2 측정 모델
- 신호는 G1 C/A(`C1C`)만 쓴다. 주파수는 위성마다 f = 1602 + 0.5625·k MHz이고, k는 궤도력의 채널 번호다(`nav.glo_frq` → `sp.glo_frq` → [signal_rows.m](../src/common/signal_rows.m)).
- 전리층은 GPS Klobuchar 지연에 위성별 배율 (f_L1/f_G1k)²를 곱한다. 분산 배율은 BeiDou와 같이 기본 s², `nav_compat = "rtklib"`이면 s다.
- 군지연은 0이다. 방송 τn이 G1 기준 시계이기 때문이다.
- 수신기 잡음 σ에 `weight.efact_glo` = 1.5를 곱한다 (RTKLIB EFACT_GLO).
- FDMA라서 수신기 코드 Bias가 채널(주파수)마다 다를 수 있다(IFB). 이것은 모델하지 않는다. ISB_R가 평균만 흡수한다. RTKLIB 2.4.3도 같다.

#### 7.13.3 검증: SEJN 2026-12-01 (`test_glonass`)
- 적분: 900 s 앞으로 적분한 상태에서 되돌아오면 처음 위치와 1 mm 차이. 이웃한 두 궤도력의 가운데 시각 위치 차는 최대 4.5 m.
- **방송궤도 vs CODE 정밀궤도** (n = 2145): SISRE 3.27 m. GPS·Galileo(0.3 m)보다 열 배 크다.
  - 반경 평균은 질량중심 기준 −1.86 m, G1 안테나 위상중심(PCO)을 더하면 +0.24 m다. 방송궤도가 안테나 위상중심 쪽에 가깝게 맞춰져 있는 것으로 보인다.

| 시스템 | 위성 수 | 수평 RMS | 높이 평균 / RMS | ISB_R 평균 (표준편차) |
|---|---|---|---|---|
| G (LSQ) | 8.1 | 0.997 m | −2.65 / 3.217 m | |
| R (LSQ) | 6.0 | 3.899 m | −1.27 / 9.703 m | (2666 / 2880 epoch) |
| G+R (LSQ) | 13.9 | 1.239 m | −2.57 / 3.279 m | 2.32 (0.82) m |
| G+E+C (LSQ) | 25.1 | 0.802 m | −2.54 / 3.043 m | |
| G+R+E+C (LSQ) | 30.9 | 0.875 m | −2.49 / 3.016 m | 2.31 (0.79) m |
| G+R+E+C (EKF) | 30.9 | 0.871 m | −2.47 / 2.991 m | 2.31 (0.71) m |

- **GLONASS를 더하면 수평 정확도가 나빠진다** (G → G+R, G+E+C → G+R+E+C). RTKLIB도 같다 (G+R 수평 RMS 1.237 m).
  - 원인 후보: 방송궤도·시계 오차(SISRE 3.3 m)가 가중치의 5 m보다는 작지만 위성마다 다른 Bias이라 평균으로 줄지 않는다. 채널별 수신기 코드 Bias(IFB)도 있다. ISB_R의 하루 표준편차 0.8 m는 다른 시스템(0.2 m)의 네 배다.
  - 지금은 원인을 더 파지 않았다. 다중 GNSS RTK·PPP에서는 궤도·시계 오차가 차분이나 정밀력으로 사라지므로 영향이 다르다.
- RTKLIB 2.4.3 비교 (`nav_compat = "rtklib"`):
  - G+R (navsys 5): 2880 epoch 모두 3D 차이 < 1 mm (최대 0.1 mm).
  - G+R+E+C (navsys 45): 86.0% epoch < 1 mm, 최대 2.1 cm. 남는 차이는 7.11.5의 Galileo 동순위 레코드 문제다.
- 기본 설정 G+R은 RTKLIB과 최대 2.7 cm 다르다. 전리층 분산 배율(s² vs s) 차이다.

### 7.14 다중 GNSS DGNSS (`mode = "dgnss"`, `systems = ["G", "R", "E", "C"]`, 2026-12-17)

#### 7.14.1 측정 모델 ([meas_model_dgnss.m](../src/modes/meas_model_dgnss.m))
- 단일차분 `SD_s = P_rover − P_base`에서 위성 시계·궤도·TGD/BGD는 모든 시스템에서 사라진다.
- 남는 것은 수신기 쪽 시스템별 지연 차이다. 그래서 상대 시계에 시스템별 **상대 ISB**(GPS 기준)를 더한다 ([rcv_clock.m](../src/estimators/rcv_clock.m), SPP와 같은 상태 배치):
  `SD_s = Δρ_s + c·Δdt_r + ΔISB_sys(s) + ε`, `ΔISB_G = 0`
- RTKLIB DGPS는 시스템마다 기준 위성을 잡아 이중차분한다. 시스템별 시계를 소거하는 것이므로 위 모델과 같은 해다.
- 위성별 신호 주파수·IF 계수·Klobuchar 배율은 `signal_rows`에서 받는다 (GLONASS FDMA 채널별 주파수 포함). `rcv_model`의 `iono_scale`은 위성별 벡터를 받는다.
- GLONASS 측정 분산에 `weight.efact_glo²`(1.5²)를 곱한다 (SPP와 같음). 수신기 코드 IFB(채널별 Bias)는 모델하지 않는다. 상대 ISB_R가 평균만 흡수한다.
- `load_config`: 다중 시스템은 `spp`, `dgnss`, `rtk`, `ppp`에서 허용한다(RTK는 7.15, PPP는 7.10.7·7.10.8). RTK와 PPP는 GLONASS를 지원하지 않는다.

#### 7.14.2 검증: CHWN→PUSN 34.8 km, 2026-12-01, 단일 주파수 (`test_dgnss_multi`)
- 관측: NGII RINEX 3.05 (`CHWN00KOR_R_...`, `PUSN00KOR_R_...`, 사용자 제공). 신호 GPS C1C, Galileo C1X, GLONASS C1C, BeiDou C2I.
- 기준: PUSN NGII 성과. 기본 설정 (`dgnss.iono = "auto"` → 20 km 이상이라 Klobuchar 적용). 2880 epoch 모두 유효.

| 조합 | 위성 수 | 수평 RMS | 높이 RMS | 수평 95% | 상대 ISB 평균 (표준편차) |
|---|---|---|---|---|---|
| G | 7.6 | 0.421 m | 0.827 m | 0.734 m | |
| C | 10.1 | 0.591 m | 1.328 m | 1.018 m | |
| G+C | 17.7 | 0.352 m | 0.678 m | 0.622 m | C +0.62 (0.22) m |
| G+E | 14.2 | 0.346 m | 0.673 m | 0.597 m | E +1.41 (0.17) m |
| G+E+C | 24.3 | 0.307 m | 0.581 m | 0.536 m | |
| G+R+E+C | 30.0 | 0.278 m | 0.547 m | 0.485 m | R +2.95 (0.25) m |

- 시스템을 더할수록 좋아진다. 4개 시스템이면 GPS 단독보다 수평·높이 모두 34% 줄어든다.
- **SPP와 달리 GLONASS도 도움이 된다.** SPP에서 GLONASS를 나쁘게 만든 방송궤도·시계 오차(SISRE 3.3 m, 7.13.3)가 단일차분에서 사라지기 때문으로 본다.
- BeiDou 단독은 위성이 더 많은데도 GPS보다 나쁘고, 높이 평균 Bias가 +0.66 m다. 정지궤도 위성이 남쪽 낮은 고도에 몰린 기하 때문으로 보이나 확인하지 않았다.
- 상대 ISB의 하루 표준편차는 0.17–0.25 m로, 상수에 가까운 수신기 Bias이다.
- 다른 기선 (같은 날, 기본 설정, RINEX 2.11/3 혼합, BeiDou 없음):

| 기선 | G 수평 / 높이 RMS | G+E | G+R+E |
|---|---|---|---|
| SEJN→CNJU 18.3 km | 0.436 / 0.872 m | 0.273 / 0.559 m | 0.259 / 0.545 m |
| SEJN→SUWN 86.5 km | 0.384 / 0.622 m | 0.254 / 0.441 m | 0.236 / 0.413 m |

- **RTKLIB 2.4.3 DGPS 비교** (`iono = "none"`, χ²·FDE 끔, `nav_compat = "rtklib"`, RTKLIB의 SPP 사전정보 반영, 7.6.2):

| 조합 (navsys) | 공통 epoch | 3D 차이 RMS | 최대 |
|---|---|---|---|
| G (1) | 2880 | 1.90 mm | 5.15 mm |
| C (32) | 2880 | 2.35 mm | 6.58 mm |
| G+C (33) | 2880 | 1.98 mm | 4.59 mm |
| G+E (9) | 2880 | 1.94 mm | 4.43 mm |
| G+E+C (41) | 2880 | 1.94 mm | 4.43 mm |
| G+R+E+C (45) | 2880 | 1.97 mm | 4.56 mm |

- SEJN→CNJU G+R+E만 4개 epoch가 수십 m 다르다. 저고도 위성 하나(G18, R12, R02, R18)의 잔차가 30–40 m인 epoch로, RTKLIB은 사전 잔차 검사(`pos2-rejionno` = 30 m)로 그 위성을 뺀다. 비교 조건에서는 우리 쪽 χ²·FDE를 껐기 때문에 남는다.

#### 7.14.3 쓸 수 없었던 데이터: DAE2 BeiDou
- DAE2 (BKG, Javad TRE_3S, RINEX 4.00)의 BeiDou B1I는 2026-12-01·02 모두 측위에 쓸 수 없다. BeiDou 단독 SPP 잔차 RMS 80 m, RTKLIB 2.4.3도 해 0개.
- 정지궤도 C01–C04는 비교적 정상이고, MEO·IGSO만 epoch마다 ±100 m 넘게 흔들린다. 위성 위치·시계는 SEJN과 mm까지 같고, 코드와 반송파가 함께 흔들려 코드 − 반송파는 매끄럽다. epoch 공통 시각 오차로는 설명되지 않는다. 원인은 확인하지 못했다.
- 같은 파일의 GPS·Galileo는 정상이다 (SEJN→DAE2 15.1 km G+E 수평 0.497 m, 높이 0.572 m, 헤더 좌표 기준).

#### 7.14.4 이중 주파수 (IF) 다중 GNSS DGNSS (2026-12-01, RINEX 3)
- 신호: GPS C1C+C2W (L1/L2), Galileo C1X+C5X (E1/E5a), GLONASS C1C+C2C (G1/G2, FDMA), BeiDou C2I+C6I (B1I/B3I). `freq_mode = "dual"`.
- 단일 주파수는 기본 설정 (`dgnss.iono = "auto"`: 20 km 넘으면 Klobuchar 차분 보정). 수평·높이 RMS [m], 유효 epoch는 모두 2858–2880 / 2880.

| 기선 | 조합 | 단일 | 단일, 전리층 보정 없음 | 이중 (IF) | 비율 (IF / 단일) |
|---|---|---|---|---|---|
| CHWN→PUSN 34.8 km | G | 0.421 / 0.827 | – | 1.404 / 2.592 | 3.3 / 3.1 |
| | C | 0.591 / 1.328 | – | 2.166 / 4.581 | 3.7 / 3.4 |
| | G+R+E+C | 0.278 / 0.547 | – | 0.839 / 1.646 | 3.0 / 3.0 |
| SEJN→CHWN 190.0 km | G | 0.410 / 0.838 | 0.449 / 0.880 | 1.337 / 2.587 | 3.3 / 3.1 |
| | C | 0.559 / 1.197 | – | 1.932 / 4.023 | 3.5 / 3.4 |
| | G+R+E+C | 0.265 / 0.517 | 0.325 / 0.525 | 0.804 / 1.481 | 3.0 / 2.9 |
| SEJN→PUSN 214.5 km | G | 0.400 / 0.678 | 0.387 / 0.688 | 1.141 / 2.009 | 2.9 / 3.0 |
| | C | 0.388 / 0.859 | – | 1.358 / 2.773 | 3.5 / 3.2 |
| | G+R+E+C | 0.241 / 0.409 | 0.214 / 0.438 | 0.597 / 1.150 | 2.5 / 2.8 |

- **비율 ≈ 3 은 IF 선형결합의 잡음 증폭이다.** P_IF = 2.546·P1 − 1.546·P2 → σ_IF = √(2.546² + 1.546²)·σ = 2.98σ (P1·P2 잡음이 같고 독립일 때). 기준국과의 차분은 단일·이중 모두에 √2 를 똑같이 곱하므로 비율에 남지 않는다 (단일 SPP 대비 IF DGNSS 코드 잡음은 √2·2.98 ≈ 4.2σ).
- BeiDou B1I/B3I 는 주파수가 가까워 계수가 커서 (2.94, −1.94) 이론 증폭이 3.5 이고, 측정 비율 3.4–3.7 과 맞는다. GPS 가 2.98 보다 약간 큰 것은 C2W(반코드리스 추적)의 잡음이 C1C 보다 크기 때문으로 본다.
- **이 날은 200 km 에서도 IF 가 이득이 없다.** 전리층 보정을 아예 꺼도 오차가 수 cm 만 는다: 차분 전리층(조용한 12월, 위도 차 1.3°)이 작고, 그중 위성 공통 부분은 수신기 시계가 흡수한다. 없앨 오차가 거의 없으니 잡음 증폭만 남는다.
- IF 코드 DGNSS 가 이득을 보려면 1000 km 이상 기선이나 전리층 폭풍일이 필요하다. 이중 주파수의 실제 이점은 위상 평활화(Hatch)·RTK 모호정수에서 나온다.

### 7.15 다중 GNSS RTK (`mode = "rtk"`, `systems = ["G", "E"]` 등, 2026-12-18)

#### 7.15.1 측정 모델과 상태 ([meas_model_rtk.m](../src/modes/meas_model_rtk.m), [state_map.m](../src/estimators/state_map.m), [rtk_amb.m](../src/rtk/rtk_amb.m))
- **이중차분은 같은 시스템 안에서만 만든다.** 시스템마다 기준 위성을 하나씩 고른다. 이전 epoch의 기준 위성을 쓸 수 있으면 유지하고, 아니면 그 시스템에서 이동국 고도각이 가장 높은 위성을 고른다. 위성이 2개 미만인 시스템은 DD를 만들지 않는다.
  `DD_s = (φ_r^s − φ_b^s) − (φ_r^ref(sys(s)) − φ_b^ref(sys(s)))`
  - 이유: 시스템이 다르면 수신기 쪽 위상·코드 지연(시스템 간 Bias)이 달라 DD에서 소거되지 않는다. 시스템 간 DD를 쓰려면 그 Bias를 따로 추정하거나 보정해야 한다.
  - 기준 위성이 시스템마다 다르므로 DD 변환 행렬 `D`의 각 행에 기준 위성(`ref`)을 따로 기록한다([rtk_fix.m](../src/rtk/rtk_fix.m)의 `mi.ref`).
- 모호정수 상태는 `systems`에 넣은 시스템의 위성·주파수에만 만든다(위성 번호 구간 G 1–32, E 60–95, C 96–158, J 159–168).
- 사이클 슬립 검출(GF, MW, LLI)과 SD 전리층 상태는 위성마다 그 위성의 주파수 쌍으로 계산한다([detect_slip.m](../src/rtk/detect_slip.m), [rtk_ion.m](../src/rtk/rtk_ion.m)).
- **GLONASS는 RTK에서 막아 둔다.** FDMA라 위성마다 파장이 달라 DD 모호정수가 정수가 되지 않고, 수신기 채널 간 위상 Bias(IFB)도 있다. RTKLIB `glomodear`에 해당하는 처리가 필요하다.
- **수신기 안테나 보정**(`rtk.ant_corr`)은 위성마다 자기 시스템의 ANTEX 항목(G01/G02, E01/E07, J01/J02, C02/C06 등)을 쓴다(7.15.2d). 항목이 없는 시스템은 가장 가까운 GPS 주파수 값으로 대신하고 경고한다.

#### 7.15.2 검증: SEJN→CNJU 18.3 km, CHWN→PUSN 34.8 km (2026-12-01, 30 s)
- 신호: GPS C1C+C2W (L1/L2), Galileo C1X+C7X (E1/E5b). 기본 설정 (`ar_subset = "full"`, `fix_res_thres = 4`, `iono = "auto"`).
- 오고정: 그 실행의 고정해 중앙값에서 수평 > 5 cm 또는 높이 > 10 cm. NGII 대비 3D > 15 cm인 경우도 따로 셌다.
- nb = 고정에 넘어간 DD 모호정수 수(중앙값).

| 기선 | 경우 | 위성 수 | nb | fix (비율) | 오고정 | 고정해 RMS E / N / U [mm] |
|---|---|---|---|---|---|---|
| SEJN→CNJU | G 정지 | 7.5 | 12 | 1883 (65.4%) | 0 | 5.0 / 3.5 / 4.9 |
| | G+E 정지 | 13.8 | 24 | 1131 (39.3%) | 0 | 3.6 / 2.3 / 4.8 |
| | G 이동 | 7.5 | 12 | 2086 (72.4%) | 3 | 8.7 / 9.9 / 25.9 |
| | G+E 이동 | 13.8 | 24 | 1242 (43.1%) | 0 | 7.0 / 7.0 / 19.5 |
| CHWN→PUSN | G 정지 | 7.5 | 12 | 1344 (46.7%) | 0 | 3.3 / 2.3 / 9.2 |
| | G+E 정지 | 14.1 | 24 | 583 (20.2%) | 0 | 3.0 / 1.7 / 9.2 |
| | G 이동 | 7.5 | 12 | 920 (31.9%) | 4 | 6.3 / 10.9 / 22.8 |
| | G+E 이동 | 14.1 | 24 | 459 (15.9%) | 0 | 5.8 / 7.7 / 23.0 |

- **고정하면 G+E가 더 정확하다.** 수평 RMS가 G 대비 14~30% 작고, 이동 모드 오고정이 0이다.
- **하지만 G+E의 fix 수가 G의 40~60%다.** 원인은 ratio 검정의 차원 효과로 본다.
  - ratio = s₂/s₁(두 번째 / 최적 후보의 잔차제곱합)은 모호정수 수가 늘수록 1에 가까워진다. 차원이 크면 최적 후보 근처에 경쟁 후보가 많아지기 때문이다.
  - G는 nb ≈ 12, G+E는 ≈ 24(최대 34)인데 임계값은 똑같이 3이다. 같은 float 정밀도에서 G+E가 통과하기 어렵다.
  - LAMBDA 탐색 중단(반복 상한 10,000)은 이 실험에서 0번이었다. 탐색 한계는 원인이 아니다.
  - 해결책 후보: 차원에 맞춰 임계값을 바꾸는 고정 실패율 ratio 검정(FF-RT, Verhagen & Teunissen). 다음 과제로 남긴다(11절).
- 같은 기준선에서 시스템 내부 DD 구조(모든 고정 DD의 위성과 기준 위성이 같은 시스템, epoch마다 시스템당 기준 위성 하나)와 G·E 동시 고정(G+E 정지 fix epoch의 100%)은 `test_rtk_multi`에서 확인한다.

#### 7.15.2a QZSS (`systems = ["G", "J"]`, 2026-12-19)
- QZSS는 GPS와 묶지 않고 별도 시스템으로 기준 위성을 잡는다(RTKLIB 2.4.3도 같음). QZSS는 L2W가 없으므로 신호는 L1 C1C + L2C(`signals.J = ["C1C", "C2X"]`).
  - GPS와 한 그룹으로 묶으면 기준 위성이 하나 줄지만, GPS L2W와 QZSS L2C 사이의 수신기 위상 Bias(1/4 사이클 차이 가능)를 확인해야 해서 하지 않았다.
- CHWN→PUSN 34.8 km, 2880 epoch, 기본 설정:

| 모드 | 조합 | 위성 수 | nb | fix | 오고정 | 첫 fix | 고정해 RMS E / N / U [mm] | float 수평 RMS |
|---|---|---|---|---|---|---|---|---|
| 정지 | G | 7.5 | 12 | 1344 | 0 | 5 ep | 3.3 / 2.3 / 9.2 | 2.6 cm |
| | G+J | 10.1 | 16 | 934 | 0 | 1 ep | 3.5 / 2.2 / 8.9 | 2.0 cm |
| | G+E | 14.1 | 24 | 583 | 0 | 1 ep | 3.0 / 1.7 / 9.2 | 1.9 cm |
| | G+E+J | 16.6 | 28 | 368 | 0 | 1 ep | 3.2 / 1.8 / 9.4 | 1.8 cm |
| 이동 | G | 7.5 | 12 | 920 | 4 | 57 ep | 6.3 / 10.9 / 22.8 | 4.9 cm |
| | G+J | 10.1 | 16 | 719 | 7 | 1 ep | 6.4 / 10.5 / 24.6 | 3.8 cm |
| | G+E | 14.1 | 24 | 459 | 0 | 1 ep | 5.8 / 7.7 / 23.0 | 3.3 cm |
| | G+E+J | 16.6 | 28 | 300 | 0 | 1 ep | 6.5 / 7.7 / 24.4 | 3.0 cm |

- 고정한 모든 epoch에서 QZSS DD가 함께 고정됐다. QZSS는 고도각이 높아 float 수평 오차가 20~25% 줄고, 이동 모드 첫 fix가 28분에서 즉시로 빨라진다.
- 하지만 모호정수 4개(QZSS 2~3기)를 더했을 뿐인데 fix가 정지 30%, 이동 22% 줄고, G+J 이동 오고정이 4 → 7개다. ratio 차원 효과(7.15.2)로 보이며, QZSS 신호·수신기 차이(L2C, NetR9/Alloy) 때문인지는 이 자료로 가르지 못했다.
- 기본은 `systems`에 `"J"`를 넣을 때만 쓴다.

#### 7.15.2b BeiDou B1I+B3I 첫 시험 (2026-12-19, 원인은 7.15.2c)
- **CHWN→PUSN B1I+B3I에서 전리층 상태를 추정하면 거의 고정되지 않는다** (정지 fix: C 6, G+C 4, G 단독 1344). float 해는 정상이다(C 수평 2.4 cm).
- 원인 좁히기 (C 단독 정지, fix / 후반 ratio 중앙값):

| 경우 | fix | ratio | 판단 |
|---|---|---|---|
| B1I 단일 | 1399 | 9.8 | 주파수별 정수는 맞음 (관측·파장·반 사이클 문제 아님) |
| B3I 단일 | 1102 | 5.5 | 〃 |
| B1I+B3I, 전리층 끔 | 1047 | 4.3 | 정상 고정 |
| B1I+B3I, 전리층 추정 (35 km 기본) | 6 | 1.03 | **여기서만 무너짐** |
| 〃 + GEO(C01–C05) 제외 | 482 | 1.9 | GEO가 크게 기여 |
| G+C, GEO 제외 | 154 | 1.2 | G 단독보다 훨씬 적음 |
| 〃 + 부분 AR (`success_rate`) | 167 | | 효과 없음 |

- LAMBDA 최적·두 번째 후보의 차이는 대부분 **한 위성의 (B1I, B3I) 모호정수를 함께 +1** 한 방향이다. 이 방향은 경사 전리층이 거의 흡수해 위상에 남는 차이가 `γ λ₁ − λ₂`뿐이다. 이 값은 두 주파수가 가까울수록 작다.

| 조합 | `γ λ₁ − λ₂` |
|---|---|
| BeiDou B1C+B2a | 8.7 cm |
| BeiDou B1I+B2a | 8.3 cm |
| Galileo E1+E5b | 7.6 cm |
| BeiDou B1I+B2I/B2b | 7.3 cm |
| GPS L1+L2 | 6.9 cm |
| **BeiDou B1I+B3I** | **5.4 cm** |

  - 경쟁 후보의 절반 이상이 정지궤도 C01이었다. GEO는 기하가 변하지 않아 다중경로가 평균되지 않는다.
  - (2026-12-20 수정) 처음에는 B3I의 가까운 주파수가 주원인이라고 봤으나, 아래 CHNG 시험에서 **주원인은 GEO·IGSO 위성**으로 밝혀졌다. 주파수 간격은 부차적이다.
- **RTKLIB 2.4.3 b34와 같은 조건으로 비교할 수 없다.** RTKLIB은 BeiDou 둘째 주파수로 B2I(대역 7)만 쓰고 B3는 주파수 자리 밖이다. `l1+2+3`, `-CL2I -CL6I`로 돌려도 잔차 파일에서 BeiDou 2·3번 주파수는 모두 미사용이었다 → BeiDou를 B1I 단일로 처리. 결과: C·G+C 전리층 추정 fix 0, C 전리층 끔 1839.
- 자료 한계: PUSN(NetR9)은 B1I/B3I만, CHWN(Alloy)은 B1C·B2a·B2b도 기록한다. 두 관측소 공통은 B1I+B3I뿐이다.

#### 7.15.2c BeiDou GEO·IGSO 원인과 대책 (`rtk.bds_geo_igso_ar`, 2026-12-20)
- 자료: CHNG(Leica GR50, 모든 BeiDou 신호, NGII 고시 좌표 = 헤더 좌표)를 이동국으로 추가. CHWN→CHNG 38.3 km, 정지, 전리층 추정 자동(켜짐). 기준 좌표는 GPS 정지 fix 중앙값.
- **위성군·신호 분리 (C 단독, fix / 오고정):**

| 경우 | fix | 모호정수 수 | 판단 |
|---|---|---|---|
| B1I+B3I 전체 | 4 | 24 | 고정 안 됨 |
| B1I+B3I, BDS-3만 | 1437 / 5 | 10 | BDS-2 위성 쪽이 원인 |
| B1I+B2b (BDS-3만 송출) | 1563 / 0 | | |
| B1C+B2a (BDS-3만 송출) | 1171 / 0 | | 주파수 간격이 넓어도 BDS-3끼리는 정상 |
| B1I+B3I, GEO 제외 | 877 / 0 | 16 | |
| 대조: GEO 유지, BDS-3 MEO 12기 제외 | 4 | 16 | **같은 모호정수 수에서 GEO가 갈라 놓음 → 차원 효과 아님** |
| B1I+B3I, BDS-2만 | 0 | 12 | |
| B1I+B3I, BDS-2만, GEO 제외 | 406 / 12 | 6 | BDS-2라서가 아니라 GEO라서 |

- **float 모호정수 Bias 진단:** 전리층을 끈 실행의 고정 정수(위치 정상 epoch)를 참값으로, 전리층 추정 실행의 float DD 모호정수 오차 b = â − N 을 위성별로 봤다 (CHNG 15 443개, PUSN 18 996개).
  - 모든 위성에서 (λ₂b₂)/(λ₁b₁) = 1.45–1.55 ≈ γ = (f_B1I/f_B3I)² = 1.515, 상관 1.00. 위상 L_f = ρ − γ_f I + λ_f N_f 에서 전리층 상태 오차 e 가 모호정수로 새면 λ₁b₁ = e, λ₂b₂ = γe 이므로 **오차 전부가 전리층 상태 오차**다.
  - 필터 σ ≈ 0.1 cycle인데 실제 오차 RMS는 GEO 1.3–1.7 cycle(z RMS ≈ 15), IGSO·MEO 0.5–1.2 cycle(z RMS 4–8) → 필터가 과신한다. GEO C01은 하루 내내 b₁ ≈ +2 cycle(DD 전리층 약 0.4 m).
  - 기준 위성(주로 BDS-2 IGSO C06·C08)의 오차가 그 시스템의 모든 DD에 공통으로 더해진다 (PUSN에서 +0.8–1.0 cycle).
- **코드 다중경로 실측 (MP 조합, 고도각 ≥ 15°):** 크기는 모델 σ(eratio 100)의 0.2–0.7배로 작다. 대신 **상관 시간이 길다**: GEO 17분(CHWN C01 224분), BDS-2 IGSO 9분, BDS-3 MEO 6분, GPS 1.5분(CHWN). 전리층과 "모호정수의 같은 방향 변화"를 가르는 정보는 코드뿐인데, 필터는 30 s 코드를 독립으로 보아 √(τ/Δt)배 과신한다. GEO는 기하가 변하지 않아 같은 오차가 계속 남는다. (호 안에서 변하지 않는 상수 다중경로는 MP로 보이지 않는다.)
- **대책 비교 (C 단독 정지, fix / 오고정, CHNG · PUSN):**

| 대책 | CHNG | PUSN |
|---|---|---|
| 없음 | 4 | 6 |
| GEO 코드 분산 ×10 / ×100 / ×10⁴ | 89 / 201 / 203 | 16 / 16 / 16 |
| 부분 AR `success_rate` | 9 | 28 / 4 |
| `ar_max_std` 0.15 (σ를 과신하므로 GEO가 걸러지지 않음) | 124 | 101 |
| GEO·IGSO 측정에서 제외 (`exclude`) | 1419 / 0 | 187 / 67 (위성 3.8개) |
| **GEO·IGSO는 쓰되 모호정수는 float 유지 (`float`)** | **1501 / 0** | **1841 / 0** |

- **채택: `rtk.bds_geo_igso_ar = "float"` (기본).** 전리층 상태를 추정하는 epoch에만, BeiDou GEO(C01–C05, C59–C63)·IGSO(C06–C10, C13, C16, C38–C40)를 고정 대상과 기준 위성에서 뺀다 (`bds_geo_igso.m`, `run_rtk` 4d). 측정에는 그대로 쓴다.
  - 고정해 위치는 MEO의 고정 모호정수가 정한다. GEO·IGSO의 전리층·다중경로 Bias는 float 모호정수가 흡수해 위치로 새지 않는다. GEO·IGSO는 float 해의 기하·수렴과 위성이 적은 상황을 받친다 (PUSN처럼 BDS-3가 적게 보이면 `exclude`는 위성 3.8개로 무너진다).
  - 전리층을 추정하지 않는 단기선·단일 주파수에서는 GEO·IGSO도 정상 고정되므로 적용하지 않는다. `"exclude"`(측정에서도 뺌), `"fix"`(비교용)도 고를 수 있다.
- **검증 (저장소 코드, fix / 오고정 / 3D > 15 cm, 고정해 RMS E/N/U mm):**

| 경우 | CHWN→CHNG | CHWN→PUSN |
|---|---|---|
| C 정지 `fix` → `float` | 4 → 1501 / 0 / 0 (4.1 3.6 8.5) | 6 → 1841 / 0 / 0 (4.2 3.2 7.6) |
| G 정지 (참고) | 637 / 0 | 1344 / 0 |
| G+C 정지 `fix` → `float` | 0 → 119 / 0 | 4 → 867 / 0 (3.3 1.9 4.0) |
| C 이동 `float` | 1022 / **17** / 0 | 1330 / **53** / **24** |
| G+C 이동 `float` | 107 / 0 | 785 / 0 |

- **남은 문제:**
  - **C 단독 이동은 오고정이 많다.** PUSN에서는 고정 모호정수가 4개뿐이라 ratio 검정이 약하다(차원 효과의 반대). 최소 모호정수 수(`ar_min_amb` 3) 조정이나 시스템별 검증 강화가 필요하다. 이동 측위에서는 G+C를 권한다(오고정 0).
  - G+C 정지가 G 단독보다 적다(차원 효과, FF-RT 과제). CHNG는 GPS 자체가 약하다(GR50 GPS 코드 0.1 m지만 상관 시간 21분, 수신기 평활로 추정).
  - BDS-3 MEO도 상관 시간 약 6분이고 float Bias(0.3–1 cycle)가 남는다. 코드 분산을 위성군별 상관 시간에 맞추는 일반 보정(코드 전용 `err_corr`)은 별도 과제로 남긴다.
  - **CHNG 높이 (2026-12-21, 판단 보류):** CHNG 비교 좌표가 다른 관측소와 출처가 달랐다. CHWN·PUSN은 gnssdata.or.kr "계산된 좌표"를 썼는데, CHNG만 예전에 받은 다른 좌표(높이 +14.1 cm 차이)를 썼다. 같은 출처의 좌표로 환산하면 높이 차이는 보정 없음 +141 mm, 헤더 안테나(LEIAR25.R4) −6 mm, 사이트 정보 안테나(Zephyr Geodetic 2) +73 mm다. 그런데 사이트의 안테나 정보가 RINEX 헤더와 달라서, 어느 안테나가 맞는지 확인할 수 없다. 그래서 CHNG는 절대 높이 검증에 쓰지 않는다(fix 수·오고정 비교에는 영향 없음).

#### 7.15.2d 다중 GNSS 수신기 안테나 보정 (`rtk.ant_corr`, 2026-12-21)

- **바꾼 것:** 안테나 보정값을 위성마다 자기 시스템의 ANTEX 항목에서 읽는다. ANTEX 주파수 코드는 "시스템 문자 + RINEX 3 대역 번호"라 신호 계획에서 바로 정해진다(GPS G01/G02, Galileo E01/E07, QZSS J01/J02, BeiDou C02/C06). 전에는 첫 시스템의 주파수로 GPS 항목(G01/G02/G05)만 찾아서, 다른 시스템에도 GPS 값을 썼고(E5b·B3I에 GPS L2 값) BeiDou가 첫 시스템이면 멈췄다.
  - 같은 안테나(TRM59800 SCIS)라도 천정 보정값이 B3I −160.2 mm, GPS L2 −164.1 mm, E5b −166.9 mm로 다르다.
  - 그 시스템 항목이 없는 안테나(GPS만 보정된 오래된 항목): 주파수가 가장 가까운 GPS 항목으로 대신 쓰고 경고한다(RTKLIB도 GPS 값으로 채운다). GPS 항목도 없으면 에러.
- **안테나 종류 지정:** `rtk.ant_type_rover`, `rtk.ant_type_base` (예 `"TRM57971.00 NONE"`, 비우면 RINEX 헤더 값). 헤더 안테나 정보가 실제 설치와 다를 때 쓴다. 안테나 높이(ΔH/E/N)는 헤더 값을 그대로 쓴다. RTKLIB 비교 설정(`write_rtklib_conf`)에는 반영되지 않으므로 경고한다.
- **시험 (CHWN 기준국, 정지, 2026-12-01):**

  | 이동국 | 시스템 | `none` fix / 높이 | `pco_pcv` (헤더 안테나) fix / 높이 | `pco_pcv` (Zephyr 2 지정) fix / 높이 |
  |---|---|---|---|---|
  | PUSN (같은 안테나) | C | 1841 / +16.3 mm | 1840 / +18.4 mm | – |
  | PUSN | G+C, C+G | 867 / +13.6 mm | 871 / +15.5 mm | – |
  | PUSN | G+E / G+J | 583 / 934 | 585 / 939 | – |
  | CHNG (다른 안테나) | G | 637 / +0.5 mm | 850 / −146.7 mm | 807 / −67.3 mm |
  | CHNG | C | 1501 / +1.1 mm | 1614 / −149.4 mm | 1587 / −69.1 mm |
  | CHNG | G+C | 119 / +0.1 mm | 232 / −147.9 mm | 204 / −69.0 mm |

  모든 조합이 실행되고 오고정은 0이다(CHNG `pco_pcv` 헤더 안테나의 ">15 cm"는 −15 cm 일정 Bias 때문이고, 중앙값 기준 오고정은 0). 안테나가 다른 CHNG에서 보정을 켜면 fix가 늘어나므로(G 637 → 850, C 1501 → 1614) 보정 자체는 관측과 맞게 작동한다. 표의 CHNG 높이는 출처가 다른 좌표 기준이라 절대 높이 검증에는 쓰지 않는다(위 남은 문제, 판단 보류).
- **영기선 시험: 안테나 정보가 위치에 정확히 반영되는지** (`test_ant_zero_baseline`, 2026-12-21)
  - 다른 안테나 기선은 사이트 정보 확인이 어렵고(CHNG), RTKLIB 2.4.3이 시스템별 ANTEX 값을 쓰는지도 소스로 확인하지 못해 비교 기준으로 쓸 수 없다. 그래서 정답을 미리 아는 시험을 따로 만들었다.
  - 방법: 이동국 = 기준국 = CHWN 같은 파일(실제 기선 0, 실제 안테나 TRM59800.00 SCIS). 이동국 안테나만 LEIAR25.R3 LEIT로 지정하고 `ant_corr = "pco"`로 풀면, 위상중심이 같아야 하므로 `r̂ − r = off_b − off_r`(주파수별 PCO + 안테나 높이)가 정확한 기대값이다. 기대값은 `read_antex`를 거치지 않고 ANTEX 원문을 따로 읽어 만든다.
  - 결과 (단일 주파수, 고정해 중앙값, 3시간 360 epoch 모두 fix):

    | 신호 (ANTEX 항목) | 측정 E / N / U [mm] | 기대 E / N / U [mm] |
    |---|---|---|
    | GPS L1 (G01) | −0.79 / 0.74 / −74.38 | −0.79 / 0.74 / −74.33 |
    | GPS L2 (G02) | −0.16 / 0.75 / −40.68 | −0.16 / 0.75 / −40.65 |
    | Galileo E5b (E07) | 0.07 / 0.68 / −39.18 | 0.07 / 0.68 / −39.15 |
    | BeiDou B1I (C02) | −1.62 / 1.14 / −69.30 | −1.62 / 1.14 / −69.26 |
    | BeiDou B3I (C06) | 0.03 / 0.27 / −40.39 | 0.03 / 0.27 / −40.36 |
    | 헤더 ΔH +0.1 m (종류 같음) | 0.00 / 0.00 / −100.06 | 0 / 0 / −100.00 |

    모두 0.1 mm 이내다. E07, C02, C06은 GPS 값과 달라서, 시스템마다 자기 주파수 항목을 쓴다는 것이 위치 해에서 확인된다. 하루 전체로 돌려도 같았다(Galileo E1, G+J 포함).
  - 한계: 이 두 안테나의 E01, J01, J02는 GPS 값과 숫자가 같아 이 시험으로는 시스템을 구별할 수 없다. PCV는 고도각마다 달라 정확한 기대값이 없어 보지 않는다(`test_antex`에서 함수 단위 확인).
  - 이중 주파수는 기대값(두 주파수 평균)과 약 2 mm 다르다(G −59.70 vs −57.49 mm). 일부러 틀린 안테나 때문에 L1·L2가 다른 위치를 원하고, 모호정수 과정잡음(`prn_amb`)이 사이클 단위라 파장이 긴 L2의 영향이 약해진 타협이다. 역산한 L1:L2 가중비가 파장비와 같고(G 1.30 vs 1.28, C 1.26 vs 1.23), `prn_amb = 0`이면 평균과 0.04 mm(G, C) 이내로 맞는다. 안테나 정보가 맞는 실제 측위에서는 이런 불일치가 없다.

#### 7.15.2e RTKLIB 2.4.3 b34와 비교: 다중 GNSS 이중 주파수, BeiDou 단일 주파수 (2026-12-21)

- **방법:** 같은 cfg에서 `write_rtklib_conf`로 RTKLIB 설정을 만들고, 우리 결과와 시각을 맞춰 비교했다(저장소 밖 스크립트). 2026-12-01 하루 30 s, 안테나 보정 없음.
  - 오고정 = 고정해 중앙값 대비 수평 > 5 cm 또는 수직 > 10 cm인 epoch.
  - 위치 차이 = 같은 epoch 두 해의 3D 차이.
- **검증 1: 이중 주파수 G / G+E / G+J / G+E+J** (G L1+L2 C1C/C2W, E E1+E5b C1X/C7X, J L1+L2 C1C/C2X, 정지, 전리층 `auto`)

  | 기선 | 시스템 | fix 우리 / RTKLIB | 오고정 | 실수해 위치 차이 50% / 95% [mm] | 둘 다 fix 위치 차이 50% / 95% [mm] |
  |---|---|---|---|---|---|
  | CHWN→PUSN 34.8 km | G | 1344 / 1130 | 0 / 0 | 1.7 / 18.4 | 1.6 / 4.0 |
  | | G+E | 583 / 325 | 0 / 0 | 1.4 / 7.9 | 1.2 / 3.7 |
  | | G+J | 934 / 712 | 0 / 0 | 1.5 / 15.1 | 1.3 / 4.3 |
  | | G+E+J | 368 / 146 | 0 / 0 | 1.2 / 7.3 | 1.2 / 3.7 |
  | SEJN→CNJU 18.3 km | G | 1883 / 2105 | 0 / 0 | 3.9 / 15.1 | 3.2 / 7.7 |
  | | G+E | 1131 / 1648 | 0 / 0 | 3.2 / 13.7 | 1.4 / 5.8 |

  - 평균 위성 수는 0.1개 이내로 같다. RTKLIB 잔차 파일에서 E5b, QZSS L2도 95~98% 사용됐다. 같은 신호 조합끼리 비교한 것이다.
  - 측정 모델과 필터는 RTKLIB과 mm 수준으로 일치한다. 시스템을 더하면 fix가 줄어드는 차원 효과는 RTKLIB도 같다.
  - 18 km에서 RTKLIB fix가 더 많은 것(특히 G+E, 약 500 epoch)은 11절의 "18 km L2/E5b 고정해 잔차"와 같은 문제로 보인다(원인 미확인).
- **검증 2: 단일 주파수 C (B1I, C2I) / G (L1, C1C) / G+C**, CHWN→PUSN, 전리층 상태 없음(양쪽 off, 이때는 GEO·IGSO도 전 위성 AR)

  | 경우 | fix 우리 / RTKLIB | 오고정 | 실수해 위치 차이 50% / 95% [mm] | 둘 다 fix 위치 차이 50% / 95% [mm] | fix 높이 평균 [mm] |
  |---|---|---|---|---|---|
  | C 정지 | 1399 / 1839 | 1 / 0 | 47.6 / 324.4 | 21.8 / 46.1 | 62 / 36 |
  | G 정지 | 1559 / 1690 | 1 / 0 | 36.3 / 245.5 | 12.7 / 35.1 | 50 / 36 |
  | G+C 정지 | 758 / 874 | 0 / 0 | 19.7 / 86.2 | 9.4 / 25.3 | 50 / 37 |
  | C 이동 | 1589 / 1892 | 28 / 37 | – | 0.9 / 4.1 | 42 / 40 |
  | G+C 이동 | 857 / 993 | 0 / 0 | – | 0.8 / 3.4 | 42 / 41 |

  - 이동 모드는 둘 다 fix인 epoch에서 1 mm 안으로 일치한다 → 단일 주파수 측정 모델(BeiDou 궤도·시계, 이중차분)은 같다.
  - C 단독 이동의 오고정은 RTKLIB에도 있다(37개). 35 km 단일 주파수 BeiDou의 한계로 본다.
- **두 프로그램의 처리 절차:** 측정 모델, 가중, 상태 구성(SD 모호정수), LAMBDA·ratio, `continuous`는 같게 했다. 다음은 다르다(7.9.8, 10절):
  - 초기 위치: 우리 코드 DGNSS / RTKLIB SPP
  - 이상치: 우리 5σ 게이팅 + w-검정 + 거부된 위상 행의 모호정수 재시작 / RTKLIB 사전 잔차 > 30 m만 제외
  - 슬립(단일 주파수): 둘 다 LLI 중심. GF·MW는 이중 주파수에서만 쓴다. (RTKLIB Doppler 검출 사용 여부는 소스로 확인하지 않음)
  - 고정 대상과 판정: 우리 이번 epoch에 쓰인 위상 행 + 고정해 잔차 검사(4σ) / RTKLIB 활성 모호정수 전체, ratio만
  - 이동 동역학: 우리 WNA / RTKLIB 매 epoch SPP 재설정
- **이슈 (미해결, 기록만 하고 넘어감):**
  1. **단일 주파수 정지 위치 차이:** 35 km 전리층 무시 단일 주파수 정지에서 고정해가 RTKLIB과 1~2 cm 다르고, 높이는 우리가 1~3 cm 높다. 이동 모드와 이중 주파수(전리층 추정)에서는 mm로 맞는다.
     - 추정 원인: 남은 DD 전리층 잔차를 우리는 게이팅·재시작으로 버리고 RTKLIB은 모호정수·위치가 흡수한다. 정지 모드는 하루 정보를 한 위치 상태에 쌓으므로 이 이력 차이가 위치에 남는다.
     - 확인 방법(미실행): 우리 쪽 게이팅을 느슨하게 하고 `reset_on_reject`와 고정해 잔차 검사를 꺼서 RTKLIB 절차에 맞춘 뒤 차이가 줄어드는지 본다.
  2. **fix 수:** 전리층 무시 설정(단일 주파수, 18 km 이중 주파수)에서 RTKLIB보다 8~31% 적다. 7.9.6의 "4~22% 적음"과 같은 문제다. 고정해 잔차 검사와 위상 행 재시작이 후보이고, 위 1의 실험으로 함께 확인할 수 있다. 전리층을 추정하는 35 km 이중 주파수에서는 우리가 더 많다.
  3. **비교 도구 주의:** PowerShell 백그라운드에서 `rnx2rtkp … 2>$null`로 실행하면 진행 메시지(stderr) 경로가 막혀 처리 중간에 멈출 수 있었다(CPU 거의 0, 출력 파일이 더 이상 늘지 않음). `Start-Process -RedirectStandardError <파일>`로 바꾸자 사례당 5~11 s로 끝났다.

#### 7.15.3 품질 검사 기여도 (각 검사를 하나씩 끈 실험, 2026-12-17)
고정 경로의 검사 다섯 가지를 하나씩 끄고 fix 수 / 오고정을 비교했다. 기준은 모두 켠 기본 설정이다.

| 끈 검사 | SEJN→CNJU G 정지 | G+E 정지 | G 이동 | G+E 이동 | SUWN→ANSG G 이동 (전리층 추정) |
|---|---|---|---|---|---|
| (기본: 모두 켬) | 1883 / 0 | 1131 / 0 | 2086 / 3 | 1242 / 0 | 1429 / 0 |
| 고정해 잔차 검사 (`fix_res_thres`) | 2043 / 0 | 1223 / 0 | 2150 / 4 | 1296 / 0 | 1430 / 0 |
| 위성별 w-검정 | 1932 / 0 | 1278 / 0 | 2080 / 2 | 1415 / 0 | 1592 / 9 |
| 거부 행의 모호정수 재시작 (`reset_on_reject`) | 1818 / 0 | 1158 / 0 | 2064 / 1 | 1317 / 0 | 1652 / 25 |
| 혁신 게이트 | 1896 / 0 | 1114 / 0 | 2087 / 3 | 1242 / 0 | 1429 / 0 |
| epoch NIS 검정 | 1884 / 0 | 1131 / 0 | 2105 / 3 | 1270 / 0 | 1429 / 0 |
| 모두 끔 | 2222 / 0 | 1563 / 0 | 2264 / 7 | 1648 / 1 | 1544 / 19 |

- 검사를 끄면 fix 수는 늘지만 오고정이 생긴다. 특히 **w-검정과 재시작이 오고정을 막는다**(SUWN→ANSG 이동 9개, 25개).
- 정지 모드에서 w-검정·재시작을 끄면 오고정은 없지만 고정해 높이 RMS가 4.9 → 12~19 mm로 나빠진다(잘못된 위상이 float에 남아서).
- CHWN→PUSN은 어떤 검사를 꺼도 fix가 3% 이내로만 바뀐다.
- → 다섯 검사를 모두 기본으로 켜 둔다.

#### 7.15.4 고정해 잔차 임계값 (`fix_res_thres`, 2026-12-17)

| 임계값 | SEJN→CNJU G 정지 | G+E 정지 | G 이동 | G+E 이동 |
|---|---|---|---|---|
| 3σ | 1588 / 0 | 928 / 0 | 1993 / 3 | 1080 / 0 |
| **4σ (기본)** | **1883 / 0** | **1131 / 0** | **2086 / 3** | **1242 / 0** |
| 5σ | 1986 / 0 | 1191 / 0 | 2122 / 4 | 1282 / 0 |
| 검사 안 함 | 2043 / 0 | 1223 / 0 | 2150 / 4 | 1296 / 0 |

- 5σ로 풀면 fix가 +2~5%지만 G 이동에서 오고정이 1개 는다. **4σ를 유지한다.** 35 km 기선(CHWN→PUSN, SUWN→ANSG)은 임계값과 무관했다.
- **4σ에 걸리는 행은 거의 모두 18 km 기선의 두 번째 주파수(L2/E5b) 위상이다** (G 정지 160개 중 158개, 코드 0개). 고정 epoch 최대 정규화 잔차의 95% 분위는 18 km에서 3.5~4.4σ, 35 km에서 1.5~1.9σ다.
  - 18 km는 `iono = "auto"`에서 전리층 상태가 꺼지는 기선(20 km 미만)이다. 이중차분 전리층 잔차가 원인일 수 있지만 **검증하지 않았다.** 다중경로, L2 반코드리스 추적 품질도 후보다.
  - 짧은 기선에서 전리층을 상태로 추정하는 것은 모델을 약하게 하므로 해결책으로 보지 않는다. 다음에 다룰 때는 고정 epoch의 기하무관(L1−L2) DD 위상으로 전리층을 직접 보고, 원인이면 확률 모델(기선 길이 비례 위상 분산 등)로 처리한다(11절).

#### 7.15.5 부분 모호정수 결정 (`ar_subset`, [lambda_ils.m](../src/rtk/lambda_ils.m), [rtk_fix.m](../src/rtk/rtk_fix.m))
**방법** (`ar_subset = "success_rate"`):
1. 먼저 전체 집합으로 LAMBDA와 ratio 검정을 한다. 통과하면 그대로 쓴다. **전체 고정이 실패한 epoch에서만** 부분 고정을 시도한다.
2. LAMBDA 역상관(Z 변환) 공간의 조건부 분산 D_i로 bootstrapping 성공률을 계산한다.
   `P_s = Π_i [2Φ(1/(2√D_i)) − 1] = Π_i erf(1/(2√(2D_i)))`
   - 역상관 공간에서 D_i는 뒤쪽일수록 작게(정밀하게) 정렬된다. 뒤에서부터 성분을 더해 가며 `P_s ≥ ar_subset_p0`(0.999)를 만족하는 가장 긴 꼬리를 고른다.
3. 그 꼬리 블록(L, D의 하위 블록)으로 탐색하고 ratio 검정(같은 `ar_ratio`, 같은 `ar_min_amb`)을 한다.
4. 고정되는 것은 원래 DD 모호정수가 아니라 **정수 조합** `T·a`다. `T = round(Z(:, k:n)ᵀ)`이고, Z가 단위모듈(unimodular)이라 T도 정수 행렬이다.
5. 조건부 해: `D_k = T·D`로 두고 `x̌ = x − P D_kᵀ Q_k⁻¹ (D_k x − ň)`, `Q_k = D_k P D_kᵀ`.
- 고정해 잔차 검사는 전체 고정과 똑같이 한다.
- `ar_mode = "continuous"`에서는 고정이 필터로 돌아가지 않는다. 그래서 float 경로가 같고, 전체 고정이 된 epoch는 `full`과 `success_rate`에서 결과가 비트 단위로 같다.
- `ar_subset = "elevation"`은 고도각이 낮은 위성(모든 주파수)을 하나씩 빼며 재시도한다. 흔히 쓰이는 단순한 방식이라 **비교용**으로만 넣었다.

**합성 검증:** 수렴한 모호정수 20개 + 수렴하지 않은 4개(24차원)를 2000번 만들었다. 전체 고정은 ratio를 0번 통과했고, 부분 고정은 2000번 모두 20개 조합을 올바르게 고정했다.

**실데이터** (fix / 오고정, 2026-12-01 30 s, 오고정은 `full` 실행의 고정해 중앙값 기준):

| 기선 | 경우 | `full` | `success_rate` 0.999 | `success_rate` 0.99 | `elevation` (비교용) |
|---|---|---|---|---|---|
| SEJN→CNJU 18 km | G 정지 | 1883 / 0 | 1883 / 0 | | 2599 / 0 |
| | G+E 정지 | 1131 / 0 | 1131 / 0 | | 2423 / 0 |
| | G 이동 | 2086 / 3 | 2086 / 3 | | 2760 / 11 |
| | G+E 이동 | 1242 / 0 | 1242 / 0 | | 2622 / 7 |
| CHWN→PUSN 35 km | G 정지 | 1344 / 0 | 1831 / 0 | 1558 / 1 | 2879 / 0 |
| | G+E 정지 | 583 / 0 | 672 / 0 | | 2872 / 0 |
| | G 이동 | 920 / 4 | 1404 / 8 | 1147 / 6 | 2827 / 202 |
| | G+E 이동 | 459 / 0 | 527 / 0 | | 2873 / 0 |
| | G+J 정지 | 934 / 0 | 1202 / 0 | | |
| | G+J 이동 | 719 / 7 | 1007 / 7 | | |
| | G+E+J 정지 | 368 / 0 | 426 / 0 | | |
| | G+E+J 이동 | 300 / 0 | 348 / 0 | | |
| SUWN→ANSG 35 km | G 정지 (전리층 추정) | 1917 / 0 | 2334 / 0 | | |
| | G 이동 (전리층 추정) | 1429 / 0 | 1739 / 1 | | 2589 / 58 |

- **35 km 정지에서 fix +22~36%, 오고정 0이다.** CHWN→PUSN G 정지에서 부분 고정 487 epoch의 조합 수 중앙값은 11/12다.
- **18 km에서는 한 번도 작동하지 않았다.** 성공률로는 전체 집합이 선택될 만큼 float가 정밀한데 ratio가 3을 넘지 못한다. 모델 분산이 실제 오차보다 작다는 신호로 보이며, 7.15.4의 L2 잔차 문제와 같은 원인으로 추정한다(미검증).
- **이동 모드에서는 오고정이 는다** (CHWN→PUSN 4 → 8, SUWN→ANSG 0 → 1, NGII 대비 > 15 cm 4개). 고정 개수가 줄면 ratio 검정이 쉬워지는데 임계값이 그대로라 상대적으로 느슨해진다. 대신 이동 모드 첫 고정 시간은 CHWN→PUSN에서 28분 → 1.5분으로 줄었다.
- **다중 시스템의 차원 효과는 되돌리지 못한다.** G+J는 +29~40%(이동 오고정 7개로 `full`과 같음), G+E+J는 +16%에 그친다(부분 고정 48~58 epoch). 부분 AR을 켜도 G 1831 > G+J 1202 > G+E+J 426 순서는 그대로다. 부분 집합도 같은 ratio 임계값 3을 넘어야 하기 때문으로 보며, 차원에 맞춘 임계값(FF-RT)이 더 직접적인 해결책이다. 부분 고정 epoch가 섞이면 고정해 수평 RMS가 약간 커진다(G+J 정지 4.1 → 4.8 mm).
- `p0 = 0.99`는 0.999보다 fix가 적고 오고정이 많다. 성공률 하한을 낮추면 덜 정밀한 성분까지 들어가 ratio 검정에서 더 자주 떨어지는 것으로 본다(확인하지 않음).
- `elevation`은 fix가 거의 100%지만 이동 모드 오고정이 7~202개다. 비교용으로만 둔다.
- 실행 시간은 모드 사이에 의미 있는 차이가 없었다(하루 26~63 s).
- **기본값은 `full`**로 둔다. `success_rate`는 정지 측량용 선택 옵션이다. 이동 모드의 오고정은 FF-RT와 함께 다시 평가한다.

#### 7.15.6 미지정수 결정 옵션 구조 (GUI 대비)
옵션을 서로 독립인 세 축과 검증 조건으로 나눴다. GUI에서는 축마다 하나의 선택 상자가 되고, 고급 항목은 접어 둔다.

| 축 | 설정 | 값 |
|---|---|---|
| 사용 여부 | `ar_enable` | true / false |
| 고정 정수를 쓰는 방식 | `ar_mode` | `continuous` / `fix_and_hold` |
| 고정 범위 | `ar_subset`, `ar_subset_p0` | `full` / `success_rate` / `elevation` |
| 검증 | `ar_ratio`, `ar_min_amb`, `fix_res_thres` | 3, 3, 4 |
| 고급 | `ar_elmask_deg`, `ar_min_lock`, `ar_max_std`, `bds_geo_igso_ar` | |

- 예전의 `ar_mode = "off"`는 `load_config`에서 오류를 내고 `ar_enable = false`를 쓰라고 안내한다.
- GUI 프리셋 후보: 권장(기본값) / RTKLIB 호환 / 보수적 / 사용자 정의. 프리셋별 값은 GUI를 만들 때 정한다.

### 7.16 GUI ([gnss_gui.m](../gnss_gui.m))
`gnss_gui` 또는 `gnss_gui('config/sejn_spp_lsq.json')`로 연다. 기본 MATLAB의 `uifigure`만 쓴다.

- **계산은 하지 않는다.** 화면 값을 JSON으로 쓰고 `main_run`과 같은 함수(`load_config` → `run_positioning` → `write_outputs`)를 부른다. 저장한 설정을 `main_run`으로 돌리면 같은 해가 나온다.
- **항목 표:** 화면 항목은 [gui_fields.m](../src/gui/gui_fields.m)의 표에서 만든다. 표에 한 줄을 더하면 화면에 나온다.
- **바꾼 항목만 저장한다** ([gui_apply.m](../src/gui/gui_apply.m)). 화면에 없는 고급 설정은 연 파일의 값을 유지한다. 이동국 기준 좌표를 바꾸면 옛 출처(`ref_label`)는 지운다.
- **설정 창:** 옵션은 `설정` 버튼으로 여는 창(탭: 측위 방식, 위성과 신호, 보정과 검사)에서 고른다. 서로 맞지 않는 항목은 고를 수 없다(단일 주파수면 코드 하나, 이중이면 코드 두 개짜리만; LSQ면 EKF 이동 모델 잠금; 이중 주파수 DGNSS면 전리층 칸을 잠그고 `무전리층 조합으로 소거`로 표시). 이동국 기준 좌표와 기준국 좌표도 `측위 방식` 탭에 넣는다. `확인`을 눌러야 적용되고 `취소`하면 모두 되돌린다. 설정 파일 불러오기·저장도 이 창에 있다. 본 창에는 입력 파일, 출력 파일(체크 상자로 저장할 파일 선택, `output.sol_csv` 등에 해당), 현재 설정 요약만 둔다.
- **좌표 입력:** X, Y, Z 또는 위도·경도·타원체고(m)로 넣고 버튼으로 변환한다. 위도·경도는 DD(소수 도, decimal degrees)와 DMS(도분초)를 버튼으로 바꾸며, 입력은 두 표기를 모두 읽는다(남위·서경은 앞에 `-`). 저장은 항상 ECEF이다. 변환 버튼은 보이는 형식만 바꾸므로 여러 번 눌러도 좌표가 달라지지 않는다.
- **DGNSS 입력:** 측위 방식을 DGNSS로 바꾸면 본 창에 기준국 관측 파일 칸이, 설정 창의 `측위 방식`에 기준국 좌표 칸(RTK도 같음)이, `보정과 검사`에 전리층(자동·Klobuchar·안 함), 자동 기준 거리, 대류권, 기준국 시간차 한도(`dgnss.*`)가 나온다. 위성 쪽 코드 Bias가 차분으로 없어지므로 단일 주파수에서 L2·L5 등 다른 대역의 코드도 고를 수 있다(SPP는 안 됨). `require_phase`, `err_bl`, `if_var_factor`는 화면에 없고 연 파일의 값을 쓴다.
  - **입력 실수 확인:** 기준국 좌표의 오차는 이동국 위치에 그대로 더해진다. 그래서 두 좌표 사이의 기선 길이를 실행 전에 요약에 보여 주고, 기준국 파일이나 좌표를 넣는 즉시 파일 헤더의 근사 좌표([read_rinex_approx.m](../src/io/read_rinex_approx.m))와 견주어 100 m 넘게 다르면 본 창의 현재 설정과 설정 창에 `[알림]`으로 보여 준다(100 m 이내의 좌표 오차는 찾을 수 없다). 이 비교([base_xyz_check.m](../src/engine/base_xyz_check.m))와 기준국 관측의 시각이 겹치는지는 실행한 뒤에도 확인해 로그와 요약에 알린다. 기준국 정보는 `_meta.json`의 `base`에 남는다(기선 길이, 실제로 적용된 전리층 보정 포함).
- **정지 측위와 이동 측위** (`motion`, 설정 창의 `측위 방식` 탭):
  - **정지 측위:** 그림과 표의 오차는 모두 `측위한 위치 − 이동국 기준 좌표`다. 이동국 기준 좌표(`data.ref_type`)는 `직접 입력` 또는 `측위해의 평균 좌표`에서 고른다. 직접 입력을 골랐는데 좌표가 비어 있으면 평균 좌표를 쓰고 그 사실을 알린다.
  - **평균 좌표의 한계:** 흩어진 정도(정밀도)만 알 수 있다. 해가 한쪽으로 치우친 양은 평균에도 들어가 보이지 않으므로 정확도로 읽으면 안 된다.
  - **이동 측위:** 시각마다 정답이 달라 좌표 하나로 정확도를 계산할 수 없다. 이동국 기준 좌표 칸을 잠그고 정확도 표를 비우며, 첫 위치를 원점으로 한 위치 변화와 수평 궤적([draw_track.m](../src/analysis/draw_track.m))을 그린다. EKF 이동 모델(`ekf`, `rtk`, `ppp`의 `dynamics`)도 이동으로 고정한다. 정지 측위에서는 `dynamics`를 바꾸지 않는다(정지한 수신기로 이동 모델을 시험할 수 있게).
  - **불러온 결과와 비교:** 모든 결과에 지금 설정의 이동국 기준 좌표 하나를 쓴다. 평균 좌표와 첫 위치는 결과 A의 것을 A와 B 모두에 쓴다. 이동국 기준 좌표를 바꾸면 측위를 다시 하지 않고 바로 다시 계산한다. 그림 위의 `[알림]` 줄에 이동국 기준 좌표에서 각 결과의 평균 위치까지의 거리를 보여 주고, 100 m가 넘으면 빨간 글씨로 알린다.
- **RTK 설정:** 옵션을 바꿔 가며 처리해 볼 수 있게 `rtk.*` 47개 중 33개와 `ekf.*`·`weight.*` 8개를 화면에 둔다. RTK에서만 `미지정수`, `사이클 슬립`, `필터` 탭이 더 나온다.
  - **이동 모델:** `이동국 상태`를 정지 측위로 고르거나 정지 측위인 채로 RTK를 고르면 `rtk.dynamics`가 정지로 바뀐다. 직접 이동으로 되돌릴 수 있고, 설정 파일을 열 때는 파일의 값을 그대로 쓴다(`default.json`의 기본값은 이동).
  - **잠금:** 다른 선택 때문에 결과에 영향이 없는 칸은 잠근다(예: GF를 고르면 MW 배수, 고정을 끄면 미지정수 옵션, 단일 주파수면 GF 임계값·MW 배수·LLI 확인).
  - **바꾼 옵션 표시:** 기본값과 다른 처리 옵션은 설정 창에서 파란 굵은 글씨로, 본 창 요약에서 `변경`으로 보인다. `기본값으로` 버튼은 처리 옵션만 되돌리고 파일, 좌표, 측위 방식, 신호는 그대로 둔다.
  - **안테나 모델 파일:** 수신기 안테나 보정을 켤 때만 본 창에 칸이 나오고, 그때만 파일이 있는지 확인한다.
  - **화면에 없는 것:** MW 통계(`slip_mw_sig_*`, `slip_mw_min_n`, `slip_mw_tau_s`), LLI 확인의 세부값, `err_corr_static_s`·`err_corr_kin_s`, `ar_min_lock`, `ar_max_std`, `max_gap`, `min_sats`, `ant_type_*`. 연 파일의 값을 쓴다.
- **PPP 설정:** `ppp.*` 19개 중 16개와, RTK와 함께 쓰는 사이클 슬립(`rtk.slip_*`, `max_out_s`)·관측 오차(`weight.*`)·필터 검사(`ekf.*`) 항목을 화면에 둔다. 미지정수는 실수해로만 풀어서 `미지정수` 탭이 없다.
  - **입력 파일:** 정밀궤도(SP3, 필수, 여러 개), 정밀시계(CLK), 코드 Bias(BIA), 안테나 모델(ANTEX). 끈 보정의 파일 칸은 숨기고 확인하지도 않는다. CLK나 BIA를 비우면 그대로 측위하고 결과에 [알림]을 남긴다. CLK가 없으면 5분 간격 SP3 시계를 직선 보간하므로 이동 모델에서는 오차가 커진다(SUWN 하루, 12~24시간 3D RMS: 정지 6 → 3 mm, 이동 모델 20 → 88 mm, 최대 0.42 m). 그래서 이동 모델일 때만 알림에서 30초 CLK 파일을 넣도록 권한다.
  - **잠금:** 정지 위치 잡음은 정지 모델에서만, 이동 위치 σ는 이동 모델에서만, 시스템 간 Bias는 위성 시스템이 둘 이상일 때만 바꿀 수 있다.
- **진행 표시와 중지:** 실행 중에는 위쪽 줄에 단계(방송궤도력 읽기, 이동국 관측 파일 읽기, 신호 확인, 측위, 결과 저장; RTK에서 안테나 보정을 켜면 안테나 모델 읽기, PPP는 정밀궤도·시계 읽기)와 비율, 측위 단계의 남은 시간이 나오고 `실행`이 `중지`로 바뀐다. 중지하면 결과 파일을 만들지 않고 보던 결과를 그대로 둔다. 실행은 누른 시점의 설정으로 끝까지 가므로 그동안 탭이나 설정을 바꿔도 된다. `run_positioning(cfg, prog)`가 epoch마다 `prog(단계, i, n)`를 부르고, 중지는 `prog`가 내는 오류로 처리한다. 계산에는 관여하지 않아 해는 `main_run`과 같다.
- **결과 불러오기** ([read_result.m](../src/io/read_result.m)): 저장한 `_sol.csv`, `_res.csv`, `_meta.json`을 읽어 측위 없이 바로 그린다. 세 파일이 모두 필요하고, 서로 다른 실행의 파일이 섞이면 오류로 알린다. 네 가지 측위 방식 모두 된다. 2026-12-25 이전에 저장한 RTK·PPP 결과에는 코드·위상 구분이 없어 다시 실행해야 한다.
- **요약 탭의 너비:** 창을 키워도 결과 하나는 800픽셀, 비교는 한쪽에 560픽셀까지만 늘어난다. 표의 열이 너무 벌어지면 한 줄을 눈으로 따라가기 어렵기 때문이다.
- **분석 구간** ([cut_result.m](../src/analysis/cut_result.m)): 결과 줄 아래에 시작과 종료를 날짜(년-월-일)와 시:분:초(GPST)로 넣고 `적용`을 누르면, 그 구간의 epoch만으로 모든 그래프와 통계(오차, 유효 해, 위성 수, DOP, 고정률, 평균 좌표, PPP 추정값, 잔차·SNR, 슬립 개수)를 다시 계산한다. `전체 시간`은 처음부터 끝까지로 되돌린다.
  - 측위를 다시 하지 않는다. 해는 처음부터 이어서 필터링한 값이므로 그 구간만 따로 측위한 결과와는 다르다.
  - 수렴 시간과 처리 시간은 처음부터 잰 값이라 바뀌지 않는다. 저장한 결과 파일도 늘 전체 시간의 값이다.
  - 일부만 보고 있으면 구간 옆의 글, 그래프 제목, 요약 글에 적는다. A와 B에는 같은 구간을 쓰고, 새 결과를 넣어도 구간을 지킨다. 새 결과가 다른 날의 자료면 같은 시각을 쓰고, 그 구간에 해가 없으면 전체 시간으로 되돌리고 로그에 적는다.
  - 결과를 보는 방법이라 설정 파일에는 저장하지 않는다. 가로축만 확대하던 그래프 설정의 시각 범위(`plot.time`)는 화면에서 뺐다.
- **여러 날의 결과** ([time_axis.m](../src/analysis/time_axis.m)): 관측 파일과 방송궤도력을 날마다 하나씩 함께 넣으면 이어서 처리하고, 처음에는 전체 기간을 보여 준다. 가로축의 눈금은 그날의 시각이고, 자정에는 세로선을 긋고 눈금에 날짜를 적는다. 나흘이 넘으면 눈금에 날짜만 적는다. 구간을 고르면 그 안에 있는 날짜만 보인다.
  - 방송궤도력이 여러 개면 레코드를 합쳐 중복을 없애고, Klobuchar 계수는 그날 파일의 값을 쓴다([iono_coef.m](../src/models/iono_coef.m)).
  - 여러 날의 PPP는 정밀시계(CLK)와 코드 Bias도 날마다 하나씩 함께 넣는다. 시계는 시각 순으로 잇고(파일 사이가 비면 보간하지 않음), 코드 Bias는 그날 파일의 값을 쓴다([osb_at.m](../src/ppp/osb_at.m)). 정밀궤도나 정밀시계가 관측 기간을 다 담지 못하면 알린다.
  - 자정에는 정밀시계의 기준이 바뀐다. CODE 최종 제품(2026-334~336)의 SP3에서 같은 시각(24:00과 다음 날 00:00)의 시계를 비교하면, 위성에 공통인 차이는 1~13 cm, 그것을 뺀 위성별 차이는 표준편차 GPS 약 1 cm, Galileo 2~3 cm이다. 공통 부분은 수신기 시계가 흡수하고 위성별 차이는 위치에 남는다. 미지정수를 다시 시작하면 몇 시간을 다시 수렴해야 하므로 이어서 쓴다.
  - 실측 (DAE2 2026-12-01~02, GPS, 30초 CLK와 코드 Bias 두 개씩; 참값이 없어 튐과 드리프트만 봄): 자정의 위치 변화는 정지 0.002 cm, **이동 모델 3.2 cm**(평소 중앙값 1.2 cm, 최대 5.5 cm), 자정 전후 10분 평균의 차이는 이동 모델 상하 −2.5 cm. 이틀 동안의 기울기는 정지 0.3 cm/일 이내, 이동 모델은 불확실도와 비슷한 크기다. SP3의 5분 시계로는 이동 모델이 10 cm 넘게 튄 곳이 102번, 30초 CLK로는 0번이다.
- **PPP 시계열의 세로축:** 전체 시간을 볼 때는 처음 1시간을 뺀 오차에 맞춘다. 전체에 맞추면 수렴 전의 수십 cm 오차 때문에 수렴 뒤의 mm~cm 변화가 한 줄로 보인다. 범위를 벗어난 값의 개수를 적고, 그래프 설정에서 E·N·U 범위를 직접 정하면 그 값을 쓴다.
- **RTK 결과 화면:** 고정해(q = 1)와 실수해(q = 2)를 나눠 보여 준다. 해가 고정해인지는 [fix_split.m](../src/analysis/fix_split.m) 한 곳에서 정한다.
  - **요약:** 고정해와 실수해의 epoch 수와 비율(전체 epoch 기준), 고정 후 잔차 검사로 거부한 epoch 수, 재시작한 미지정수 수를 적는다. 성분별 통계표에는 고정해와 실수해를 합친 전체 epoch의 통계(`전체 East` 등) 아래에 고정해만의 통계(`고정해 East` 등)를 덧붙이고, 비교표에는 `고정해 [%]` 열이 생긴다. `_meta.json`에는 `summary.ar`로 남는다.
  - **시계열, 수평 산점도, 수평 궤적:** 고정해는 진하게, 실수해는 옅게 그린다. 색은 A와 B의 구분에 그대로 쓴다. 오차타원과 그림에 적는 RMS는 두 해를 모두 쓴 값이다. 수렴 전의 큰 오차 때문에 cm 크기의 해가 한 줄로 보이지 않도록, 자동 세로축은 값의 99.5%가 들어가는 범위로 정하고 벗어난 개수를 적는다([robust_range.m](../src/analysis/robust_range.m)).
  - **미지정수 탭** ([draw_ambiguity.m](../src/analysis/draw_ambiguity.m), RTK 결과가 있을 때만): ratio(로그 축)와 임계값, 고정 대상과 고정한 미지정수의 수, 재시작한 미지정수의 누적 수. ratio가 임계값을 넘어도 고정해 잔차 검사에서 거부되면 실수해다.
- **PPP 추정값 탭** ([draw_ppp.m](../src/analysis/draw_ppp.m), PPP 결과가 있을 때만): 3D 오차(로그 축, 10 cm·5 cm 선), 천정 대류권 총지연, 수신기 시계, 시스템 간 Bias(시스템이 둘 이상일 때, 평균을 뺀 변화. 범례에 `Galileo − GPS`처럼 어느 차이인지와 평균을 적으며, 평균은 분석 구간의 값으로 요약 표와 같음). 이동 측위는 정답이 없어 3D 오차 대신 필터가 추정한 3D σ를 그린다. 수신기 시계와 Bias의 절대값은 정밀시계 제품의 기준에 따라 달라진다. 값은 `_sol.csv`의 `ztd_m`, `zwd_m`, `n_amb`, `n_init`, `isb_<시스템>_m` 열에 남고, 이 열이 없는 예전 결과는 다시 실행해야 보인다.
  - **수렴 시간** ([converge_time.m](../src/analysis/converge_time.m)): 3D 오차가 10 cm(5 cm) 아래로 내려가 자료 끝까지 계속 머물기 시작한 때까지, 첫 epoch부터 걸린 시간. 잠깐 내려간 것은 세지 않고, 머문 시간이 1시간보다 짧으면 수렴으로 보지 않는다. 이동국 기준 좌표를 직접 넣은 정지 측위에서만 계산하며, 요약과 `_meta.json`의 `summary.ppp`에도 남는다. 기준 좌표가 정확하지 않으면 해가 안정돼도 머물지 않는 것으로 나온다.
  - **요약의 추정 상태** ([ppp_est_lines.m](../src/analysis/ppp_est_lines.m)): 위치와 함께 추정한 천정 대류권 지연(습윤지연), 수신기 시계, 시스템 간 Bias의 평균과 표준편차(분석 구간의 값. 전체 시간이면 수렴 전도 들어간다). GUI의 요약 탭에는 수렴 시간과 함께 표로도 보여 주고, 비교할 때는 A와 B를 한 줄씩 적는다. 시스템 간 Bias가 둘 이상이면 자리가 좁아 습윤지연은 글에만 둔다([ppp_est.m](../src/analysis/ppp_est.m)). 표준편차는 시간에 따라 변한 크기이며 추정의 불확실도가 아니다. `_meta.json`의 `summary.ppp_est`에도 남는다.
  - **두 가지 Bias:** 위성 코드 Bias는 위성·신호마다 다른 값으로, Bias product(OSB)로 보정하고 추정하지 않는다. 시스템 간 Bias(ISB)는 수신기 안의 시스템별 지연 차와 위성 시계 기준의 차이로, 수신기마다 달라 위성용 product로는 알 수 없다. 그래서 Bias product를 써도 상태로 추정한다.
  - **예** (SUWN 2026-12-01, CODE 최종 제품, 정지): GPS 단독은 10 cm 0.17시간, 5 cm 1.32시간. GPS + Galileo는 0.17시간, 0.28시간.
- **시스템별로 보기:** 여러 시스템의 결과면 잔차·SNR 탭의 위성 목록에 'GPS 전체', 'Galileo 전체'처럼 시스템별 항목이 생긴다. 다 함께 그리면 점이 수만 개라 나중에 그린 시스템이 다른 시스템을 가리기 때문이다. 막대, 목록, 범례의 시스템 순서는 어디서나 G, E, J, C, R이다.
- **위성 하나의 고도각별 그림** ([draw_sat_elev.m](../src/analysis/draw_sat_elev.m)): 위는 뜨는 중과 지는 중을 나눈 산점도, 아래는 고도각 5° 구간별 RMS(SNR은 평균)와 같은 시스템 전체 위성의 비교다. 표본이 5개보다 적은 구간은 비워 둔다.
- **두 결과 비교** ([compare_results.m](../src/analysis/compare_results.m)): 비교 탭을 따로 두지 않는다. 그림 위의 `결과 A`가 보고 있는 결과, `결과 B`가 비교할 결과이고, B가 있으면 모든 탭이 둘을 함께 보여 준다.
  - **B 넣기:** 저장한 결과를 `불러오기`로 넣거나, `A ↔ B`로 지금 결과를 B로 옮긴다(A는 빈다). 그다음 실행하면 새 결과가 A에 들어와 비교된다. `비우기`는 화면에서만 비우고 결과 파일은 지우지 않는다.
  - **탭:** 시계열은 겹치기 또는 위치 차이 A − B, 산점도·잔차·SNR은 한 그래프에 겹치기(기본) 또는 나란히, 스카이플롯은 같은 시각의 A와 B를 나란히, 요약은 비교표(A, B, B − A. 결과가 하나면 한 줄)와 설정 차이, A, B 각각의 성분별 통계·요약 글. 겹친 잔차·SNR([draw_sat_compare.m](../src/analysis/draw_sat_compare.m))의 막대는 위성(또는 고도각 5° 구간)마다 두 개다. 위성 하나를 볼 때는 같은 시스템 전체 위성의 값을 선으로 겹친다. 뜨는 중과 지는 중은 나란히 볼 때만 나누고, 겹칠 때는 나누지 않는다. 두 결과의 점은 크기가 같고 섞어서 그린다.
  - **설정 차이** ([cfg_diff.m](../src/gui/cfg_diff.m)): 두 결과의 설정에서 값이 다른 항목만 요약 탭에 보여 준다. 화면에 없는 고급 설정도 키 이름으로 나온다. 출력 파일, 그래프 설정, 이동국 기준 좌표, 두 결과가 함께 쓰지 않는 묶음(예: SPP와 RTK를 비교할 때 `rtk.*`)은 뺀다.
  - **통계:** 둘 다 유효한 epoch만 쓴다.
  - **시간대가 겹치지 않는 비교는 버전 1에서 지원하지 않는다** ([align_days.m](../src/analysis/align_days.m)): A만 그리고 이유를 알림에 적는다. B는 자리에 남아 있어, A를 시간대가 겹치는 결과로 바꾸면 바로 비교된다. 일부만 겹치면 비교한다.
- **DOP 고르기:** 시계열 탭 위의 체크 상자로 GDOP·PDOP·HDOP·VDOP를 고른다. 결과가 하나면 그래프 설정의 `dop_lines`와 같은 값이고, 비교할 때는 따로 기억한다(처음에는 PDOP만). 비교 그림에서 색은 결과, 선 모양은 DOP 종류다.
- **관측 상태** ([obs_rows.m](../src/engine/obs_rows.m)): RTK·PPP의 SNR과 사이클 슬립, DGNSS 기준국의 SNR은 잔차와 따로 저장한다. 이중차분 잔차에는 기준 위성과 기준국의 행이 없고, 슬립을 확인하느라 뺀 위성도 없기 때문이다.
  - **SNR 탭** ([snr_table.m](../src/analysis/snr_table.m)): 상대측위에서는 이동국, 기준국, 이동국 + 기준국(결과가 하나일 때)을 고르고, SNR이 두 주파수 이상이면 주파수를 고른다. SPP·DGNSS는 첫 주파수만 저장한다. 관측 파일에 SNR(S 코드)이 없으면(예: CNJU3350.26o) 그 이유를 안내한다.
  - **실수해·고정해 잔차** (RTK): 잔차 탭에서 고른다(기본 실수해). 실수해는 필터가 쓰는 값이고, 고정해는 미지정수를 정수로 고정한 해의 잔차라 고정한 epoch만 그린다. 실수 미지정수는 위상 오차 일부를 흡수해 잔차가 작아 보인다: 2026-12-01 하루, L2 위상 RMS가 SEJN→CNJU 18 km에서 7.6 → 9.9 mm, SEJN→SUWN 86.5 km(전리층 추정)에서 3.5 → 3.6 mm. 코드 잔차는 거의 같다.
  - **스카이플롯의 기준 위성** (RTK): 이중차분의 기준 위성은 자기 잔차가 없으므로 `_res.csv`의 `ref` 열과 `_obs.csv`의 이동국 고도각·방위각으로 찾아 붉은 점(테두리는 시스템 색)으로 그린다. 배치는 이동국에서 본 것이다. `ref` 열이 없는 예전 결과에는 기준 위성이 나오지 않는다.
  - **사이클 슬립 탭** ([draw_slips.m](../src/analysis/draw_slips.m), RTK·PPP): 가로 시간, 세로 위성. 옅은 선은 관측한 구간, 점은 슬립 위치이고 색은 처음 걸린 검사(LLI, GF, MW, 신호 끊김)다. RTK는 위성마다 위 줄이 이동국, 아래 줄이 기준국이다. 검출된 위치이므로 실제로는 슬립이 아닌 것도 있을 수 있다(LLI 표시 등). A와 B는 나란히 그린다.
  - **위성 하나의 시계열:** 잔차와 SNR 그림에 슬립 시각을 세로선으로 긋는다([mark_slips.m](../src/analysis/mark_slips.m), 실선 이동국, 점선 기준국). `슬립` 체크 상자로 켜고 끈다. A와 B, 이동국과 기준국을 겹칠 때는 긋지 않는다.
- **고정한 세로축** ([plot_opts.m](../src/analysis/plot_opts.m)): 코드 잔차 ±3 m, 코드 RMS 0~1.5 m, SNR 20~60 dBHz. 자동 범위면 약한 위성도 칸을 꽉 채워 강한 위성과 비슷해 보이기 때문이다. 벗어난 값은 개수를 그림에 적는다. 그래프 설정에서 바꾸거나 비우면(자동) 된다.
- **그래프 설정:** `그래프 설정` 버튼으로 여는 창에서 축 범위(빈 칸 = 자동, `기본값으로` = 처음 값), 표시할 DOP, 선 굵기, 95% 타원 표시를 바꾼다. 측위를 다시 하지 않고 그림만 다시 그리며, 설정 파일을 저장하면 `plot`에 함께 남는다.
- **지금 되는 것 (2단계):** 설정 창, 설정 파일 불러오기·저장, SPP·DGNSS·RTK·PPP 항목, 실행, 그래프 일곱 가지(시계열, 수평 산점도, 위성별 잔차(전체 또는 위성 하나, 가로축은 고도각 또는 시간), 위성별 SNR(잔차 탭과 같은 위성·가로축), 스카이플롯(시각 이동·재생), 미지정수(RTK), 사이클 슬립(RTK·PPP)), 그래프 설정, 통계표, 그림 저장. PPP는 세부 항목이 아직 화면에 없어 연 파일의 값을 쓴다.
- **배포:** 소스로 배포한다.

### 7.7 모듈 테스트 요약 (`run_all_tests`, 48개)
| 테스트 | 확인 내용 |
|---|---|
| `test_time` | GPS week 2048 rollover, 2026-12-11 = week 2448 tow 432000, 왕복 오차 0 |
| `test_coord` | LLH↔ECEF 왕복 1.5e-8 m, ENU 회전 직교성, 방위각·고도각 |
| `test_config` | 기본값 병합, 잘못된 값 거부, SEJN 설정 가중치, 이동 측위의 이동 모델 고정, 기준 좌표 고르기 |
| `test_rinex_nav` | RINEX 2 ↔ 3 항법 413개 궤도력 교차검증 (상대차 ≤ 1e-11, TGD 4.8e-15 s) |
| `test_rinex_obs` | CRINEX 3 해제 손 검증, 2880 epoch, 2.11 왕복(연속 줄 포함), 코드-반송파 연속성 |
| `test_orbit` | 케플러 잔차 4e-16, 궤도반경, vis-viva, 상대론 항 최대 48 ns, Sagnac 33.6 m |
| `test_models` | Saastamoinen 천정 2.43 m, Klobuchar 야간 1.50 m(손계산 일치), RMS 2.50 → 0.96 m |
| `test_lsq_synthetic`, `test_spp_lsq_sejn` | 7.1, 7.2 |
| `test_ekf_synthetic`, `test_spp_ekf_sejn` | 7.1, 7.2 |
| `test_io` | CSV 왕복(위치 5e-5 m, 공분산 상대 2e-7), .pos 왕복, RTKLIB xyz/llh·UTC 형식 읽기 |
| `test_analysis` | 오차타원 포함률 95.16%, RTKLIB 짝짓기·누락 집계(가짜 RTKLIB 파일), 그림 생성 |
| `test_rtklib_sejn` | 7.3 (RTKLIB 결과 파일이 없으면 건너뜀) |
| `test_multistation` | 7.4 (SEJN·SUWN·CHWN, RTKLIB 결과가 없으면 건너뜀) |
| `test_noise_id`, `test_ekf_bias_synthetic`, `test_spp_ekf_bias_sejn` | 7.5 |
| `test_dgnss_basic`, `test_dgnss_rtklib` | 7.6 (NMF, 제로 기선, 6개 기선, RTKLIB DGPS 비교. RTKLIB 비교는 `iono = "none"`으로 고정) |
| `test_dgnss_ekf` | 7.6 DGNSS EKF: LSQ·EKF pv·EKF static 비교, NIS 검사, NEES·NIS |
| `test_bancroft` | 3.2 Bancroft 초기값: 합성 데이터 복원, 잡음에서 LSQ와 비교, SEJN 첫 epoch, init zero/bancroft 최종 해 동일 |
| `test_dgnss_iono` | 7.6 전리층 자동 보정: 기본값, 기선장 판정(auto 해 = none 또는 klobuchar 해와 정확히 일치), 임계값 사용자 설정, 190 km 효과 |
| `test_fde` | 7.8 FDE: 임계값·MDB, w-검정 항등식, 합성 오경보율·검출률·식별률, SEJN→CNJU LSQ/EKF none·wtest·raim, 6개 기선 × L1/IF |
| `test_dgnss_dual` | 7.6.1 주파수 선택·이중 주파수: IF 계수, 설정·헤더 오류, RINEX 2 위상 대체, 영기선, 충분성 판단과 해 없음 epoch(LSQ·EKF), RTKLIB DGPS 재현 비교(0.1 mm), 단일 vs 이중 정확도 |
| `test_lambda` | 7.9.4 LAMBDA: 전수 탐색과 같은 최적·두 번째 해, 정수 이동 불변, 16차원 GNSS형 문제. TU Delft 코드가 `external/`에 있으면 교차검증 |
| `test_snr_mask` | 7.9.10 SNR 마스크: 판정 규칙, SNR이 없는 파일의 알림, 가려진 동안의 슬립, SPP·DGNSS·RTK에서 기준보다 약한 위성을 쓰지 않음 |
| `test_slip` | 7.9.3 슬립 검출: 실데이터 오경보율(GF 99.9% < 0.05 m, MW < 0.1%), 합성 슬립 조합별 검출률, 단일 주파수·LLI·공백 |
| `test_rtk_float` | 7.9.6 합성 float: 수렴, NEES·NIS 일관성, LAMBDA 정수 = 참값, LLI 없는 슬립, 영기선 |
| `test_rtk_fix` | 7.9.6 합성 고정: 오고정 0, 고정률, continuous·hold, ratio 임계값, SEJN→CNJU 실데이터 |
| `test_antex` | 7.9.5 ANTEX 읽기(PCO·PCV 파일 값), 안테나 보정식, 7.15.2d 시스템별 항목 선택(G/E/J/C), GPS 항목 대체, 안테나 종류 지정. `data/antex/igs20.atx`가 없으면 건너뜀 |
| `test_rtk_rtklib` | 7.9.6 3개 기선 × 9개 경우 RTKLIB RTK 비교: 위치 일치, 높이 평균, 오고정, 전리층 추정·안테나 보정 효과 (RTKLIB 결과가 없으면 건너뜀) |
| `test_obs_concat` | 7.9.9 시간별 파일 이어 읽기: epoch·행 수, 1 s 간격, 순서 섞기·중복 파일, 다른 관측소 섞으면 오류, 30 s 일간 파일과 같은 시각 관측값 일치 |
| `test_rtk_1s` | 7.9.9 1 s RTK (SEJN→CNJU 정지): 오고정 0, 배수(정지 √30, 30 s 1, 이동 1), 1 s 기본 고정률 ≥ 30 s 솎음·RTKLIB 식 + 5%p, verify로 재시작 감소 (`data/raw/hourly`가 없으면 건너뜀) |
| `test_peph` | 7.10.1 SP3·CLK 읽기, 3일 이어 붙이기, 보간 정확도, CLK ↔ SP3 시계, 방송궤도 비교, 상대론 항 (`data/products`가 없으면 건너뜀) |
| `test_sat_ant` | 7.10.2 ANTEX 위성 항목, 태양 위치, 위성 좌표축, PCO 적용 전후 방송 − 정밀 반경 |
| `test_ppp_models` | 7.10.2 OSB 읽기·부호(실측), 달 위치(일식·월식), 고체조석 해석해, wind-up 해석해·실궤도 |
| `test_ppp` | 7.10.5 합성 PPP, SUWN 정지·동적 PPP vs IGS20, RTKLIB ppp-static 비교 |
| `test_multi_gnss` | 7.11 시스템·신호 계획, ISB 상태 배치, 위성 없는 시스템의 LSQ 처리, GEJ 궤도력(GPS 불변, I/NAV·AOD 규칙, SISA), Galileo vs CODE SP3, SEJN G/G+E LSQ·EKF, RTKLIB G+E 비교 |
| `test_beidou` | 7.12 B1I 신호 계획, BDT → GPST, 시계만 갱신한 레코드, 이웃 궤도력 겹침(GEO 회전식), GEO 위치, SEJN C/G+C/G+E+C LSQ·EKF, RTKLIB G+C·G+E+C 비교 |
| `test_glonass` | 7.13 G1 FDMA 위성별 주파수, UTC → GPST, 채널 번호, RK4 적분 왕복·이웃 궤도력 겹침, 동거리 선택 규칙, CODE SP3 비교, SEJN R/G+R/G+R+E+C LSQ·EKF, RTKLIB G+R·G+R+E+C 비교 |
| `test_dgnss_multi` | 7.14 CHWN→PUSN 다중 GNSS DGNSS: 6개 조합 정확도(시스템 추가마다 개선), 상대 ISB 안정성, RTKLIB DGPS 6개 조합 비교 (RINEX 3 관측·RTKLIB 결과가 없으면 건너뜀) |
| `test_rtk_multi` | 7.15 다중 GNSS RTK: SEJN→CNJU G/G+E 정지·G+E 이동, 시스템 내부 DD 구조(위성·기준 위성 같은 시스템, 시스템당 기준 위성 하나, G·E 동시 고정 ≥ 90%), 오고정 0, G+E 수평 RMS < G. CHWN→PUSN 부분 AR: 전체 고정 epoch가 `full`과 비트 단위로 같음, 부분 고정의 T 정수·조합 수 < nb, fix ≥ 1.2 × `full`, 오고정 0. CHWN→PUSN G+J: 시스템 내부 DD, QZSS DD 동시 고정 ≥ 90%, fix ≥ 800, 오고정 0. CHWN→PUSN G+E+J(세 시스템): 시스템 내부 DD, G·E·J 동시 고정 ≥ 90%, fix ≥ 300, 오고정 0. CHWN→PUSN C B1I+B3I: `bds_geo_igso` 위성 목록, `float`에서 고정 DD에 GEO·IGSO 없음, fix ≥ 1000이고 `fix` 모드의 10배 이상, 오고정 0 (관측 파일이 없으면 건너뜀) |
| `test_ant_zero_baseline` | 7.15.2d 영기선(CHWN 같은 파일, 앞 3시간): 이동국 안테나를 LEIAR25.R3 LEIT로 지정했을 때 고정해 이동 = ANTEX 원문 PCO 차(G01, G02, E07, C02, C06, 0.2 mm 이내), 헤더 ΔH +0.1 m → U −100 mm. 고정률 ≥ 90% (ANTEX·관측 파일이 없으면 건너뜀) |
| `test_gui` | 7.16 화면 값 ↔ 설정 변환, 모든 설정 파일을 열어 저장해도 같음, 바꾼 항목만 저장, 잘못된 입력 안내, GUI 해 = `main_run` 해 (SPP, DGNSS), 기준국 입력 실수 안내, 기준 좌표(직접 입력·평균)와 이동 측위 |
| `test_gui_rtk` | 7.16 RTK 설정 탭과 잠금, 기본값으로, RTK 중지, 고정해·실수해의 비율과 통계, 미지정수 탭, 두 RTK 결과 비교, PPP 실행과 저장 |
| `test_gui_ppp` | 7.16 PPP 입력 파일 칸, 설정 탭과 잠금, 저장, 코드 Bias 자동, 측위 중지, 코드 Bias 파일 없는 측위, 정밀시계 파일이 없을 때의 알림, 수렴 시간, PPP 추정값 탭과 저장·불러오기, 분석 구간 |
| `test_ppp_days` | 7.16 여러 날의 PPP: CLK·코드 Bias 파일 여러 개, 제품이 모자랄 때의 알림, 자정을 넘는 이틀 PPP (DAE2, SP3 시계) |
| `test_gui_days` | 7.16 이틀치 자료: 방송궤도력 두 파일, 날짜로 고르는 분석 구간, 자정을 넘는 가로축, 시간대가 겹치지 않는 결과는 비교하지 않음 |

---

## 8. 오차 원인 메모 (결과 해석용)

### 8.1 C1C 의사거리와 TGD: P1-C1 코드 Bias
- 방송 위성시계(af0, af1, af2)는 L1/L2 **P(Y)** 무전리층 조합 기준이다. TGD는 그 기준을 **L1 P(Y)** 로 옮겨 준다: `dts_L1 = dts − TGD`
- 이 프로그램이 쓰는 **C1C(C/A)** 는 L1 P(Y)와 위성마다 다른 코드 Bias(**P1-C1 DCB**, 수십 cm 이하)를 가진다.
- 1단계에서는 이 Bias를 보정하지 않으므로, 위성별 상수 Bias로 잔차에 남는다.
- **RTKLIB과 비교할 때:** RTKLIB 단독측위도 DCB 파일을 주지 않으면 조건이 같으므로, 이 Bias는 비교 결과에 영향을 주지 않는다.
- **기준 좌표와 비교할 때:** 이 Bias가 위치 오차에 섞여 들어간다. 개선하려면 CODE P1C1 DCB 보정 옵션을 추가한다(향후 과제).
- **PPP에서는** CODE OSB(Bias-SINEX)로 보정한다(7.10.2). SPP·DGNSS에는 아직 적용하지 않았다.

### 8.2 NEES와 NIS가 경계를 벗어나는 원인
경계를 벗어날 때는 필터 구현 오류인지 모델 불일치인지 구분해야 한다. 구현 검증은 합성 데이터 테스트(7.1)가 맡는다.

1. **시간상관 오차**
   - 대상: Klobuchar 잔여 전리층 오차(보정률 약 50%), 대류권 모델 잔차, 다중경로
   - 이 오차들은 수십 분~수 시간 동안 상관되는데, 필터는 측정잡음을 백색잡음으로 가정한다.
   - 결과: static처럼 과정잡음이 작은 필터는 NEES ≫ 3이 된다.
2. **모델링하지 않은 위성별 Bias:** P1-C1 코드 Bias, 방송 궤도·시계 오차(SISRE 수십 cm~1 m)
3. **R 오지정:** RTKLIB 가중 모델은 경험식이다. SEJN에서는 epoch별 잡음 기준으로 과대평가되어 NIS/m ≈ 0.01이다.
4. **기준 좌표 오차:** 헤더 근사좌표의 오차가 NEES 분자에 그대로 들어간다. 정밀 좌표로 다시 계산해야 한다.

### 8.3 RTKLIB 2.4.3의 위성별 Bias 처리 (소스 확인, 2026-12-11)
GitHub `tomojitakasu/RTKLIB` 브랜치 `rtklib_2.4.3`의 `pntpos.c`, `ppp.c`, `rtkpos.c`를 직접 읽고 정리했다. `satposs`와 기본 설정값은 확인하지 않았다.

| 모드 | 위성별 Bias 처리 | Bias 상태 |
|---|---|---|
| **단독측위** (`pntpos.c`) | 보정과 분산만 쓴다. 보정은 `prange()`에서 한다: GPS는 `P1 − TGD`, DCB 파일이 있으면 C1→P1 (`nav->cbias`). 남는 오차는 `rescode()`의 분산 항으로 처리한다: `varerr + vare(URA) + ERR_CBIAS² + (0.5·I)² + (0.3/(sin el+0.1))²` | **없음**. epoch마다 독립인 반복 LSQ이고, 이전 해는 초기값으로만 쓴다 |
| **PPP** (`ppp.c`) | 정밀궤도·시계와 DCB로 보정한다. 위성별 **경사 전리층**을 상태로 추정한다 (`IONOOPT_EST`, 랜덤워크) | 의사거리 Bias 상태는 **없음**. 전리층과 반송파 모호정수(phase bias)만 위성별 상태 |
| **RTK** (`rtkpos.c`) | 이중차분으로 위성 쪽 공통 오차(궤도, 시계, 코드 Bias)를 소거한다 | **없음**. 전리층 상태만 선택 사항 (`IONOOPT_EST`) |

**결론:**
- RTKLIB은 어떤 모드에서도 위성별 의사거리 Bias를 상태로 추정하지 않는다.
- 단독측위는 Bias를 "보정할 수 있는 것은 보정하고, 남은 것은 R의 분산으로 크게 잡는" 방식이다. 이 프로그램의 기준선(LSQ, 백색잡음 R의 EKF)이 이 방식과 같다.
- 7.5의 위성 Bias 상태는 RTKLIB에 없는 **확장 실험**이다.

---

## 9. 데이터

### 9.1 사용 중인 파일 (`data/raw/daily/`, `data/rtklib/`)
- `data/rtklib/sejn_spp_rtklib.conf`: RTKLIB 설정 (`write_rtklib_conf`로 생성)
- `data/rtklib/sejn_spp.pos`: RTKLIB 2.4.3 b34 단독측위 결과 (xyz, GPST week/tow)

| 파일 | 내용 |
|---|---|
| `SEJN00KOR_R_20263350000_01D_30S_MO.crx` | SEJN(세종) 관측. RINEX 3.04 Hatanaka 압축, 30 s, 2026-12-01(DOY 335) 하루 |
| `SUWN3350.26o`, `CHWN3350.26o` | SUWN(수원)·CHWN(창원) 관측, RINEX 2.11, 30 s, 같은 날. 사용자 제공 (국토지리정보원) |
| `SUWN3350.26n`, `CHWN3350.26n` | 두 관측소의 GPS 항법 (RINEX 2.11). 측위에는 공통 BRDC를 쓰고, 이 파일들은 보관용 |
| `ANSG3350.26o`, `CNJU3350.26o`, `PUSN3350.26o` | ANSG(안성)·CNJU(청주)·PUSN(부산) 관측, RINEX 2.11, 30 s, 같은 날. 사용자 제공. DGNSS 이동국으로 사용 |
| `CHWN00KOR_R_20263350000_01D_{30S_MO,MN}.rnx`, `PUSN00KOR_R_...` | CHWN·PUSN 관측·항법, RINEX 3.05 (BeiDou B1I 포함). 사용자 제공 (국토지리정보원). 다중 GNSS DGNSS(7.14)용 |
| `CHNG00KOR_R_20263350000_01D_{30S_MO,MN}.rnx` (GOJE·GOSG도 같은 형식) | CHNG(Leica GR50, BeiDou 전 신호), RINEX 3.04, 30 s. 사용자 제공 (국토지리정보원). BeiDou GEO·IGSO 진단(7.15.2c)용 |
| `data/rtklib/chwn_pusn_r3_dgps_<조합>*.{conf,pos}` | RTKLIB 2.4.3 다중 GNSS DGPS (조합 g, c, gc, ge, gec, grec). 생성 방법은 [test_dgnss_multi.m](../tests/test_dgnss_multi.m) 머리 주석 |
| `data/rtklib/<기준국>_<이동국>_dgps*.{conf,pos}` | RTKLIB 2.4.3 DGPS 설정·결과 (`rnx2rtkp -k conf -o pos 이동국.obs 기준국.obs BRDC`). `_dgps_dual*`은 L1+L2 IF(`dual-freq`) |
| `data/rtklib/<기준국>_<이동국>_rtk_<경우>*.{conf,pos}` | RTKLIB 2.4.3 RTK 설정·결과. 경우 목록과 생성 명령은 [rtk_rtklib_cases.m](../tests/rtk_rtklib_cases.m) |
| `data/antex/igs20.atx` | IGS 절대 안테나 모델 (ANTEX 1.4, 62 MB). RTK 안테나 보정용 |
| `BRDC00IGS_R_20263350000_01D_MN.rnx` | IGS 통합 방송궤도력 (RINEX 3.04, 다중 GNSS). **측위와 RTKLIB 비교에 사용** |
| `brdc3350.26n` | GPS 방송궤도력 (RINEX 2). 2 ↔ 3 교차검증용 |
| `data/raw/hourly/{SEJN,SUWN,CNJU,ANSG,CHWN,PUSN}335{a,b,c}.26O` (`.26N`) | 6개 관측소 1 s 관측(RINEX 2.11), 2026-12-01 00·01·02시 GPST 각 1시간(3,600 epoch). 사용자 제공(국토지리정보원). 수신기·안테나는 일간 파일과 같다 |
| `data/rtklib/<경우>_1s.pos` | RTKLIB 2.4.3 1 s 결과 (`rnx2rtkp -k <경우>_rtklib.conf -o <경우>_1s.pos "data\raw\hourly\<이동국>335?.26O" "data\raw\hourly\<기준국>335?.26O" BRDC`) |
| `data/products/COD0OPSFIN_2026{334,335,336}0000_01D_05M_ORB.SP3` | CODE 최종 정밀궤도 (IGS20, 5분). 날짜 경계 보간을 위해 앞뒤 날 포함 |
| `data/products/COD0OPSFIN_20263350000_01D_30S_CLK.CLK` | CODE 최종 정밀시계 (RINEX 3.04, 30 s, 위성 안테나 모델 IGS20_2444) |
| `data/products/COD0OPSFIN_20263360000_01D_30S_CLK.CLK`, `..._20263360000_01D_01D_OSB.BIA`, `..._20263370000_01D_05M_ORB.SP3` | 여러 날 PPP 확인용 다음 날 제품 |
| `data/products/COD0OPSFIN_20263350000_01D_01D_OSB.BIA` | CODE 관측별 코드 Bias (Bias-SINEX, 위성 시계 기준 C1W·C2W) |
| `data/products/COD0OPSFIN_20263330000_07D_07D_SOL.SNX` | CODE 주간 SINEX. SUWN IGS20 기준 좌표 (국내 IGS 관측소는 SUWN만 포함) |
| `data/products/mgex/COD0MGXFIN_2026{334,335,336}0000_01D_05M_ORB.SP3`, `..._30S_CLK.CLK`, `..._01D_OSB.BIA` | CODE MGEX 최종 (G·R·E·C·J). BeiDou 시계 기준 B1C+B2a, QZSS L1+L5 |
| `data/products/bias/CAS0OPSRAP_20263350000_01D_01D_OSB.BIA` | CAS 다중 GNSS 코드 OSB (OSB 제품 비교용) |
| `data/rtklib/suwn_ppp_{static,kin}_rtklib.{conf,pos}` | RTKLIB 2.4.3 ppp-static / ppp-kine 설정·결과 |

- **관측소 정보:** SEJN, Trimble NetR9, 안테나 TRM59800.00 SCIS
- **헤더 근사좌표:** `[-3110081.5340, 4082094.0969, 3775023.5958] m` ≈ 36.522°N, 127.303°E, 타원체고 178 m
- **CRINEX 처리:** `.crx`는 프로그램이 직접 풀고(`crx2rnx.m`, CRINEX 3), 같은 폴더에 `.rnx`로 캐시한다. `.crx`가 더 새로우면 다시 만든다.
- **RINEX 2와 3의 URA 값 차이:** 두 항법 파일은 URA(sva) 값이 일부(413개 중 2개) 다르게 기록되어 있다. 이 값은 가중치에 들어가므로, RTKLIB에도 반드시 같은 v3 BRDC 파일을 넣는다.

### 9.2 받는 곳 (경로는 받을 때 실제 디렉터리에서 다시 확인)
- **관측 파일** `SEJN00KOR_R_YYYYDDD0000_01D_30S_MO.crx.gz`
  - BKG IGS 데이터센터 (로그인 불필요): `https://igs.bkg.bund.de/root_ftp/IGS/obs/YYYY/DDD/`
  - NASA CDDIS (Earthdata 로그인 필요): `https://cddis.nasa.gov/archive/gnss/data/daily/YYYY/DDD/YYd/`
  - 우리나라 상시관측소: [GNSS 데이터 통합센터](https://www.gnssdata.or.kr/download/getDownloadView.do)
- **방송궤도력** `BRDC00IGS_R_YYYYDDD0000_01D_MN.rnx.gz`: BKG `https://igs.bkg.bund.de/root_ftp/IGS/BRDC/YYYY/DDD/` (로그인 불필요)
- **정밀 기준 좌표 (9단계):**
  - IGS 주간 결합 SINEX `IGS0OPSSNX_YYYYDDD0000_07D_07D_SOL.SNX.gz`, GPS week 폴더에 있다.
  - 2026-12-01은 GPS week 2447이고, 그 주는 2026-11-29(DOY 333)에 시작한다. 그래서 파일명은 `IGS0OPSSNX_20263330000_07D_07D_SOL.SNX.gz`이다.
  - `SOLUTION/ESTIMATE`의 SEJN `STAX/STAY/STAZ`를 `data.ref_xyz`에 넣는다. 같은 주의 해라서 판 운동 보정은 필요 없다(cm 수준).
  - 대안: 국토지리정보원 상시관측소 성과(ITRF 기준 여부와 기준 epoch 확인 필요)
  - SINEX 좌표는 안테나 기준점(ARP)이 아니라 마커 좌표다. 안테나 높이(`ANTENNA: DELTA H/E/N`)를 반영해야 하는데, SPP 수준에서는 영향이 작다.
- **(선택) 정밀궤도 SP3:** 방송궤도 위성 위치 검증용이다(기대 차이 1~2 m).
- **안테나 모델 ANTEX** `igs20.atx`(압축 7.8 MB, 해제 62 MB): `https://files.igs.org/pub/station/general/igs20.atx.gz`
  - `data/antex/`에 풀어 두고 `data.antex = "data/antex/igs20.atx"`로 지정한다. 이 저장소의 검증에는 2026-11-30 판을 썼다.
  - 국내 상시관측소 안테나(TRM59800.00 SCIS, TRM55971.00 NONE)의 Geo++ 로봇 보정값이 들어 있다.

- **CODE 최종 정밀 제품 (PPP):** `https://www.aiub.unibe.ch/download/CODE/YYYY/` (로그인 불필요)
  - `COD0OPSFIN_YYYYDDD0000_01D_05M_ORB.SP3.gz` (관측일과 앞뒤 날), `..._01D_30S_CLK.CLK.gz`, `..._01D_01D_OSB.BIA.gz`, 주간 `..._07D_07D_SOL.SNX.gz`
  - 최종 제품은 관측 후 약 1~2주 뒤에 올라온다(2026-335분은 12-10 게시). IGS 결합 최종은 더 늦고, IGS 신속 제품은 시계가 5분 간격이라 30 s PPP에 부족하다(7.10.1).
  - 궤도·시계·OSB·ANTEX는 같은 분석센터·같은 날 묶음으로 쓴다(서로 섞으면 수 cm~dm 불일치).
  - `data/products/`에 풀어 두고 설정의 `data.sp3`(목록), `data.clk`, `data.bia`로 지정한다.
- **CODE MGEX 최종 제품 (BeiDou·QZSS PPP, 7.10.8):** `https://download.aiub.unibe.ch/CODE_MGEX/CODE/YYYY/` (로그인 불필요, 스위스 대학 클라우드 `zhw-b.s3.cloud.switch.ch/aiub/`로 넘겨줌)
  - `COD0MGXFIN_YYYYDDD0000_01D_05M_ORB.SP3.gz` (앞뒤 날 포함), `..._01D_30S_CLK.CLK.gz`, `..._01D_01D_OSB.BIA.gz`. 위성 자세 `..._30S_ATT.OBX.gz`(13 MB)는 쓰지 않는다.
  - `data/products/mgex/`에 풀어 둔다 (`config/chwn_ppp_gecj_static.json`). 설명 문서는 `.../CODE_MGEX/CODE.ACN`.
- **(참고) CAS 다중 GNSS 코드 OSB:** `https://data.bdsmart.cn/pub/product/bias/YYYY/CAS0OPSRAP_YYYYDDD0000_01D_01D_OSB.BIA.gz` (코드 Bias만). 비교용으로 `data/products/bias/`에 두었다(7.10.7). 기본 처리에는 쓰지 않는다.

다운로드는 데이터 사용자가 직접 확인한 뒤 진행한다. CDDIS 계정 정보는 코드나 설정에 넣지 않는다.

---

## 10. RTKLIB 비교 절차

1. **버전:** RTKLIB 2.4.3 b34 공식 배포본(`RTKLIB_bin`)의 `rnx2rtkp.exe`를 쓴다. 지금까지 맞춘 식(`pntpos`의 `varerr`, `ionmodel`, `tropmodel`, `valsol`, `seleph`)이 이 버전 기준이다. 2.4.2나 demo5는 단독측위 세부 동작이 달라서 비교 기준이 흔들린다.
2. **설정 파일 생성:** cfg에서 자동으로 만든다. 고도각, 보정 모델, 가중치를 손으로 옮기다 달라지는 것을 막기 위해서다.
   ```matlab
   write_rtklib_conf('data/rtklib/sejn_spp_rtklib.conf', load_config('config/sejn_spp_lsq.json'))
   ```
   생성되는 주요 옵션: `posmode = single`, `frequency = l1`, `navsys = 1`(GPS), `elmask = 15`, `ionoopt = brdc`, `tropopt = saas`, `sateph = brdc`, RAIM FDE off, `eratio1 = 100`, `errphase = errphaseel = 0.003`. 출력은 xyz-ecef, GPST week/tow이다.
3. **실행:** RTKLIB은 Hatanaka 파일을 직접 읽지 못하므로, 프로그램이 만든 `.rnx` 캐시를 입력으로 준다.
   ```powershell
   & "<RTKLIB_2_4_3>\bin\rnx2rtkp.exe" -k data\rtklib\sejn_spp_rtklib.conf -o data\rtklib\sejn_spp.pos data\raw\daily\SEJN00KOR_R_20263350000_01D_30S_MO.rnx data\raw\daily\BRDC00IGS_R_20263350000_01D_MN.rnx
   ```
4. **비교:** `run_analysis`를 실행하면 RTKLIB 결과를 겹쳐 그리고 `sejn_rtklib_diff.png`를 만든다. 정량 비교는 `test_rtklib_sejn`이 한다.
5. **차이가 클 때 원인 찾기:** 위성 시계, TGD, Sagnac, 대류권 매핑, 가중치, 궤도력 선택 항목을 하나씩 끄고 켠다. 차이가 큰 epoch의 시각 패턴도 본다(예: 정각 epoch만 다르면 궤도력 선택 문제).
6. **RTK (`mode = "rtk"`):** 같은 함수가 `posmode = kinematic | static`과 아래 대응을 만든다.
   - `rtk.ar_mode` → `armode`(continuous / fix-and-hold), `ar_enable = false` → `armode = off`, `ar_ratio` → `arthres`, `ar_elmask_deg` → `arelmask`
   - `ar_subset`은 옮기지 않는다(RTKLIB 2.4.3에는 부분 모호정수 결정이 없음). 비교할 때는 `full`로 둔다.
   - `rtk.iono`(est, 또는 auto이고 기선 ≥ 20 km) → `ionoopt = est-stec`, `std_iono/prn_iono` → `stats-stdiono/prniono`
   - `rtk.trop_est` → `tropopt = est-ztd`, `std_trop/prn_trop` → `stats-stdtrop/prntrop`
   - `rtk.ant_corr` ≠ none → `ant1/ant2-anttype = *`(RINEX 헤더의 안테나 종류·높이 사용), `file-rcvantfile = ANTEX`. RTKLIB은 PCO와 PCV를 함께 적용하므로 `pco_pcv`로만 비교한다.
   - 이중 주파수는 `frequency = l1+2`로 쓴다(`l1+l2`는 잘못된 값이라 경고 없이 기본값으로 처리된다).
   - 실행할 때 경로는 역슬래시로 준다: `rnx2rtkp -k conf -o pos 이동국.rnx 기준국.rnx BRDC.rnx`
7. **PPP (`mode = "ppp"`):** `posmode = ppp-static | ppp-kine`, `sateph = precise`, `ionoopt = dual-freq`, `tropopt = est-ztd`, `tidecorr = on`, `posopt1/2/3`(위성 PCV, 수신기 PCV, wind-up) = on, `ant1-anttype = *`, `file-satantfile = file-rcvantfile = ANTEX`, `armode = off`
   - 정밀 제품은 명령행 파일로 준다. RTKLIB 2.4.3 b34는 RINEX 3.04 CLK를 그대로 읽었다.
     ```powershell
     & "<RTKLIB_2_4_3>\bin\rnx2rtkp.exe" -k data\rtklib\suwn_ppp_static_rtklib.conf -o data\rtklib\suwn_ppp_static_rtklib.pos data\raw\daily\SUWN3350.26o data\raw\daily\SUWN3350.26n data\products\COD0OPSFIN_20263340000_01D_05M_ORB.SP3 data\products\COD0OPSFIN_20263350000_01D_05M_ORB.SP3 data\products\COD0OPSFIN_20263360000_01D_05M_ORB.SP3 data\products\COD0OPSFIN_20263350000_01D_30S_CLK.CLK
     ```
   - 같게 만들 수 없는 것: RTKLIB 2.4.3은 Bias-SINEX OSB를 읽지 못한다(C1C 코드 Bias 미보정). 초기화와 모호 초기 분산도 다르다.

---

## 11. 제한사항과 향후 과제
- **지원 형식:** CRINEX 1.0(RINEX 2 Hatanaka)과 RINEX 4 항법은 아직 지원하지 않는다(샘플 확보 후). RINEX 3.02 실제 파일로는 아직 시험하지 않았다(3.04로 시험).
- **시스템:** SPP·DGNSS는 G/E/J/C/R, RTK는 G/E/J/C(실데이터 검증은 G+E, G+J, C, G+C; BeiDou GEO·IGSO는 전리층 추정 시 float 유지, 7.15.2c), PPP는 G/E/J/C(참값 비교는 G, E, G+E만, 7.10.7·7.10.8)를 쓴다.
- **측정:** Doppler를 쓰지 않는다(SEJN 파일에 D1C 없음). 넣으면 EKF 속도를 직접 관측할 수 있다.
- **Bias:** P1-C1 DCB 보정. 위성별 Bias 상태는 확장 실험으로만 둔다 (7.5, 8.3).
- **시간대가 겹치지 않는 결과의 비교 (할 일, 2026-12-27):** 날짜가 다른 결과를 같은 시각끼리 놓고 비교하는 기능. 가로축과 분석 구간을 어느 날의 것으로 적을지 정해야 해서 버전 1에서는 뺐다.
- **SPP 단일 주파수 신호 확대 (할 일, 2026-12-23):** 지금은 GPS·QZSS L1, Galileo E1, BeiDou B1I, GLONASS G1만 된다. L2C(C2X 등), L5(C5X 등)와 다른 시스템의 둘째 주파수도 고를 수 있게 한다.
  - 막아 둔 이유: SPP에서는 위성 쪽 군지연이 차분으로 사라지지 않는데, 측정 모델이 L1용 TGD를 그대로 뺀다(`meas_model_spp`). 다른 주파수에 쓰면 위성마다 다른 오차가 남는다. 전리층 배율 `(f_L1/f)²`은 이미 시스템·주파수별로 있다.
  - 할 것: 신호별 군지연 식 확인(IS-GPS-200의 L2 `(f_L1/f_L2)²·TGD`와 ISC, IS-GPS-705의 L5 ISC, Galileo BGD, BeiDou TGD)과 지금 읽는 항법 파일에 그 값이 있는지 확인 → 측정 모델 반영 → `load_config`의 SPP 제한 해제 → GUI 신호 목록(`gui_fields`)에 추가 → 실데이터·RTKLIB 비교.
- **이중 주파수 DGNSS: 두 주파수를 개별 관측으로 사용 (할 일, 2026-12-24):** 지금 `freq_mode = "dual"`은 무전리층(IF) 조합뿐이라 코드 잡음이 약 3배가 된다(7.14.4). P1과 P2를 합치지 않고 관측식 두 개로 쓰는 방식을 고를 수 있게 한다.
  - 할 것: 주파수마다 상대 시계(수신기 코드 Bias)를 따로 둔다 → 전리층은 무시하거나 Klobuchar × `(f1/f)²`로 보정(위성마다 제약 없이 추정하면 IF와 사실상 같아 이득이 없음) → FDE를 관측 두 개에 맞게 확장 → 18, 35, 190 km에서 단일·IF와 비교 → GUI에서 고르면 전리층 옵션을 푼다.
- **이중 주파수 SPP (할 일, 2026-12-24):** 차분이 없어 전리층 오차가 그대로 남으므로 IF 조합이 도움이 될 여지가 DGNSS보다 크다. 대신 코드 잡음이 커지므로 실데이터로 비교한다. 신호별 군지연(TGD·ISC·BGD) 처리가 먼저 필요해 위의 "SPP 단일 주파수 신호 확대"와 함께 진행한다.
- **높이 Bias (미해결, 지금 단계에서는 다루지 않음):**
  - SEJN LSQ와 RTKLIB 모두 U 평균이 −2.65 m다 (중앙값 −2.11, U<0 비율 98%, 30분 블록 48개 모두 음수).
  - 시간대별로 보면 GPST 04~09시(한국 시각 13~18시)에 −4.6 ~ −6.3 m로 가장 크고, 야간에는 −0.4 ~ −1.7 m다.
  - 원인은 확인하지 않았다. **해결된 것으로 보지 않는다.**
  - 다른 기준점 확인 결과 (2026-12-11): SUWN −2.57 m, CHWN −2.19 m로 같은 크기와 같은 시간대 모양이 나왔다 (7.4). SEJN만의 특징이 아니다. 다른 날짜의 데이터로는 아직 확인하지 않았다.
  - DGNSS에서는 기선 87 km까지 평균 ±0.2 m 이내로 소거된다 (7.6). 넓은 지역에 공통인 오차라는 단서다. 원인 자체는 아직 확인하지 않았다.
- **이상치:**
  - 위성 단위 FDE(w-검정, RAIM)를 추가했다(7.8). 기본값은 `wtest`다.
  - 리던던시가 작은 epoch(위성 6~7개)에서는 MDB가 수 m~수십 m라 몇 m Bias는 검출되지 않는다. SEJN→CNJU의 6.3 m 높이 오차 epoch가 그 예다.
  - R이 보수적이라(w 표준편차 0.43) 실제 검출력이 이론보다 낮다.
  - 정지 모델 EKF의 과신(NEES 8~91)은 상관 오차 모델이 필요해 남겨 둔다.
- **주파수:**
  - SPP는 L1 단일 주파수만 지원한다. L2/L5 단일이나 SPP 이중 주파수는 위성 쪽 코드 Bias(TGD, γ·TGD, ISC)를 다르게 처리해야 해서 아직 없다.
  - 이중 주파수 DGNSS의 U 평균 Bias(190 km +0.78 m, RTKLIB도 같음)의 원인은 확인하지 않았다. 후보는 IF가 키우는 주파수별 안테나 위상중심 차이와 P2 다중경로다. 안테나 보정(PCO/PCV)은 RTK에만 넣었고 DGNSS에는 아직 적용하지 않았다(cm 수준이라 DGNSS 정확도에서는 영향이 작음).
  - 이중 주파수가 단일보다 유리해지는 기선장·전리층 조건은 이 데이터(190 km 이하, 하루)로는 찾지 못했다.
  - 이중 주파수 위성이 부족한 epoch에서 단일 주파수로 자동 전환하는 기능은 넣지 않았다(모델이 epoch마다 바뀌면 Bias·잡음이 섞임).
- **RTK (7.9):**
  - 이동 모드 1 s 고정률은 RTKLIB 식과 같은 수준이다. 속도 적응형 상관 시간 `τ = min(τ_c, d_c/|v|)`는 실제 차량 자료(기준 궤적 포함)로 d_c와 지연을 검증한 뒤 넣는다.
  - LAMBDA 탐색 반복 상한(10,000)은 G+E(24~34차원)에서는 문제가 없었다. 시스템을 더 넣어 40~60차원이 되면 다시 확인해야 한다.
  - **다중 GNSS RTK (7.15):**
    - G+E는 ratio 차원 효과로 fix 수가 G의 40~60%다. 고정 실패율 ratio 검정(FF-RT)은 다음 과제로 남긴다.
    - 부분 AR(`success_rate`)은 이동 모드에서 오고정을 늘린다. FF-RT와 함께 다시 평가한다.
    - **18 km 기선 L2/E5b 위상의 고정해 잔차(미해결):** 4σ 거부가 거의 모두 여기서 나오고, 부분 AR도 작동하지 않는다. 원인(DD 전리층 잔차, 다중경로, L2 추적 품질)은 확인하지 않았다. 다음에는 기하무관 DD 위상으로 전리층을 직접 진단하고, 원인이면 상태 추정이 아니라 확률 모델로 처리한다.
    - **BeiDou 전리층 추정 RTK (7.15.2c):** GEO·IGSO float 유지로 정지 고정은 해결했다. 남은 것: C 단독 이동의 오고정(고정 모호정수가 적을 때 검정 약화), 코드 다중경로 시간상관을 반영한 코드 분산(코드 전용 `err_corr`, BDS-3 MEO τ ≈ 6분), CHNG 높이는 사이트 안테나 정보와 RINEX 헤더가 달라 판단 보류(7.15.2c).
    - GLONASS RTK(FDMA, 채널 간 Bias)는 아직 없다. (수신기 안테나 보정은 G/E/J/C 시스템별로 구현, 영기선 시험으로 0.1 mm 이내 확인, 7.15.2d. 다른 안테나 기선의 RTKLIB 비교는 GOJE(LEIAR25.R3)·GOSG 사이트 정보 확인과 RTKLIB 소스 확인 뒤로 미룸)
    - **RTKLIB 비교 (7.15.2e, 미해결):** 이중 주파수 G/G+E/G+J/G+E+J와 단일 주파수 이동 모드는 mm 수준으로 일치한다. 남은 것: 35 km 전리층 무시 단일 주파수 정지에서 고정해 1~2 cm 차이(높이 우리가 1~3 cm 높음), 전리층 무시 설정의 fix 수 부족(단일 주파수 8~31%, 이전 GPS 시험 4~22%). 둘 다 이상치 게이팅·위상 행 재시작·고정해 잔차 검사의 절차 차이로 추정하며, 이를 RTKLIB처럼 맞춘 실험은 아직 하지 않았다.
  - 안테나 보정 후에도 높이 평균에 +2~3 cm(SUWN→ANSG)가 남는다. 대류권 추정 없이 CHWN→PUSN은 +1.5~5 cm다. 원인은 확인하지 않았다.
  - 기선이 20 km 근처를 오가는 이동 측위에서는 `auto` 전환이 켜졌다 꺼졌다 할 수 있다. 히스테리시스는 넣지 않았다.
  - 대류권 상태는 이 데이터에서 효과가 없었다. 장기선·고도차가 큰 기선에서 다시 평가해야 한다.
  - LAMBDA 교차검증은 TU Delft 공식 코드를 `external/`에 받아야 실행된다(7.9.4).
- **PPP (7.10):**
  - 모호를 float로만 추정한다. 모호 고정(PPP-AR)에는 위상 Bias 제품(CODE OSB의 L Bias 등)과 WL/NL 처리가 필요하다.
  - 바다조석 하중(OTL)을 넣지 않았다. BLQ 계수가 필요하며, 서해안 부근은 1~2 cm 영향이 있을 수 있다.
  - 위성 자세는 공칭 모델이라 식(eclipse)과 정오·자정 회전 구간의 wind-up이 부정확하다. SUWN 하루에서 5분에 0.1 cycle 넘게 변한 경우가 12회였다.
  - 위치 비교는 2026-12-01 하루, 30 s 데이터로만 했다. G, E, G+E는 SUWN에서 IGS20 참값과 비교했다(CODE 최종 제품, 7.10.7). BeiDou·QZSS를 더한 조합은 CHWN에서 참값 없이 G 단독 해와 비교했다(CODE MGEX 제품, 7.10.8).
  - RTKLIB과의 E 4 mm 차이(7.10.5)는 원인을 확인하지 않았다.
- **다음 단계 후보:** 다른 관측소·날짜의 PPP, OTL, PPP-AR

## 참고문헌
- IS-GPS-200 (GPS 인터페이스 규격): 궤도, 시계, Klobuchar
- T. Takasu, *RTKLIB ver. 2.4.2 Manual* 및 소스(`pntpos.c`, `rtkcmn.c`, `ephemeris.c`)
- P. D. Groves, *Principles of GNSS, Inertial, and Multisensor Integrated Navigation Systems*, 2nd ed.
- R. G. Brown, P. Y. C. Hwang, *Introduction to Random Signals and Applied Kalman Filtering*, 4th ed. (시계 모델)
- Y. Bar-Shalom, X. R. Li, T. Kirubarajan, *Estimation with Applications to Tracking and Navigation*, 2001 (NEES/NIS 검정)
- Y. Hatanaka, "A Compression Format and Tools for GNSS Observation Data", 2008 (CRINEX)
- RINEX 2.11, 3.04 형식 문서 (IGS/RTCM)
- P. J. G. Teunissen, "The least-squares ambiguity decorrelation adjustment", *J. Geodesy* 70:65–82, 1995 (LAMBDA)
- P. de Jonge, C. Tiberius, *The LAMBDA method for integer ambiguity estimation: implementation aspects*, LGR Series 12, TU Delft, 1996
- G. Blewitt, "An automatic editing algorithm for GPS data", *GRL* 17(3), 1990 (TurboEdit, MW 조합)
- A. E. Niell, "Global mapping functions for the atmosphere delay at radio wavelengths", *JGR* 101(B2), 1996 (NMF)
- IGS, ANTEX: The Antenna Exchange Format, version 1.4 (안테나 PCO/PCV)
- RTKLIB 2.4.3 소스 `rtkpos.c`, `lambda.c`, `rtkcmn.c`(`antmodel`), `ppp.c`, `preceph.c`
- G. Petit, B. Luzum (eds.), *IERS Conventions (2010)*, IERS Technical Note 36 (고체조석 7.1.1, 상대론 10장)
- J. T. Wu, S. C. Wu, G. A. Hajj, W. I. Bertiger, S. M. Lichten, "Effects of antenna orientation on GPS carrier phase", *Manuscripta Geodaetica* 18, 1993 (wind-up)
- O. Montenbruck, E. Gill, *Satellite Orbits*, Springer, 2000 (태양·달 해석식)
- J. F. Zumberge et al., "Precise point positioning for the efficient and robust analysis of GPS data from large networks", *JGR* 102(B3), 1997 (PPP)
- IGS, SP3-d, RINEX Clock 3.04, Bias-SINEX 1.00 형식 문서
