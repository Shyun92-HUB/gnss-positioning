function mo = model_rows(mi, k)
% MODEL_ROWS  측정 모델 정보(mi)에서 일부 측정 행만 고른다.
%
%   mo = model_rows(mi, k)
%   입력: mi - 측정 모델이 돌려준 정보 struct (sat, el, az, idx 등)
%         k  - 고를 행 (논리 또는 인덱스)
%
% 규칙: 측정 정보의 숫자 필드는 위성별(행 = 위성)이고, epoch 단위 값은 하위 struct(mi.epoch)에 둔다.
%   위성별 필드만 골라내고 struct 필드는 그대로 복사한다.
%   (ekf_update 게이팅, exclude_model 위성 제외가 같은 규칙을 쓴다)

fn = fieldnames(mi);
mo = struct();
for j = 1:numel(fn)
    f = mi.(fn{j});
    if isstruct(f)
        mo.(fn{j}) = f;
    else
        mo.(fn{j}) = f(k, :);
    end
end
end
