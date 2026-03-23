use crate::AppState;
use crate::services::congestion::{CongestionRequest, current_day_type, current_time_slot};
use crate::services::odsay::OdsayService;
use actix_web::{HttpResponse, web};
use serde::{Deserialize, Serialize};
use utoipa::ToSchema;

// 쿼리 파라미터
#[derive(Deserialize, ToSchema)]
pub struct RouteQuery {
    /// 출발지 경도 (예: 127.0276)
    pub sx: f64,
    /// 출발지 위도 (예: 37.4979)
    pub sy: f64,
    /// 목적지 경도 (예: 126.9236)
    pub ex: f64,
    /// 목적지 위도 (예: 37.5572)
    pub ey: f64,
}

#[derive(Deserialize, ToSchema)]
pub struct RouteDetailQuery {
    /// 출발지 경도
    pub sx: f64,
    /// 출발지 위도
    pub sy: f64,
    /// 목적지 경도
    pub ex: f64,
    /// 목적지 위도
    pub ey: f64,
    /// 조회할 경로 인덱스 (기본값: 0). /route 응답의 path_index 값 사용
    pub path_index: Option<usize>,
}

#[derive(Deserialize, ToSchema)]
pub struct LaneQuery {
    pub map_object: String,
}

// 응답 스키마 (Swagger 문서용)

#[derive(Serialize, ToSchema)]
pub struct SegmentSchema {
    /// 교통 수단 (1: 지하철, 2: 버스, 3: 도보)
    pub traffic_type: i32,
    /// 구간 소요시간 (분)
    pub section_time: i32,
    /// 구간 거리 (m)
    pub distance: i32,
    /// 출발 정류장/역 이름
    pub start_name: Option<String>,
    /// 도착 정류장/역 이름
    pub end_name: Option<String>,
    /// 버스 번호 또는 지하철 호선명
    pub lane_name: Option<String>,
}

#[derive(Serialize, ToSchema)]
pub struct RoutePathSchema {
    /// ODSay 원본 경로 인덱스
    pub path_index: usize,
    /// 경로 유형 (1: 지하철 위주, 2: 버스 위주, 3: 혼합)
    pub path_type: i32,
    /// 총 소요시간 (분)
    pub total_time: i32,
    /// 총 거리 (m)
    pub total_distance: f64,
    /// 요금 (원)
    pub total_fare: i32,
    /// 총 도보 거리 (m)
    pub total_walk: i32,
    /// 버스 환승 횟수
    pub bus_count: i32,
    /// 지하철 환승 횟수
    pub subway_count: i32,
    /// 첫 출발지 이름
    pub first_start: String,
    /// 최종 도착지 이름
    pub last_end: String,
    /// 구간 목록
    pub segments: Vec<SegmentSchema>,
}

#[derive(Serialize, ToSchema)]
pub struct RouteListResponse {
    /// 혼잡도 낮은 순으로 정렬된 경로 목록
    pub paths: Vec<RoutePathSchema>,
}

#[derive(Serialize, ToSchema)]
pub struct StationSchema {
    /// 정류장 순번
    pub index: i32,
    /// 정류장/역 이름
    pub name: String,
    /// 경도
    pub x: f64,
    /// 위도
    pub y: f64,
    /// 정류장 ID (버스 도착 예정 조회용)
    pub station_id: Option<i64>,
}

#[derive(Serialize, ToSchema)]
pub struct SegmentDetailSchema {
    /// 교통 수단 (1: 지하철, 2: 버스, 3: 도보)
    pub traffic_type: i32,
    /// 구간 소요시간 (분)
    pub section_time: i32,
    /// 구간 거리 (m)
    pub distance: i32,
    pub start_name: Option<String>,
    pub end_name: Option<String>,
    pub lane_name: Option<String>,
    /// 출발 경도
    pub start_x: Option<f64>,
    /// 출발 위도
    pub start_y: Option<f64>,
    /// 도착 경도
    pub end_x: Option<f64>,
    /// 도착 위도
    pub end_y: Option<f64>,
    /// 경유 정류장/역 목록 (AR waypoint용)
    pub stations: Vec<StationSchema>,
    /// 지하철 출발 출구 경도
    pub start_exit_x: Option<f64>,
    /// 지하철 출발 출구 위도
    pub start_exit_y: Option<f64>,
    /// 지하철 도착 출구 경도
    pub end_exit_x: Option<f64>,
    /// 지하철 도착 출구 위도
    pub end_exit_y: Option<f64>,
    pub start_exit_no: Option<String>,
    pub end_exit_no: Option<String>,
    /// 버스 정류장 ID (탑승 전 도착 예정 조회용)
    pub station_id: Option<i64>,
    /// 버스 노선 ID (탑승 후 위치 추적용)
    pub bus_id: Option<i64>,
    pub bus_local_id: Option<String>,
    pub local_station_id: Option<String>,
    pub map_object: Option<String>,
}

#[derive(Serialize, ToSchema)]
pub struct RouteDetailResponse {
    pub path_index: usize,
    pub path_type: i32,
    pub total_time: i32,
    pub total_fare: i32,
    pub total_walk: i32,
    pub segments: Vec<SegmentDetailSchema>,
}

fn haversine_distance(sx: f64, sy: f64, ex: f64, ey: f64) -> f64 {
    let r = 6371000.0_f64;
    let lat1 = sy.to_radians();
    let lat2 = ey.to_radians();
    let d_lat = (ey - sy).to_radians();
    let d_lng = (ex - sx).to_radians();

    let a = (d_lat / 2.0).sin().powi(2) + lat1.cos() * lat2.cos() * (d_lng / 2.0).sin().powi(2);
    let c = 2.0 * a.sqrt().atan2((1.0 - a).sqrt());

    r * c
}

// 핸들러

/// 혼잡도 정렬 경로 목록 조회
#[utoipa::path(
    get,
    path = "/route",
    tag = "경로",
    params(
        ("sx" = f64, Query, description = "출발지 경도 (예: 127.0276)"),
        ("sy" = f64, Query, description = "출발지 위도 (예: 37.4979)"),
        ("ex" = f64, Query, description = "목적지 경도 (예: 126.9236)"),
        ("ey" = f64, Query, description = "목적지 위도 (예: 37.5572)"),
    ),
    responses(
        (status = 200, description = "혼잡도 정렬 경로 목록", body = RouteListResponse),
        (status = 500, description = "경로 조회 실패"),
    )
)]

pub async fn search_route(
    state: web::Data<AppState>,
    query: web::Query<RouteQuery>,
) -> HttpResponse {
    let distance = haversine_distance(query.sx, query.sy, query.ex, query.ey);
    println!("[Route] 거리: {:.0}m → 도보 + 대중교통 동시 탐색", distance);

    let cache_key = format!(
        "route:list:{:.4}:{:.4}:{:.4}:{:.4}",
        query.sx, query.sy, query.ex, query.ey
    );

    if let Ok(Some(cached)) = state.cache.get_route(&cache_key).await {
        return HttpResponse::Ok()
            .content_type("application/json")
            .body(cached);
    }

    // 도보 + 대중교통 동시 탐색
    let (walking_result, transit_raw) = tokio::join!(
        state
            .routes
            .search_walking_route(query.sy, query.sx, query.ey, query.ex),
        state
            .odsay
            .search_route(query.sx, query.sy, query.ex, query.ey),
    );

    match &transit_raw {
        Ok(raw) => println!("[ODSay 원본]: {:.300}", raw.to_string()),
        Err(e)  => println!("[ODSay 에러]: {}", e),
    }

    // 도보 결과
    let walking = match walking_result {
        Ok(r) => Some(r),
        Err(e) => {
            eprintln!("[Route] 도보 조회 실패: {}", e);
            None
        }
    };

    // 대중교통 결과
    let transit = match transit_raw {
        Ok(raw) => {
            let mut result = OdsayService::to_route_list(&raw);

            // 혼잡도 정렬
            let day_type = current_day_type();
            let time_slot = current_time_slot();
            let known_lines = [
                "1호선", "2호선", "3호선", "4호선", "5호선", "6호선", "7호선", "8호선",
            ];

            let mut batch_requests: Vec<CongestionRequest> = vec![];
            let mut path_segment_map: Vec<(usize, usize)> = vec![];

            for (path_idx, path) in result.paths.iter().enumerate() {
                for (seg_idx, seg) in path.segments.iter().enumerate() {
                    if seg.traffic_type == 1 {
                        if let Some(lane_name) = &seg.lane_name {
                            if let (Some(start_name), Some(_end_name)) =
                                (&seg.start_name, &seg.end_name)
                            {
                                let line_name = lane_name
                                    .replace("수도권 ", "")
                                    .replace("(급행)", "")
                                    .trim()
                                    .to_string();

                                if !known_lines.contains(&line_name.as_str()) {
                                    continue;
                                }

                                batch_requests.push(CongestionRequest {
                                    day_type: day_type.clone(),
                                    line: line_name,
                                    station_no: 0,
                                    station_name: start_name.clone(),
                                    direction: "상선".to_string(),
                                    time_slot,
                                });
                                path_segment_map.push((path_idx, seg_idx));
                            }
                        }
                    }
                }
            }

            if !batch_requests.is_empty() {
                if let Ok(predictions) = state.congestion.predict_batch(batch_requests).await {
                    let mut path_congestion: Vec<(usize, f64, usize)> = result
                        .paths
                        .iter()
                        .enumerate()
                        .map(|(i, _)| (i, 0.0_f64, 0_usize))
                        .collect();

                    for (pred, (path_idx, _)) in predictions.iter().zip(path_segment_map.iter()) {
                        path_congestion[*path_idx].1 += pred.congestion;
                        path_congestion[*path_idx].2 += 1;
                    }

                    let mut scored: Vec<(usize, f64)> = path_congestion
                        .iter()
                        .map(|(idx, total, count)| {
                            let avg = if *count > 0 {
                                total / *count as f64
                            } else {
                                50.0
                            };
                            (*idx, avg)
                        })
                        .collect();

                    scored
                        .sort_by(|a, b| a.1.partial_cmp(&b.1).unwrap_or(std::cmp::Ordering::Equal));

                    result.paths = scored
                        .iter()
                        .map(|(idx, _)| result.paths[*idx].clone())
                        .collect();
                }
            }

            Some(result)
        }
        Err(e) => {
            eprintln!("[Route] 대중교통 조회 실패: {}", e);
            None
        }
    };

    let response = serde_json::json!({
        "distance_m": distance as i64,
        "walking": walking,
        "transit": transit,
    });

    if let Ok(json) = serde_json::to_string(&response) {
        let _ = state.cache.set_route(&cache_key, &json).await;
        return HttpResponse::Ok()
            .content_type("application/json")
            .body(json);
    }

    HttpResponse::Ok().json(response)
}

/// 경로 상세 조회 (AR waypoint 포함)
#[utoipa::path(
    get,
    path = "/route/detail",
    tag = "경로",
    params(
        ("sx" = f64, Query, description = "출발지 경도"),
        ("sy" = f64, Query, description = "출발지 위도"),
        ("ex" = f64, Query, description = "목적지 경도"),
        ("ey" = f64, Query, description = "목적지 위도"),
        ("path_index" = Option<usize>, Query, description = "/route 응답의 path_index 값. 기본값: 0"),
    ),
    responses(
        (status = 200, description = "경로 상세 정보", body = RouteDetailResponse),
        (status = 404, description = "해당 경로 없음"),
        (status = 500, description = "경로 조회 실패"),
    )
)]
pub async fn search_route_detail(
    state: web::Data<AppState>,
    query: web::Query<RouteDetailQuery>,
) -> HttpResponse {
    let path_index = query.path_index.unwrap_or(0);
    let cache_key = format!(
        "route:detail:{:.4}:{:.4}:{:.4}:{:.4}:{}",
        query.sx, query.sy, query.ex, query.ey, path_index
    );

    if let Ok(Some(cached)) = state.cache.get_route(&cache_key).await {
        return HttpResponse::Ok()
            .content_type("application/json")
            .body(cached);
    }

    match state
        .odsay
        .search_route(query.sx, query.sy, query.ex, query.ey)
        .await
    {
        Ok(raw) => match OdsayService::to_route_detail(&raw, path_index) {
            Some(detail) => {
                if let Ok(json) = serde_json::to_string(&detail) {
                    let _ = state.cache.set_route(&cache_key, &json).await;
                    return HttpResponse::Ok()
                        .content_type("application/json")
                        .body(json);
                }
                HttpResponse::Ok().json(detail)
            }
            None => HttpResponse::NotFound().body("해당 경로를 찾을 수 없습니다."),
        },
        Err(e) => HttpResponse::InternalServerError().body(format!("에러: {}", e)),
    }
}

/// 도보 경로 조회
/// TMap 보행자 경로 API를 통해 도보 구간의 상세 경로(GeoJSON)를 반환합니다.
#[utoipa::path(
    get,
    path = "/route/walking",
    tag = "경로",
    params(
        ("sx" = f64, Query, description = "출발지 경도"),
        ("sy" = f64, Query, description = "출발지 위도"),
        ("ex" = f64, Query, description = "목적지 경도"),
        ("ey" = f64, Query, description = "목적지 위도"),
    ),
    responses(
        (status = 200, description = "TMap 도보 경로 GeoJSON"),
        (status = 500, description = "경로 조회 실패"),
    )
)]
pub async fn search_walking(
    state: web::Data<AppState>,
    query: web::Query<RouteQuery>,
) -> HttpResponse {
    match state
        .routes
        .search_walking_route(query.sy, query.sx, query.ey, query.ex)
        .await
    {
        Ok(result) => HttpResponse::Ok().json(result),
        Err(e) => HttpResponse::InternalServerError().body(format!("에러: {}", e)),
    }
}

/// 노선 그래픽 데이터 조회 (실제 도로/철로 좌표)
#[utoipa::path(
    get,
    path = "/route/lane",
    tag = "경로",
    params(
        ("map_object" = String, Query, description = "경로 탐색 결과의 mapObject 값"),
    ),
    responses(
        (status = 200, description = "노선 그래픽 좌표 데이터"),
        (status = 500, description = "조회 실패"),
    )
)]
pub async fn get_lane_graphic(
    state: web::Data<AppState>,
    query: web::Query<LaneQuery>,
) -> HttpResponse {
    match state.odsay.get_lane_graphic(&query.map_object).await {
        Ok(result) => HttpResponse::Ok().json(result),
        Err(e) => HttpResponse::InternalServerError().body(format!("노선 그래픽 조회 실패: {}", e)),
    }
}
