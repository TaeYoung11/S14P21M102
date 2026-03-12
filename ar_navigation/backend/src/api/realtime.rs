use actix_web::{web, HttpResponse};
use serde::{Deserialize, Serialize};
use utoipa::ToSchema;
use crate::AppState;
use crate::services::seoul::{
    ArrivalInfoResult, TrainPositionResult,
    TOPIC_ARRIVAL_INFO, TOPIC_TRAIN_LOCATION,
};

// 쿼리 파라미터

#[derive(Deserialize, ToSchema)]
pub struct LineQuery {
    pub line: String,
}

#[derive(Deserialize, ToSchema)]
pub struct StationQuery {
    pub station: String,
}

#[derive(Deserialize, ToSchema)]
pub struct BusArrivalQuery {
    pub station_id: String,
}

#[derive(Deserialize, ToSchema)]
pub struct BusLocationQuery {
    pub bus_id: String,
}

// 응답 스키마 (Swagger 문서용)

#[derive(Serialize, ToSchema)]
pub struct TrainLocationResponse {
    /// 데이터 출처 ("cache" 또는 "api")
    pub source: String,
    pub data: Vec<TrainPositionResult>,
}

#[derive(Serialize, ToSchema)]
pub struct ArrivalInfoResponse {
    /// 데이터 출처 ("cache" 또는 "api")
    pub source: String,
    pub data: Vec<ArrivalInfoResult>,
}

// 응답 래퍼 (내부용)

#[derive(Serialize)]
struct RealtimeResponse<T: Serialize> {
    source: String,
    data: T,
}

// 지하철 핸들러 

/// 실시간 열차 위치 조회
#[utoipa::path(
    get,
    path = "/api/realtime/subway/location",
    tag = "실시간",
    params(
        ("line" = String, Query, description = "호선명 (예: 2호선). 한글은 URL 인코딩 필요"),
    ),
    responses(
        (status = 200, description = "실시간 열차 위치 목록", body = TrainLocationResponse),
        (status = 503, description = "실시간 데이터 조회 실패"),
    )
)]
pub async fn get_train_location(
    query: web::Query<LineQuery>,
    state: web::Data<AppState>,
) -> HttpResponse {
    let cache_key = format!("{}:{}", TOPIC_TRAIN_LOCATION, query.line);

    if let Ok(Some(cached)) = state.cache.get_realtime(&cache_key).await {
        if let Ok(data) = serde_json::from_str::<Vec<TrainPositionResult>>(&cached) {
            return HttpResponse::Ok().json(RealtimeResponse {
                source: "cache".to_string(),
                data,
            });
        }
    }

    match state.seoul.get_train_position(&query.line).await {
        Ok(data) => {
            if let Ok(json) = serde_json::to_string(&data) {
                let _ = state.cache.set_realtime(&cache_key, &json).await;
            }
            HttpResponse::Ok().json(RealtimeResponse {
                source: "api".to_string(),
                data,
            })
        }
        Err(e) => {
            eprintln!("열차 위치 조회 실패: {}", e);
            HttpResponse::ServiceUnavailable().json(serde_json::json!({
                "error": "실시간 열차 위치 조회 실패",
                "detail": e
            }))
        }
    }
}

/// 실시간 지하철 도착정보 조회
#[utoipa::path(
    get,
    path = "/api/realtime/subway/arrival",
    tag = "실시간",
    params(
        ("station" = String, Query, description = "역명 (예: 강남). 한글은 URL 인코딩 필요"),
    ),
    responses(
        (status = 200, description = "실시간 도착정보 목록", body = ArrivalInfoResponse),
        (status = 503, description = "실시간 데이터 조회 실패"),
    )
)]
pub async fn get_arrival_info(
    query: web::Query<StationQuery>,
    state: web::Data<AppState>,
) -> HttpResponse {
    let cache_key = format!("{}:{}", TOPIC_ARRIVAL_INFO, query.station);

    if let Ok(Some(cached)) = state.cache.get_realtime(&cache_key).await {
        if let Ok(data) = serde_json::from_str::<Vec<ArrivalInfoResult>>(&cached) {
            return HttpResponse::Ok().json(RealtimeResponse {
                source: "cache".to_string(),
                data,
            });
        }
    }

    match state.seoul.get_arrival_info(&query.station).await {
        Ok(data) => {
            if let Ok(json) = serde_json::to_string(&data) {
                let _ = state.cache.set_realtime(&cache_key, &json).await;
            }
            HttpResponse::Ok().json(RealtimeResponse {
                source: "api".to_string(),
                data,
            })
        }
        Err(e) => {
            eprintln!("도착정보 조회 실패: {}", e);
            HttpResponse::ServiceUnavailable().json(serde_json::json!({
                "error": "실시간 도착정보 조회 실패",
                "detail": e
            }))
        }
    }
}

// ── 버스 핸들러 ───────────────────────────────────────────────────────────
#[utoipa::path(
    get,
    path = "/api/realtime/bus/arrival",
    tag = "실시간",
    params(
        ("station_id" = String, Query, description = "버스 정류장 ID. /api/route/detail 응답의 station_id 값 사용"),
    ),
    responses(
        (status = 200, description = "버스 도착 예정 정보"),
        (status = 503, description = "실시간 데이터 조회 실패"),
    )
)]
pub async fn get_bus_arrival(
    query: web::Query<BusArrivalQuery>,
    state: web::Data<AppState>,
) -> HttpResponse {
    let cache_key = format!("bus-arrival-info:{}", query.station_id);

    if let Ok(Some(cached)) = state.cache.get_realtime(&cache_key).await {
        return HttpResponse::Ok().json(serde_json::json!({
            "source": "cache",
            "data": serde_json::from_str::<serde_json::Value>(&cached)
                .unwrap_or(serde_json::Value::Null)
        }));
    }

    match state.odsay.get_bus_arrival(&query.station_id).await {
        Ok(data) => {
            if let Ok(json) = serde_json::to_string(&data) {
                let _ = state.cache.set_realtime(&cache_key, &json).await;
            }
            HttpResponse::Ok().json(serde_json::json!({
                "source": "api",
                "data": data
            }))
        }
        Err(e) => {
            eprintln!("버스 도착 예정 조회 실패: {}", e);
            HttpResponse::ServiceUnavailable().json(serde_json::json!({
                "error": "버스 도착 예정 조회 실패",
                "detail": e.to_string()
            }))
        }
    }
}

/// 버스 노선 실시간 위치 조회 (탑승 후)
#[utoipa::path(
    get,
    path = "/api/realtime/bus/location",
    tag = "실시간",
    params(
        ("bus_id" = String, Query, description = "버스 노선 ID. /api/route/detail 응답의 bus_id 값 사용"),
    ),
    responses(
        (status = 200, description = "버스 노선 실시간 위치 목록"),
        (status = 503, description = "실시간 데이터 조회 실패"),
    )
)]
pub async fn get_bus_location(
    query: web::Query<BusLocationQuery>,
    state: web::Data<AppState>,
) -> HttpResponse {
    let cache_key = format!("bus-realtime-location:{}", query.bus_id);

    if let Ok(Some(cached)) = state.cache.get_realtime(&cache_key).await {
        return HttpResponse::Ok().json(serde_json::json!({
            "source": "cache",
            "data": serde_json::from_str::<serde_json::Value>(&cached)
                .unwrap_or(serde_json::Value::Null)
        }));
    }

    match state.odsay.get_bus_realtime(&query.bus_id).await {
        Ok(data) => {
            if let Ok(json) = serde_json::to_string(&data) {
                let _ = state.cache.set_realtime(&cache_key, &json).await;
            }
            HttpResponse::Ok().json(serde_json::json!({
                "source": "api",
                "data": data
            }))
        }
        Err(e) => {
            eprintln!("버스 위치 조회 실패: {}", e);
            HttpResponse::ServiceUnavailable().json(serde_json::json!({
                "error": "버스 위치 조회 실패",
                "detail": e.to_string()
            }))
        }
    }
}