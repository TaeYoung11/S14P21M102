use actix_web::{web, App, HttpServer, HttpResponse};
use dotenvy::dotenv;
use std::env;
use utoipa::OpenApi;
use utoipa_swagger_ui::SwaggerUi;

mod services;
mod api;

pub struct AppState {
    pub odsay:      services::odsay::OdsayService,
    pub routes:     services::routes::RoutesService,
    pub kakao:      services::kakao::KakaoService,
    pub congestion: services::congestion::CongestionService,
    pub cache:      services::cache::CacheService,
    pub seoul:      services::seoul::SeoulService,
}

// OpenAPI 문서 정의 

#[derive(OpenApi)]
#[openapi(
    info(
        title = "AR 대중교통 내비게이션 API",
        version = "1.0.0",
        description = "AR 내비게이션 앱 백엔드 API. 경로 탐색, 실시간 지하철/버스 정보, 혼잡도 기반 정렬 제공."
    ),
    paths(
        api::route::search_route,
        api::route::search_route_detail,
        api::route::search_walking,
        api::realtime::get_train_location,
        api::realtime::get_arrival_info,
        api::realtime::get_bus_arrival,
        api::realtime::get_bus_location,
        api::fare::get_fare,
    ),
    components(
        schemas(
            api::route::RouteListResponse,
            api::route::RoutePathSchema,
            api::route::SegmentSchema,
            api::route::RouteDetailResponse,
            api::route::SegmentDetailSchema,
            api::route::StationSchema,
            api::realtime::TrainLocationResponse,
            api::realtime::ArrivalInfoResponse,
            api::fare::FareResponse,
        )
    ),
    tags(
        (name = "경로", description = "ODSay 기반 경로 탐색"),
        (name = "실시간", description = "지하철·버스 실시간 정보"),
        (name = "요금", description = "대중교통 요금 조회"),
    )
)]
struct ApiDoc;

// 서버 진입점

#[actix_web::main]
async fn main() -> std::io::Result<()> {

    dotenv().ok();

    let odsay_key  = env::var("ODSAY_API_KEY").expect("ODSAY_API_KEY가 설정되지 않았습니다");
    let tmap_key   = env::var("TMAP_API_KEY").expect("TMAP_API_KEY가 설정되지 않았습니다");
    let kakao_key  = env::var("KAKAO_API_KEY").expect("KAKAO_API_KEY가 설정되지 않았습니다");
    let seoul_key  = env::var("SEOUL_API_KEY").expect("SEOUL_API_KEY가 설정되지 않았습니다");
    let ai_url     = env::var("AI_SERVER_URL").expect("AI_SERVER_URL이 설정되지 않았습니다");
    let valkey_url = env::var("VALKEY_URL").unwrap_or("redis://127.0.0.1:6379".to_string());

    println!("서버 시작 : http://localhost:8080");
    println!("Swagger UI: http://localhost:8080/swagger-ui/");

    if let Ok(broker) = env::var("KAFKA_BROKER") {

        // Kafka Consumer 백그라운드 스폰
        let cache_for_consumer = services::cache::CacheService::new(&valkey_url);
        let consumer = services::kafka::KafkaConsumer::new(&broker, "ar-navigation-group");
        consumer.subscribe(&[
            "subway-train-location",
            "subway-arrival-info",
        ]);
        tokio::spawn(async move {
            consumer.run_background(cache_for_consumer).await;
        });
        println!("Kafka Consumer 백그라운드 스폰 완료");

        // Seoul 지하철 Kafka Producer 백그라운드 스폰
        let seoul_producer = services::seoul::SeoulService::new(seoul_key.clone());
        let kafka_producer = services::kafka::KafkaProducer::new(&broker);
        tokio::spawn(async move {
            services::seoul::run_subway_producer(seoul_producer, kafka_producer).await;
        });
        println!("Seoul 지하철 Kafka Producer 스폰 완료");

    } else {
        println!("KAFKA_BROKER 미설정 — Kafka Consumer/Producer 스킵");
    }

    let state = web::Data::new(AppState {
        odsay:      services::odsay::OdsayService::new(odsay_key),
        routes:     services::routes::RoutesService::new(tmap_key),
        kakao:      services::kakao::KakaoService::new(kakao_key),
        congestion: services::congestion::CongestionService::new(ai_url),
        cache:      services::cache::CacheService::new(&valkey_url),
        seoul:      services::seoul::SeoulService::new(seoul_key),
    });

    // OpenAPI JSON
    let openapi = ApiDoc::openapi();

    HttpServer::new(move || {

        let app = App::new()
            .app_data(state.clone())

            // Swagger UI
            .service(
                SwaggerUi::new("/swagger-ui/{_:.*}")
                    .url("/api-docs/openapi.json", openapi.clone())
            )

            // 헬스체크
            .route("/health", web::get().to(|| async {
                HttpResponse::Ok().body("Backend OK")
            }))

            // 경로
            .route("/api/route",         web::get().to(api::route::search_route))
            .route("/api/route/detail",  web::get().to(api::route::search_route_detail))
            .route("/api/route/walking", web::get().to(api::route::search_walking))

            // 실시간 지하철
            .route("/api/realtime/subway/location", web::get().to(api::realtime::get_train_location))
            .route("/api/realtime/subway/arrival",  web::get().to(api::realtime::get_arrival_info))

            // 실시간 버스
            .route("/api/realtime/bus/arrival",  web::get().to(api::realtime::get_bus_arrival))
            .route("/api/realtime/bus/location", web::get().to(api::realtime::get_bus_location))

            // 요금
            .route("/api/fare", web::get().to(api::fare::get_fare));

        // 테스트 라우트 (debug 빌드에서만 활성화)
        #[cfg(debug_assertions)]
        let app = app
            .route("/test/odsay",           web::get().to(test_odsay))
            .route("/test/routes",          web::get().to(test_routes))
            .route("/test/kakao",           web::get().to(test_kakao))
            .route("/test/congestion",      web::get().to(test_congestion))
            .route("/test/cache",           web::get().to(test_cache))
            .route("/test/kafka",           web::get().to(test_kafka))
            .route("/test/kafka/consume",   web::get().to(test_kafka_consume))
            .route("/test/subway/arrival",  web::get().to(test_subway_arrival))
            .route("/test/subway/location", web::get().to(test_subway_location));

        app

    }).bind("0.0.0.0:8080")?.run().await

}

// 테스트 핸들러 (debug 빌드 전용)

#[cfg(debug_assertions)]
async fn test_odsay(state: web::Data<AppState>) -> HttpResponse {
    match state.odsay.search_route(127.0365, 37.5009, 127.0276, 37.4979).await {
        Ok(result) => HttpResponse::Ok().json(result),
        Err(e)     => HttpResponse::InternalServerError().body(format!("에러: {}", e)),
    }
}

#[cfg(debug_assertions)]
async fn test_routes(state: web::Data<AppState>) -> HttpResponse {
    match state.routes.search_walking_route(37.5009, 127.0365, 37.4979, 127.0276).await {
        Ok(result) => HttpResponse::Ok().json(result),
        Err(e)     => HttpResponse::InternalServerError().body(format!("에러: {}", e)),
    }
}

#[cfg(debug_assertions)]
async fn test_kakao(state: web::Data<AppState>) -> HttpResponse {
    match state.kakao.address_to_coords("강남역").await {
        Ok(result) => HttpResponse::Ok().json(result),
        Err(e)     => HttpResponse::InternalServerError().body(format!("에러: {}", e)),
    }
}

#[cfg(debug_assertions)]
async fn test_congestion(state: web::Data<AppState>) -> HttpResponse {
    let req = services::congestion::CongestionRequest {
        day_type:     services::congestion::current_day_type(),
        time_slot:    services::congestion::current_time_slot(),
        line:         "2호선".to_string(),
        station_no:   222,
        station_name: "강남".to_string(),
        direction:    "하선".to_string(),
    };
    match state.congestion.predict(req).await {
        Ok(result) => HttpResponse::Ok().json(result),
        Err(e)     => HttpResponse::InternalServerError().body(format!("에러: {}", e)),
    }
}

#[cfg(debug_assertions)]
async fn test_cache(state: web::Data<AppState>) -> HttpResponse {
    let _ = state.cache.set_route("route:강남:역삼", "{\"test\":\"data\"}").await;
    match state.cache.get_route("route:강남:역삼").await {
        Ok(Some(val)) => HttpResponse::Ok().body(format!("캐시 조회 성공: {}", val)),
        Ok(None)      => HttpResponse::Ok().body("캐시 없음"),
        Err(e)        => HttpResponse::InternalServerError().body(format!("에러: {}", e)),
    }
}

#[cfg(debug_assertions)]
async fn test_kafka() -> HttpResponse {
    let broker = env::var("KAFKA_BROKER").unwrap();
    let producer = services::kafka::KafkaProducer::new(&broker);
    let payload = serde_json::json!({
        "station_id":   "222",
        "station_name": "강남",
        "line":         "2호선",
        "timestamp":    "2024-01-01T07:30:00"
    }).to_string();
    match producer.send_to_topic("subway-train-location", "222", &payload).await {
        Ok(_)  => HttpResponse::Ok().body("Kafka 전송 성공"),
        Err(e) => HttpResponse::InternalServerError().body(format!("에러: {}", e)),
    }
}

#[cfg(debug_assertions)]
async fn test_kafka_consume(state: web::Data<AppState>) -> HttpResponse {
    match state.cache.get_realtime("realtime:subway-location:222").await {
        Ok(Some(val)) => HttpResponse::Ok().body(format!("Valkey 저장 데이터: {}", val)),
        Ok(None)      => HttpResponse::Ok().body("아직 수신된 메시지 없음 (먼저 /test/kafka 호출)"),
        Err(e)        => HttpResponse::InternalServerError().body(format!("에러: {}", e)),
    }
}

#[cfg(debug_assertions)]
async fn test_subway_arrival(state: web::Data<AppState>) -> HttpResponse {
    match state.seoul.get_arrival_info("역삼").await {
        Ok(data) => HttpResponse::Ok().json(serde_json::json!({
            "station":  "역삼",
            "count":    data.len() as u64,
            "arrivals": data
        })),
        Err(e) => HttpResponse::InternalServerError().json(serde_json::json!({ "error": e })),
    }
}

#[cfg(debug_assertions)]
async fn test_subway_location(state: web::Data<AppState>) -> HttpResponse {
    match state.seoul.get_train_position("2호선").await {
        Ok(data) => HttpResponse::Ok().json(serde_json::json!({
            "line":   "2호선",
            "count":  data.len() as u64,
            "trains": data
        })),
        Err(e) => HttpResponse::InternalServerError().json(serde_json::json!({ "error": e })),
    }
}