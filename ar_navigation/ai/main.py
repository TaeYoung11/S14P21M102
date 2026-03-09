from fastapi import FastAPI, HTTPException
from pydantic import BaseModel
import joblib
import numpy as np
import os

app = FastAPI(title="지하철 혼잡도 예측 api")

# 모델 & 인코더 로드
model = joblib.load("models/congestion_model.pkl")

encoders = {}
for col in ["요일구분", "호선", "출발역", "상하구분"]:
    encoders[col] = joblib.load(f"models/encoders/{col}_encoder.pkl")

# 요청 스키마
class PredictRequest(BaseModel):
    day_type: str
    line: str
    station_no: int
    station_name: str
    direction: str
    time_slot: int

# 응답 스키마
class PredictResponse(BaseModel):
    congestion: float
    grade: str

def get_grade(congestion: float) -> str:

    if congestion < 34:
        return "여유"
    
    elif congestion < 70:
        return "보통"
    
    elif congestion < 100:
        return "혼잡"
    
    else:
        return "매우혼잡"
    
# 예측 엔드 포인드
@app.post("/predict", response_model=PredictResponse)
def predict(req: PredictRequest):

    try:
        enc = lambda col, val: int(encoders[col].transform([val])[0])

        features = np.array([[
            enc("요일구분", req.day_type),
            enc("호선", req.line),
            req.station_no,
            enc("출발역", req.station_name),
            enc("상하구분", req.direction),
            req.time_slot
        ]])

        pred = float(model.predict(features)[0])
        pred = max(0.0, round(pred, 1))

        return  PredictResponse(congestion=pred, grade=get_grade(pred))
    
    except ValueError as e:
        raise HTTPException(status_code=400, detail=f"잘못된 입력값: {str(e)}")
    
# 헬스체크
@app.get("/health")
def health():
    return {'status': "ok"}

# 시간슬롯 변환 유틸
@app.get("/slot")
def time_to_slot(hour: int, minute: int):
    
    slot = hour * 2 + (1 if minute >= 30 else 0)
    return {"시간슬롯": slot}
