use actix_web::{web, HttpResponse};
use serde::Deserialize;
use std::env;
use crate::services;

#[derive(Deserialize)]
pub struct FareQuery {

    pub sx: f64,
    pub sy: f64,
    pub ex: f64,
    pub ey: f64,
    pub path_index: Option<usize>,

}

pub async fn get_fare(query: web::Query<FareQuery>) -> HttpResponse {

    let api_key = env::var("ODSAY_API_KEY").unwrap();
    let service = services::odsay::OdsayService::new(api_key);

    match service.search_route(query.sx, query.sy, query.ex, query.ey).await {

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