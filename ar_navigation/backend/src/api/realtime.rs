use actix_web::{web, HttpResponse};
use serde::Deserialize;
use std::env;
use crate::services;

#[derive(Deserialize)]
pub struct SubwayQuery {

    pub station_id: String,

}

#[derive(Deserialize)]
pub struct BusQuery {

    pub station_id: String,

}

pub async fn get_subway_realtime(query: web::Query<SubwayQuery>) -> HttpResponse {

    let api_key = env::var("ODSAY_API_KEY").unwrap();
    let service = services::odsay::OdsayService::new(api_key);

    match service.get_subway_realtime(&query.station_id).await{

        Ok(result) => HttpResponse::Ok().json(result),
        Err(e) => HttpResponse::InternalServerError().body(format!("에러: {}", e)),

    }

}

pub async fn get_bus_realtime(query: web::Query<BusQuery>) -> HttpResponse {

    let api_key = env::var("ODSAY_API_KEY").unwrap();
    let service = services::odsay::OdsayService::new(api_key);

    match service.get_bus_realtime(&query.station_id).await {

        Ok(result) => HttpResponse::Ok().json(result),
        Err(e) => HttpResponse::InternalServerError().body(format!("에러: {}", e)),

    }

}