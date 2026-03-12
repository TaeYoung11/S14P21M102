use actix_web::{get, web, HttpResponse};
use serde::{Deserialize, Serialize};
use crate::AppState;
use crate::services::seoul::{
    ArrivalInfoResult, SeoulService, TrainPositionResult,
    TOPIC_ARRIVAL_INFO, TOPIC_TRAIN_LOCATION,
};

/*
    쿼리 파라미터
*/

#[derive(Deserialize)]
pub struct LineQuery {

    pub line: String,

}

#[derive(Deserialize)]
pub struct StationQuery{

    pub station: String,

}

#[derive(Deserialize)]
pub struct BusStationQuery {

    pub station_id: String,

}

// 응답 래퍼

#[derive(Serialize)]
struct RealtimeResponse<T: Serialize> {
    source: String,
    data: T,
}

/*
    Handler
*/

// 실시간 열차 위치
pub async fn get_train_location(
    query: web::Query<LineQuery>,
    state: web::Data<AppState>,
) -> HttpResponse {
    let cache_key = format!("{}:{}", TOPIC_TRAIN_LOCATION, query.line);

    // Valkey 캐시 조회
    if let Ok(Some(cached)) = state.cache.get_realtime(&cache_key).await {

        if let Ok(data) = serde_json::from_str::<Vec<TrainPositionResult>>(&cached) {
        
            return HttpResponse::Ok().json(RealtimeResponse {
                source: "cache".to_string(),
                data,
            });
        
        }

    }

    // 캐시 미스 → Seoul API 직접 호출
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

// 실시간 도착 정보
pub async fn get_arrival_info(
    query: web::Query<StationQuery>,
    state: web::Data<AppState>,
) -> HttpResponse {
    let cache_key = format!("{}:{}", TOPIC_ARRIVAL_INFO, query.station);

    // Valkey 캐시 조회
    if let Ok(Some(cached)) = state.cache.get_realtime(&cache_key).await {
        
        if let Ok(data) = serde_json::from_str::<Vec<ArrivalInfoResult>>(&cached) {
            
            return HttpResponse::Ok().json(RealtimeResponse {
                source: "cache".to_string(),
                data,
            });

        }

    }

    // 캐시 미스 → Seoul API 직접 호출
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

// 실시간 버스 도착 정보
pub async fn get_bus_realtime(
    query: web::Query<BusStationQuery>,
    state: web::Data<AppState>,
) -> HttpResponse {
    let cache_key = format!("bus-realtime-location:{}", query.station_id);

    // Valkey 캐시 조회
    if let Ok(Some(cached)) = state.cache.get_realtime(&cache_key).await {
        
        return HttpResponse::Ok().json(serde_json::json!({
            "source": "cache",
            "data": serde_json::from_str::<serde_json::Value>(&cached)
                .unwrap_or(serde_json::Value::Null)
        }));

    }

    // ODSay 실시간 버스 도착 조회
    match state.odsay.get_bus_realtime(&query.station_id).await {
        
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

            eprintln!("버스 실시간 조회 실패: {}", e);
            HttpResponse::ServiceUnavailable().json(serde_json::json!({
                "error": "실시간 버스 조회 실패",
                "detail": e.to_string()
            }))

        }
    
    }

}