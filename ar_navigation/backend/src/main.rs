use actix_web::{web, App, HttpServer, HttpResponse};
use dotenvy::dotenv;
use std::env;

mod services;
// mod api;
// mod models;

#[actix_web::main]
async fn main() -> std::io::Result<()> {

    dotenv().ok();

    let odsay_key = env::var("ODSAY_API_KEY").expect("ODSAY_API_KEY가 설정되지 않았습니다");

    println!("API KEY: {}", odsay_key);
    println!("서버 시작 : http://localhost:8080");

    HttpServer::new(move || {

        App::new().route("/health", web::get().to(|| async {
            
            HttpResponse::Ok().body("Backend OK")

        }))
        .route("/test/odsay", web::get().to(test_odsay))
        .route("/test/routes", web::get().to(test_routes))
        .route("/test/kakao", web::get().to(test_kakao))
        .route("/test/congestion", web::get().to(test_congestion))

    }).bind("127.0.0.1:8080")?.run().await

}

/* 
    테스트용 Handler
*/

// 역삼역 -> 강남역
async fn test_odsay() -> HttpResponse {

    let api_key = env::var("ODSAY_API_KEY").unwrap();
    let service = services::odsay::OdsayService::new(api_key);

    match service.search_route(
        
        127.0365,  // 역삼역 경도
        37.5009,   // 역삼역 위도
        127.0276,  // 강남역 경도
        37.4979,   // 강남역 위도
    
    ).await{

        Ok(result)=>HttpResponse::Ok().json(result),
        Err(e) => HttpResponse::InternalServerError().body(format!("에러: {}", e)),

    }

}

async fn test_routes() -> HttpResponse {

    let api_key = env::var("TMAP_API_KEY").unwrap();
    let service = services::routes::RoutesService::new(api_key);

    match service.search_walking_route(

        37.5009,   // 역삼역 위도
        127.0365,  // 역삼역 경도
        37.4979,   // 강남역 위도
        127.0276,  // 강남역 경도
    
    ).await {

        Ok(result) => HttpResponse::Ok().json(result),
        Err(e) => HttpResponse::InternalServerError().body(format!("에러: {}", e)),

    }

}

async fn test_kakao() -> HttpResponse {

    let api_key = env::var("KAKAO_API_KEY").unwrap();
    let service = services::kakao::KakaoService::new(api_key);

    match service.address_to_coords("강남역").await {
        
        Ok(result) => HttpResponse::Ok().json(result),
        Err(e) => HttpResponse::InternalServerError()
            .body(format!("에러: {}", e)),
    
    }

}

async fn test_congestion() -> HttpResponse {

    let ai_url = env::var("AI_SERVER_URL").unwrap();
    let service = services::congestion::CongestionService::new(ai_url);

    let req = services::congestion::CongestionRequest {

        day_type: "평일".to_string(),
        line: "2호선".to_string(),
        station_no: 222,
        station_name: "강남".to_string(),
        direction: "하선".to_string(),
        time_slot: 15,

    };

    match service.predict(req).await {

        Ok(result) => HttpResponse::Ok().json(result),
        Err(e) => HttpResponse::InternalServerError().body(format!("에러: {}", e)),

    }

}