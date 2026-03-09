import pandas as pd
import numpy as np
import lightgbm as lgb
import joblib
import os
from sklearn.model_selection import train_test_split
from sklearn.metrics import mean_absolute_error, r2_score

os.makedirs("models", exist_ok=True)

# 데이터 로드
df = pd.read_csv("data/processed.csv", encoding="utf-8-sig")
print(f"학습 데이터: {df.shape}")

# 피처 / 타겟 설정
FEATURES = ["요일구분_enc", "호선_enc", "역번호", "출발역_enc", "상하구분_enc", "시간슬롯"]
TARGET = "혼잡대"

X = df[FEATURES]
y = df[TARGET]

# 학습 / 검증 관리
X_train, X_test, y_train, y_test = train_test_split(
    X, y, test_size = 0.2, random_state=42
)
print(f"학습: {X_train.shape}, 검증: {X_test.shape}")

# LightGBM 학습
model = lgb.LGBMRegressor(
    n_estimators=500,
    learning_rate=0.05,
    max_depth=8,
    num_leaves=63,
    min_child_samples=20,
    random_state=42,
    verbose=-1
)

model.fit(
    X_train, y_train,
    eval_set=[(X_test, y_test)],
    callbacks=[lgb.early_stopping(50), lgb.log_evaluation(100)]
)

# 평가
y_pred = model.predict(X_test)
mae = mean_absolute_error(y_test, y_pred)
r2 = r2_score(y_test, y_pred)

print(f"\n === 모델 성능 ===")
print(f"MAE: {mae:.2f}%")
print(f"R^2: {r2:.4f}")

# 피처 중요도
importance =  pd.DataFrame({

    "feature": FEATURES,
    "importance": model.feature_importances_

}).sort_values("importance", ascending=False)

print(f"\n=== 피처 중요도 ===")
print(importance.to_string(index=False))

# 모델 저장
joblib.dump(model, "models/congestion_model.pkl")
print("\n 모델 저장 완료: models/congestion_model.pkl")