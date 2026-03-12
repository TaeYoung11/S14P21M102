use actix_web::{web, HttpResponse};
use serde::Deserialize;
use crate::AppState;
use crate::services::odsay::OdsayService;

#[derive(Deserialize)]
pub struct RouteQuery {
    pub sx: f64,
    pub sy: f64,
    pub ex: f64,
    pub ey: f64,
}

#[derive(Deserialize)]
pub struct RouteDetailQuery {
    pub sx: f64,
    pub sy: f64,
    pub ex: f64,
    pub ey: f64,
    pub path_index: Option<usize>,
}

pub async fn search_route(
    state: web::Data<AppState>,
    query: web::Query<RouteQuery>,
) -> HttpResponse {

    match state.odsay.search_route(query.sx, query.sy, query.ex, query.ey).await {
        Ok(raw) => {
            let result = OdsayService::to_route_list(&raw);
            HttpResponse::Ok().json(result)
        }
        Err(e) => HttpResponse::InternalServerError().body(format!("에러: {}", e)),
    }

}

pub async fn search_route_detail(
    state: web::Data<AppState>,
    query: web::Query<RouteDetailQuery>,
) -> HttpResponse {

    match state.odsay.search_route(query.sx, query.sy, query.ex, query.ey).await {
        Ok(raw) => {
            let path_index = query.path_index.unwrap_or(0);
            match OdsayService::to_route_detail(&raw, path_index) {
                Some(detail) => HttpResponse::Ok().json(detail),
                None => HttpResponse::NotFound().body("해당 경로를 찾을 수 없습니다."),
            }
        }
        Err(e) => HttpResponse::InternalServerError().body(format!("에러: {}", e)),
    }

}

pub async fn search_walking(
    state: web::Data<AppState>,
    query: web::Query<RouteQuery>,
) -> HttpResponse {

    match state.routes.search_walking_route(query.sy, query.sx, query.ey, query.ex).await {
        Ok(result) => HttpResponse::Ok().json(result),
        Err(e)     => HttpResponse::InternalServerError().body(format!("에러: {}", e)),
    }

}