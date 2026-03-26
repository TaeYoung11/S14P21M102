use crate::AppState;
use crate::services;
use actix_web::{HttpResponse, web};
use serde::{Deserialize, Serialize};
use utoipa::ToSchema;

// 쿼리 파라미터

#[derive(Deserialize, ToSchema)]
pub struct FareQuery {
    /// 출발지 경도
    pub sx: f64,
    /// 출발지 위도
    pub sy: f64,
    /// 목적지 경도
    pub ex: f64,
    /// 목적지 위도
    pub ey: f64,
    /// 경로 인덱스 (기본값: 0). /route 응답의 path_index 값 사용
    pub path_index: Option<usize>,
}

// 응답 스키마 (Swagger 문서용)

#[derive(Serialize, ToSchema)]
pub struct FareResponse {
    /// 총 요금 (원)
    pub total_fare: i32,
    /// 총 환승 횟수
    pub total_transfer_count: i32,
    /// 버스 환승 횟수
    pub bus_transfer_count: i32,
    /// 지하철 환승 횟수
    pub subway_transfer_count: i32,
}

// 핸들러

/// 경로 요금 조회
#[utoipa::path(
    get,
    path = "/fare",
    tag = "요금",
    params(
        ("sx" = f64, Query, description = "출발지 경도"),
        ("sy" = f64, Query, description = "출발지 위도"),
        ("ex" = f64, Query, description = "목적지 경도"),
        ("ey" = f64, Query, description = "목적지 위도"),
        ("path_index" = Option<usize>, Query, description = "경로 인덱스. 기본값: 0"),
    ),
    responses(
        (status = 200, description = "요금 정보", body = FareResponse),
        (status = 404, description = "요금 정보 없음"),
        (status = 500, description = "조회 실패"),
    )
)]
pub async fn get_fare(state: web::Data<AppState>, query: web::Query<FareQuery>) -> HttpResponse {
    match state
        .odsay
        .search_route(query.sx, query.sy, query.ex, query.ey)
        .await
    {
        Ok(response) => {
            let path_index = query.path_index.unwrap_or(0);
            match services::odsay::OdsayService::extract_fare(&response, path_index) {
                Some(fare) => HttpResponse::Ok().json(fare),
                None => HttpResponse::NotFound().body("요금 정보를 찾을 수 없습니다."),
            }
        }
        Err(e) => HttpResponse::InternalServerError().body(format!("에러: {}", e)),
    }
}
