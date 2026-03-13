import pandas as pd
import numpy as np
import joblib
import os
from sklearn.preprocessing import LabelEncoder

# 경로 설정
RAW_CSV = "data/서울교통공사_지하철혼잡도정보_20251130.csv"
OUT_CSV = "data/processed.csv"
ENC_DIR = "models/encoders"

os.makedirs("data", exist_ok=True)
os.makedirs(ENC_DIR, exist_ok=True)

# 로드
df = pd.read_csv(RAW_CSV, encoding="cp949")
print(f"원본 shape: {df.shape}")

# Wide -> Long 변환
time_cols = [c for c in df.columns if "시" in c]
id_cols = ["요일구분", "호선", "역번호", "출발역", "상하구분"]

df_long = df.melt(
    id_vars=id_cols,
    value_vars=time_cols,
    var_name="시간대",
    value_name="혼잡대"
)

# 시간대 -> 숫자 변환 ( 0 ~ 47 )
def time_to_slot(t):

    # "7시30분" -> 15, "7시" -> 14 (분 없는 경우도 처리)
    t = t.replace("시", ":").replace("분", "").strip()
    parts = t.split(":")
    h = int(parts[0])
    m = int(parts[1]) if len(parts) > 1 and parts[1].strip() != "" else 0
    
    return h * 2 + (1 if m >= 30 else 0)

print(f"\n시간대 컬럼 샘플: {time_cols[:5]}")

df_long["시간슬롯"] = df_long["시간대"].apply(time_to_slot)

# 결측치 제거
df_long = df_long.dropna(subset=["혼잡대"])
df_long = df_long[df_long["혼잡대"] >= 0]

# 라벨 인코딩
cat_cols = ["요일구분", "호선", "출발역", "상하구분"]
encoders = {}

for col in cat_cols:
    le = LabelEncoder()
    df_long[col + "_enc"] = le.fit_transform(df_long[col].astype(str))
    encoders[col] = le
    joblib.dump(le, f"{ENC_DIR}/{col}_encoder.pkl")
    print(f"{col} 클래스: {list(le.classes_)}")

# 저장
df_long.to_csv(OUT_CSV, index=False, encoding="utf-8-sig")
print(f"\n전처리 완료: {df_long.shape}")
print(df_long.head(3).to_string())
