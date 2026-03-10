use actix_web::{web, HttpResponse};
use serde::{Deserialize, Serialize};
use std::env;
use crate::services;

#[derive(Deserialize)]
pub struct RouteQuery{

    pub sx: f64,
    pub sy: f64,
    pub ex: f64,
    pub ey: f64,

}

pub async fn search_route(query: web::Query<RouteQuery>) -> HttpResponse {

    let api_key = env::var("ODSAY_API_KEY").unwrap();
    let service = services::odsay::OdsayService::new(api_key);

    match service.search_route(query.sx, query.sy, query.ex, query.ey).await {

        Ok(result) => HttpResponse::Ok().json(result),
        Err(e) => HttpResponse::InternalServerError().body(format!("에러: {}", e)),

    }

}

pub async fn search_walking(query: web::Query<RouteQuery>) -> HttpResponse {

    let api_key = env::var("TMAP_API_KEY").unwrap();
    let service = services::routes::RoutesService::new(api_key);

    match service.search_walking_route(query.sy, query.sx, query.ey, query.ex).await{

        Ok(result) => HttpResponse::Ok().json(result),
        Err(e) => HttpResponse::InternalServerError().body(format!("에러: {}", e)),

    }

}