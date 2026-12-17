# 참고 표준 문서

구현 근거로 쓰는 신호·형식 표준 목록입니다. 원본 파일은 각자 `docs/standards/`에 받아 둡니다.
이 폴더는 `.gitignore`로 제외돼 있고, 저장소에는 아래 링크만 둡니다.

- 확인일: 2026-12-17
- 링크는 모두 발행 기관의 공식 사이트입니다.
- "목록 페이지"는 최신판이 바뀌면 거기서 다시 받으면 되는 페이지입니다.

## 1. 문서 목록

### 1.1 위성항법 신호 규격 (ICD / IS)

| 문서 | 버전 | 공식 링크 | 용도 |
|---|---|---|---|
| IS-GPS-200 | Rev N (2022-08) | [PDF](https://www.gps.gov/sites/default/files/2025-07/IS-GPS-200N.pdf) · [목록 페이지](https://www.gps.gov/interface-control-documents-icds-interface-specifications-iss) | GPS L1 C/A·L2C 방송궤도력, 위성시계, TGD, Klobuchar |
| IRN-IS-200N-003 | 2024-01 | [PDF](https://www.gps.gov/sites/default/files/2025-07/IRN-IS-200N-003.pdf) | IS-GPS-200N 개정 공지 (CNAV 일정 등) |
| IRN-IS-200N-004 | 2026-06 (RFC-519) | [PDF](https://gps.gov/sites/default/files/2026-09/IRN-IS-200N-004_RFC519_20260616.pdf) | IS-GPS-200N 최신 개정 공지 |
| IS-GPS-705 | Rev J (2022-08) | [PDF](https://www.gps.gov/sites/default/files/2025-07/IS-GPS-705J.pdf) | GPS L5 신호, CNAV, ISC |
| IRN-IS-705J-003 / -004 | 2024-01 / 2026-06 | [003](https://www.gps.gov/sites/default/files/2025-07/IRN-IS-705J-003.pdf) · [004](https://gps.gov/sites/default/files/2026-09/IRN-IS-705J-004_RFC519_20260616.pdf) | IS-GPS-705J 개정 공지 |
| IS-GPS-800 | Rev J (2022-08) | [PDF](https://www.gps.gov/sites/default/files/2025-07/IS-GPS-800J.pdf) | GPS L1C 신호, CNAV-2 |
| IRN-IS-800J-003 / -004 | 2024-01 / 2026-06 | [003](https://www.gps.gov/sites/default/files/2025-07/IRN-IS-800J-003.pdf) · [004](https://gps.gov/sites/default/files/2026-09/IRN-IS-800J-004_RFC519_20260616.pdf) | IS-GPS-800J 개정 공지 |
| Galileo OS SIS ICD | Issue 2.3 (2026-12) | [현행 PDF](https://www.gsc-europa.eu/sites/default/files/sites/all/files/Galileo_OS_SIS_ICD_in_force.pdf) · [목록 페이지](https://www.gsc-europa.eu/electronic-library/programme-reference-documents/galileo-in-force/open-service) | Galileo I/NAV·F/NAV 궤도력, BGD, NeQuick 계수 |
| BeiDou SIS ICD B1I | 3.0 (2019-02) | [PDF](http://en.beidou.gov.cn/SYSTEMS/ICD/201902/P020190227702348791891.pdf) · [목록 페이지](http://en.beidou.gov.cn/SYSTEMS/ICD/) | BDS-2/3 D1·D2 항법 메시지(GEO 포함), TGD, BDT |
| BeiDou SIS ICD B3I | 1.0 (2018-02) | [PDF](http://en.beidou.gov.cn/SYSTEMS/ICD/201806/P020180608516798097666.pdf) | B3I 신호, TGD2 |
| BeiDou SIS ICD B1C | 1.0 (2018-06) | [PDF](http://en.beidou.gov.cn/SYSTEMS/ICD/201806/P020180608519640359959.pdf) | BDS-3 B-CNAV1, ISC, BDGIM |
| BeiDou SIS ICD B2a | 1.0 (2017-12) | [PDF](http://en.beidou.gov.cn/SYSTEMS/ICD/201806/P020180608518432765621.pdf) | BDS-3 B-CNAV2 |
| BeiDou SIS ICD B2b (공개 서비스) | 1.0 (2020-07) | [PDF](http://en.beidou.gov.cn/SYSTEMS/ICD/202008/P020231201537880833625.pdf) | BDS-3 B2b 신호, B-CNAV3 |
| BeiDou SIS ICD PPP-B2b | 1.0 (2020-07) | [PDF](http://en.beidou.gov.cn/SYSTEMS/ICD/202008/P020231201538195573144.pdf) | PPP-B2b 궤도·시계·DCB 보정 메시지 (PPP 단계) |
| GLONASS ICD (FDMA / CDMA) | 미확인 | [GLONASS IAC 문서 페이지](https://glonass-iac.ru/en/documents/) (ICD는 Russian Space Systems 사이트에 게시된다고 안내됨) | GLONASS 궤도 적분, 주파수 채널, GLONASST |
| IS-QZSS-PNT | 006 (2024-07-11) | [PDF](https://qzss.go.jp/en/technical/download/pdf/ps-is-qzss/is-qzss-pnt-006.pdf) · [목록 페이지](https://qzss.go.jp/en/technical/ps-is-qzss/ps-is-qzss.html) (면책 조건 동의 페이지를 거침) | QZSS L1C/A·L2C·L5·L1C, QZSST |

### 1.2 데이터 형식

| 문서 | 버전 | 공식 링크 | 용도 |
|---|---|---|---|
| RINEX | 4.02 (2025-09-01) | [PDF](https://files.igs.org/pub/data/format/rinex_4.02.pdf) | RINEX 4 관측·항법 파일 (CNAV, 메시지별 항법 레코드) |
| RINEX | 3.05 (2020-12-01) | [PDF](https://files.igs.org/pub/data/format/rinex305.pdf) | 현재 읽는 RINEX 3 관측·항법 파일, 관측 코드, LLI |
| RINEX | 2.11 (2012-06-26) | [TXT](https://files.igs.org/pub/data/format/rinex211.txt) | RINEX 2 관측·항법 파일 (NGII 일부 자료) |
| SP3 | d (2016-02-21) | [PDF](https://files.igs.org/pub/data/format/sp3d.pdf) | 정밀궤도 파일 |
| RINEX Clock | 3.04 (2017-07-08) | [TXT](https://files.igs.org/pub/data/format/rinex_clock304.txt) | 정밀 위성시계 파일 (CLK) |
| ANTEX | 1.4 (2010-09-15) | [TXT](https://files.igs.org/pub/data/format/antex14.txt) | 안테나 위상중심 (현재 쓰는 igs20.atx 형식) |
| ANTEX | 2.0 (2026-04) | [PDF](https://files.igs.org/pub/data/format/antex20.pdf) | ANTEX 다음 판 (전환 대비) |
| IONEX | 1 (1998-02-25) | [PDF](https://files.igs.org/pub/data/format/ionex1.pdf) | 전리층 TEC 지도. 1.1은 공식 폴더에서 찾지 못함 |
| Bias-SINEX | 1.00 (2016-12-07 확정, 2018-10-03 판) | [PDF](https://files.igs.org/pub/data/format/sinex_bias_100.pdf) | 코드·위상 바이어스 (BIA, DCB/OSB) |

BeiDou ICD 메모:
- 공식 발행처는 BeiDou 공식 사이트(beidou.gov.cn)뿐입니다. CSNO 시험평가연구센터(www.csno-tarc.cn '文档下载')는 중국어판을 전재하는 곳입니다.
- `csno-tarc.cn`(www 없음)은 인증서 이름 불일치로 열리지 않습니다.
- en.beidou.gov.cn은 2026-12-17 기준 https 연결이 시간 초과되어 http로 받았습니다. 받은 파일의 크기는 서버가 알린 값과 일치합니다.

IGS 형식 문서 전체 목록은 [IGS format 폴더](https://files.igs.org/pub/data/format/)에 있습니다.
요청 목록의 Bias-SINEX 초안 링크(AIUB 서버)는 404였습니다. 그래서 IGS 폴더의 확정판 1.00으로 대신했습니다.

### 1.3 측지 규약·참고 소프트웨어

| 문서 | 버전 | 공식 링크 | 용도 |
|---|---|---|---|
| IERS Conventions (IERS TN36) | 2010 | [PDF](https://iers-conventions.obspm.fr/conventions/content/tn36.pdf) · [목록 페이지(장별 개정)](https://iers-conventions.obspm.fr/) | 고체조석, 해양하중, 좌표계·시간계 변환 |
| RTKLIB 매뉴얼 | 2.4.2 (2.4.3 패키지에 포함되는 판) | [GitHub tomojitakasu/RTKLIB `doc/manual_2.4.2.pdf`](https://github.com/tomojitakasu/RTKLIB/blob/rtklib_2.4.3/doc/manual_2.4.2.pdf) | 비교 기준 RTKLIB의 모델·옵션 정의 (부록 E) |

- RTKLIB 매뉴얼은 내려받지 않았습니다.
- 로컬 RTKLIB 2.4.3 폴더에는 `bin`만 있고 매뉴얼은 없습니다. 필요하면 위 GitHub 링크에서 받습니다.

## 2. 재배포 조건 (표지·첫 장 문구 확인 결과)

저장소에 PDF를 올리지 않는 이유를 남기기 위한 표입니다. 법률 검토가 아니라, 문서에 적힌 문구를 옮긴 것입니다.

| 문서 | 표지·첫 장 문구 | 정리 |
|---|---|---|
| IS-GPS-200N, 705J, 800J 및 IRN 6건 | "DISTRIBUTION STATEMENT A. Approved for public release. Distribution is unlimited." | 미국 정부 공개 문서. 배포 제한 없음 |
| Galileo OS SIS ICD v2.3 | "Terms of Use and Disclaimers"의 Copyright 조항: 저작권 보호, 변경·번역 금지. 이용 조건과 Annex H를 함께 붙이고, 수정 없이 전체를 그대로 두며, "© European Union 2026" 표시를 지우지 않는 조건에서 일부 또는 전체 복제·제3자 전송 허용 (v2.1도 같은 조건) | 조건부 재배포 가능. 저장소에는 올리지 않음 |
| ANTEX 2.0 | "This document is provided under a Creative Commons Attribution 4.0 International License." | CC BY 4.0. 출처 표시 조건으로 재배포 가능 |
| RINEX 4.02 | 표지에 감사의 글만 있고 이용 조건 문구 없음 (본문의 `LICENSE OF USE`는 RINEX 파일 헤더 레코드 정의) | 조건 문구 없음 → 확인 못 함 |
| RINEX 3.05 | 표지에 감사의 글만 있음 | 조건 문구 없음 → 확인 못 함 |
| RINEX 2.11, RINEX Clock 3.04, ANTEX 1.4 (TXT) | 머리말에 조건 문구 없음 | 조건 문구 없음 → 확인 못 함 |
| SP3-d | 첫 장에 조건 문구 없음 | 조건 문구 없음 → 확인 못 함 |
| IONEX 1 | 첫 장에 조건 문구 없음 | 조건 문구 없음 → 확인 못 함 |
| Bias-SINEX 1.00 | 첫 장에 조건 문구 없음 | 조건 문구 없음 → 확인 못 함 |
| IERS TN36 | 판권면: "© Verlag des Bundesamts für Kartographie und Geodäsie, Frankfurt am Main 2010", 온라인판 www.iers.org/TN36 | 저작권 표시만 있고 재배포 허락 문구 없음 → 재배포 불가로 간주 |
| IS-QZSS-PNT-006 | 표지 "Document subject to the disclaimer of liability", 2쪽 "Disclaimer of Liability": 내각부·QSS는 정확성 등 일체를 보증하지 않고 손해에 책임지지 않으며, 문서를 쓰면 조건에 동의한 것으로 봄. 2026-12-17 동의 후 받음 | 면책 조건만 있고 재배포 허락·금지 문구 없음 → 확인 못 함 |
| BeiDou SIS ICD B1I, B3I, B1C, B2a, PPP-B2b (B2b는 표지만 확인) | 본문 1장 "Statement": 중국위성항법판공실(CSNO)이 ICD의 작성·개정·배포·보관을 맡고 최종 해석권을 가짐. 쪽머리에 "© China Satellite Navigation Office" | 저작권 표시만 있고 재배포 허락 문구 없음 → 재배포 불가로 간주 |
| GLONASS ICD | 받지 않음 | 확인 못 함 |
| RTKLIB 매뉴얼 | 받지 않음 | 확인 못 함 (RTKLIB 자체는 BSD 2-clause) |

## 3. 남은 일

- GLONASS ICD: Russian Space Systems 사이트가 https는 인증서 오류, http는 403입니다. 받을 경로가 없습니다.
