from contextlib import asynccontextmanager
from fastapi import FastAPI, HTTPException
from pydantic import BaseModel
from typing import List
import joblib
import numpy as np
import os

model = None
encoders = {}

@asynccontextmanager
async def lifespan(app: FastAPI):

    global model, encoders
    try:
        model = joblib.load("models/congestion_model.pkl")
        for col in ["요일구분", "호선", "출발역", "상하구분"]:
            encoders[col] = joblib.load(f"models/encoders/{col}_encoder.pkl")
        print("모델 & 인코더 로드 완료")
    except FileNotFoundError as e:
        print(f"모델 파일 없음 — train.py 먼저 실행하세요: {e}")
    yield

    print("서버 종료")

app = FastAPI(title="지하철 혼잡도 예측 api", lifespan=lifespan)

from prometheus_fastapi_instrumentator import Instrumentator
Instrumentator().instrument(app).expose(app, endpoint="/metrics")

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

def safe_encode(col: str, val: str) -> int:

    if val not in encoders[col].classes_:
        raise ValueError(
            f"'{val}'은 '{col}'에서 지원하지 않는 값입니다. "
            f"가능한 값: {list(encoders[col].classes_)}"
        )
    return int(encoders[col].transform([val])[0])

def _predict_one(req: PredictRequest) -> PredictResponse:
    features = np.array([[
        safe_encode("요일구분", req.day_type),
        safe_encode("호선",    req.line),
        req.station_no,
        safe_encode("출발역",  req.station_name),
        safe_encode("상하구분", req.direction),
        req.time_slot
    ]])
    pred = float(model.predict(features)[0])
    pred = max(0.0, round(pred, 1))
    return PredictResponse(congestion=pred, grade=get_grade(pred))

@app.post("/predict", response_model=PredictResponse)
def predict(req: PredictRequest):
    if model is None:
        raise HTTPException(status_code=503, detail="모델 미로드 상태입니다.")
    try:
        return _predict_one(req)
    except ValueError as e:
        raise HTTPException(status_code=400, detail=str(e))

@app.post("/predict/batch", response_model=List[PredictResponse])
def predict_batch(requests: List[PredictRequest]):
    """여러 구간 혼잡도 일괄 예측 (경로 정렬용)"""
    if model is None:
        raise HTTPException(status_code=503, detail="모델 미로드 상태입니다.")
    if not requests:
        return []
    try:
        return [_predict_one(req) for req in requests]
    except ValueError as e:
        raise HTTPException(status_code=400, detail=str(e))

@app.get("/health")
def health():
    return {"status": "ok", "model_loaded": model is not None}

@app.get("/slot")
def time_to_slot(hour: int, minute: int):
    slot = hour * 2 + (1 if minute >= 30 else 0)
    return {"시간슬롯": slot}
