function ids = bds_geo_igso()
% BDS_GEO_IGSO  BeiDou GEO·IGSO 위성의 내부 위성번호 (행 벡터).
%
%   ids = bds_geo_igso()
%   출력: ids - sat_id('C', PRN) 의 행 벡터
%
% 궤도 종류 (BDS ICD / CSNO 위성 현황 기준 PRN 배정):
%   GEO  : BDS-2 C01–C05, BDS-3 C59–C63   (적도 상공 고정, 한국에서 고도각 약 25–48°)
%   IGSO : BDS-2 C06–C10, C13, C16, BDS-3 C38–C40   (8자 궤적, 하루 주기로 천천히 움직임)
%   나머지 (BDS-2 C11, C12, C14, BDS-3 C19–C37, C41–C46 등) 는 MEO.
%   BDS-3 시험 위성 (C31, C56–C58 등) 은 궤도 종류가 확실하지 않아 넣지 않았다 (MEO 로 취급).
%
% 쓰임: RTK 에서 전리층 상태를 추정할 때 이 위성들의 모호정수를 고정 대상에서 뺀다
%   (rtk.bds_geo_igso_ar, run_rtk). 이유는 run_rtk 의 해당 주석 참고.

ids = sat_id('C', [1:5 59:63 6:10 13 16 38:40]);
ids = ids(:)';
end
