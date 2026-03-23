use actix_web::{App, HttpResponse, HttpServer, web};
use actix_web_prom::PrometheusMetricsBuilder;
use dotenvy::dotenv;
use std::collections::HashMap;
use std::env;
use std::sync::Arc;
use std::sync::atomic::AtomicUsize;
use std::time::Instant;
use tokio::sync::Mutex;
use utoipa::OpenApi;
use utoipa_swagger_ui::SwaggerUi;

mod api;
mod services;

pub struct AppState {
    pub odsay:         services::odsay::OdsayService,
    pub routes:        services::routes::RoutesService,
    pub kakao:         services::kakao::KakaoService,
    pub congestion:    services::congestion::CongestionService,
    pub cache:         services::cache::CacheService,
    pub seoul:         services::seoul::SeoulService,
    pub gyeonggi:      services::gyeonggi::GyeonggiService,
    pub is_navigating: Arc<AtomicUsize>,
    pub nav_sessions:  Arc<Mutex<HashMap<String, Instant>>>,
    pub config:        services::config::SharedConfig,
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
        api::route::get_lane_graphic,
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

    let odsay_key = env::var("ODSAY_API_KEY").expect("ODSAY_API_KEY가 설정되지 않았습니다");
    let tmap_key = env::var("TMAP_API_KEY").expect("TMAP_API_KEY가 설정되지 않았습니다");
    let kakao_key = env::var("KAKAO_API_KEY").expect("KAKAO_API_KEY가 설정되지 않았습니다");
    let seoul_key = env::var("SEOUL_API_KEY").expect("SEOUL_API_KEY가 설정되지 않았습니다");
    let gyeonggi_key = env::var("GYEONGGI_API_KEY").expect("GYEONGGI_API_KEY가 설정되지 않았습니다");
    let ai_url = env::var("AI_SERVER_URL").expect("AI_SERVER_URL이 설정되지 않았습니다");
    let valkey_url = env::var("VALKEY_URL").unwrap_or("redis://127.0.0.1:6379".to_string());

    let is_navigating = Arc::new(AtomicUsize::new(0));
    let nav_sessions: Arc<Mutex<HashMap<String, Instant>>> = Arc::new(Mutex::new(HashMap::new()));

    let subway_lines: Vec<String> = env::var("SUBWAY_LINES")
        .unwrap_or("2호선".to_string())
        .split(',')
        .map(|s| s.trim().to_string())
        .collect();

    let subway_stations: Vec<String> = env::var("SUBWAY_STATIONS")
        .unwrap_or("역삼,강남".to_string())
        .split(',')
        .map(|s| s.trim().to_string())
        .collect();

    let config = services::config::new_shared_config(
        services::config::DynamicConfig::new(
            odsay_key,
            tmap_key,
            kakao_key,
            seoul_key,
            gyeonggi_key,
            ai_url,
            subway_lines,
            subway_stations,
        )
    );
    
    if let Ok(broker) = env::var("KAFKA_BROKER") {
        let cache_for_consumer = services::cache::CacheService::new(&valkey_url);
        let consumer = services::kafka::KafkaConsumer::new(&broker, "ar-navigation-group");
        consumer.subscribe(&["subway-train-location", "subway-arrival-info"]);
        tokio::spawn(async move {
            consumer.run_background(cache_for_consumer).await;
        });
        println!("Kafka Consumer 백그라운드 스폰 완료");

        let seoul_producer = services::seoul::SeoulService::new(Arc::clone(&config));
        let kafka_producer = services::kafka::KafkaProducer::new(&broker);
        let is_nav_clone   = Arc::clone(&is_navigating);
        let sessions_clone = Arc::clone(&nav_sessions);
        let config_clone   = Arc::clone(&config);

        tokio::spawn(async move {
            services::seoul::run_subway_producer(
                seoul_producer,
                kafka_producer,
                is_nav_clone,
                sessions_clone,
                config_clone,
            ).await;
        });
        println!("Seoul 지하철 Kafka Producer 스폰 완료");
    } else {
        println!("KAFKA_BROKER 미설정 — Kafka 스킵");
    }

    let state = web::Data::new(AppState {
        odsay:         services::odsay::OdsayService::new(Arc::clone(&config)),
        routes:        services::routes::RoutesService::new(Arc::clone(&config)),
        kakao:         services::kakao::KakaoService::new(Arc::clone(&config)),
        congestion:    services::congestion::CongestionService::new(Arc::clone(&config)),
        cache:         services::cache::CacheService::new(&valkey_url),
        seoul:         services::seoul::SeoulService::new(Arc::clone(&config)),
        gyeonggi:      services::gyeonggi::GyeonggiService::new(Arc::clone(&config)),
        is_navigating: Arc::clone(&is_navigating),
        nav_sessions:  Arc::clone(&nav_sessions),
        config:        Arc::clone(&config),
    });

    let openapi = ApiDoc::openapi();

    let prometheus = PrometheusMetricsBuilder::new("backend")
        .endpoint("/metrics")
        .build()
        .unwrap();

    HttpServer::new(move || {
        App::new()
            .wrap(prometheus.clone())
            .app_data(state.clone())
            .service(
                SwaggerUi::new("/swagger-ui/{_:.*}").url("/api-docs/openapi.json", openapi.clone()),
            )
            .route(
                "/health",
                web::get().to(|| async { HttpResponse::Ok().body("Backend OK") }),
            )
            .route("/route", web::get().to(api::route::search_route))
            .route(
                "/route/detail",
                web::get().to(api::route::search_route_detail),
            )
            .route("/route/walking", web::get().to(api::route::search_walking))
            .route(
                "/realtime/subway/location",
                web::get().to(api::realtime::get_train_location),
            )
            .route(
                "/realtime/subway/arrival",
                web::get().to(api::realtime::get_arrival_info),
            )
            .route(
                "/realtime/bus/arrival",
                web::get().to(api::realtime::get_bus_arrival),
            )
            .route(
                "/realtime/bus/location",
                web::get().to(api::realtime::get_bus_location),
            )
            .route("/fare", web::get().to(api::fare::get_fare))
            .route(
                "/navigation/start",
                web::post().to(api::navigation::navigation_start),
            )
            .route(
                "/navigation/stop",
                web::post().to(api::navigation::navigation_stop),
            )
            .route("/route/lane", web::get().to(api::route::get_lane_graphic))
            .route("/admin/config", web::get().to(api::admin::get_config))
            .route("/admin/config", web::post().to(api::admin::update_config))
    })
    .bind(format!("0.0.0.0:{}", env::var("PORT").unwrap_or("8080".to_string())))?
    .run()
    .await
}
