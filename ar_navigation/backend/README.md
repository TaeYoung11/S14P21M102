# AR 대중교통 내비게이션 - 백엔드 실행 가이드

## 목차
1. [사전 요구사항](#1-사전-요구사항)
2. [Rust 설치](#2-rust-설치)
3. [Kafka 설치 및 실행](#3-kafka-설치-및-실행)
4. [Valkey 설치 및 실행](#4-valkey-설치-및-실행)
5. [AI 서버 설치 및 실행](#5-ai-서버-설치-및-실행)
6. [환경변수 설정](#6-환경변수-설정)
7. [백엔드 서버 실행](#7-백엔드-서버-실행)
8. [API 테스트](#8-api-테스트)

---

## 1. 사전 요구사항

- **OS**: Ubuntu 22.04 이상 (WSL2 포함)
- **Python**: 3.10 이상 (AI 서버용)
- **Java**: 11 이상 (Kafka용)

```bash
# Java 설치 확인
java -version

# Java 없으면 설치
sudo apt update
sudo apt install -y openjdk-17-jdk
```

---

## 2. Rust 설치

```bash
# Rust 설치 (rustup)
curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh

# 설치 옵션 선택: 1 (기본 설치)

# 환경변수 적용
source $HOME/.cargo/env

# 설치 확인
rustc --version
cargo --version
```

---

## 3. Kafka 설치 및 실행

```bash
# Kafka 다운로드
wget https://downloads.apache.org/kafka/3.7.0/kafka_2.13-3.7.0.tgz
tar -xzf kafka_2.13-3.7.0.tgz
cd kafka_2.13-3.7.0

# 터미널 1: Zookeeper 실행
bin/zookeeper-server-start.sh config/zookeeper.properties

# 터미널 2: Kafka 실행
bin/kafka-server-start.sh config/server.properties
```

### 토픽 생성

Kafka 실행 후 새 터미널에서 실행하세요.

```bash
cd kafka_2.13-3.7.0

# 지하철 열차 위치 토픽
bin/kafka-topics.sh --create --topic subway-train-location \
  --bootstrap-server localhost:9092 --partitions 1 --replication-factor 1

# 지하철 도착정보 토픽
bin/kafka-topics.sh --create --topic subway-arrival-info \
  --bootstrap-server localhost:9092 --partitions 1 --replication-factor 1

# 토픽 생성 확인
bin/kafka-topics.sh --list --bootstrap-server localhost:9092
```

---

## 4. Valkey 설치 및 실행

```bash
# Valkey 설치
sudo apt install -y valkey

# Valkey 실행
valkey-server --port 6379 --daemonize yes

# 실행 확인
valkey-cli ping
# 응답: PONG
```

> Valkey 대신 Redis를 사용해도 됩니다.
> ```bash
> sudo apt install -y redis-server
> sudo systemctl start redis
> redis-cli ping
> ```

---

## 5. AI 서버 설치 및 실행

### 패키지 설치

```bash
cd ai  # AI 서버 디렉토리로 이동

pip install fastapi uvicorn lightgbm scikit-learn pandas joblib
```

### 모델 학습 (최초 1회)

```bash
# 전처리
python preprocess.py

# 학습
python train.py

# 완료 후 models/ 디렉토리에 파일 생성됨
# models/congestion_model.pkl
# models/encoders/*.pkl
```

### AI 서버 실행

```bash
uvicorn main:app --host 0.0.0.0 --port 8000 --reload

# 실행 확인
curl http://localhost:8000/health
# 응답: {"status":"ok","model_loaded":true}
```

---

## 6. 환경변수 설정

백엔드 루트 디렉토리에 `.env` 파일을 생성하세요.

```bash
# backend/.env
ODSAY_API_KEY=발급받은_ODSay_키
TMAP_API_KEY=발급받은_TMap_키
KAKAO_API_KEY=발급받은_Kakao_REST_API_키
SEOUL_API_KEY=발급받은_서울열린데이터_키
AI_SERVER_URL=http://localhost:8000
VALKEY_URL=redis://127.0.0.1:6379
KAFKA_BROKER=localhost:9092
```

### API 키 발급 방법

| 키 | 발급처 | 비고 |
|----|--------|------|
| ODSAY_API_KEY | https://lab.odsay.com | 대중교통 경로 |
| TMAP_API_KEY | https://openapi.sk.com | 도보 경로 |
| KAKAO_API_KEY | https://developers.kakao.com | REST API 키 사용 |
| SEOUL_API_KEY | https://data.seoul.go.kr | 실시간 지하철 |

---

## 7. 백엔드 서버 실행

```bash
cd backend  # 백엔드 디렉토리로 이동

# 최초 실행 (의존성 다운로드 포함, 시간 소요)
cargo run

# 정상 기동 시 아래 로그 출력
# 서버 시작 : http://localhost:8080
# Kafka Consumer 백그라운드 스폰 완료
# Seoul 지하철 Kafka Producer 스폰 완료
# Kafka Consumer 백그라운드 시작
# [Seoul] 지하철 실시간 Kafka 프로듀서 시작
# [Seoul] 열차 위치 전송 완료: 2호선 (N 건)
# [Seoul] 도착정보 전송 완료: 역삼 (N 건)
# [Seoul] 도착정보 전송 완료: 강남 (N 건)
```

---

## 8. API 테스트

서버 기동 후 아래 순서로 테스트하세요.

### 헬스체크

```bash
curl http://localhost:8080/health
# 응답: Backend OK
```

### 경로 조회 (강남 → 홍대입구)

```bash
curl "http://localhost:8080/api/route?sx=127.0276&sy=37.4979&ex=126.9236&ey=37.5572"
```

### 경로 상세 조회

```bash
# path_index는 위 응답의 path_index 값 사용
curl "http://localhost:8080/api/route/detail?sx=127.0276&sy=37.4979&ex=126.9236&ey=37.5572&path_index=0"
```

### 지하철 실시간 도착정보

```bash
# 한글은 URL 인코딩 필요
curl "http://localhost:8080/api/realtime/subway/arrival?station=%EA%B0%95%EB%82%A8"
```

### 지하철 실시간 열차 위치

```bash
curl "http://localhost:8080/api/realtime/subway/location?line=2%ED%98%B8%EC%84%A0"
```

### 버스 도착 예정 (탑승 전)

```bash
# station_id는 /api/route/detail 응답의 버스 구간 station_id 값 사용
curl "http://localhost:8080/api/realtime/bus/arrival?station_id=157359"
```

### 버스 노선 위치 (탑승 후)

```bash
# bus_id는 /api/route/detail 응답의 버스 구간 bus_id 값 사용
curl "http://localhost:8080/api/realtime/bus/location?bus_id=1273"
```

### 요금 조회

```bash
curl "http://localhost:8080/api/fare?sx=127.0276&sy=37.4979&ex=126.9236&ey=37.5572"
```

---

## 실행 순서 요약

```
1. Zookeeper 실행
2. Kafka 실행
3. Valkey 실행
4. AI 서버 실행 (uvicorn)
5. 백엔드 서버 실행 (cargo run)
```

> **주의**: Kafka와 Valkey가 먼저 실행된 상태에서 백엔드를 시작해야 합니다.
