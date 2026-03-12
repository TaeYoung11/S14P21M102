use actix_web::{web, HttpResponse};
use serde::Deserialize;
use crate::AppState;
use crate::services::odsay::OdsayService;
use crate::services::congestion::{CongestionRequest, current_day_type, current_time_slot};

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

/// 경로 목록 조회 + 혼잡도 기반 정렬
pub async fn search_route(
    state: web::Data<AppState>,
    query: web::Query<RouteQuery>,
) -> HttpResponse {

    // 캐시 키 (좌표 소수점 4자리 고정)
    let cache_key = format!(
        "route:list:{:.4}:{:.4}:{:.4}:{:.4}",
        query.sx, query.sy, query.ex, query.ey
    );

    // Valkey 캐시 조회
    if let Ok(Some(cached)) = state.cache.get_route(&cache_key).await {
        return HttpResponse::Ok()
            .content_type("application/json")
            .body(cached);
    }

    // ODSay 경로 조회
    let raw = match state.odsay.search_route(query.sx, query.sy, query.ex, query.ey).await {
        Ok(r)  => r,
        Err(e) => return HttpResponse::InternalServerError().body(format!("에러: {}", e)),
    };

    let mut result = OdsayService::to_route_list(&raw);

    // 혼잡도 배치 예측 → 정렬
    let day_type  = current_day_type();
    let time_slot = current_time_slot();
    let known_lines = ["1호선","2호선","3호선","4호선","5호선","6호선","7호선","8호선"];

    let mut batch_requests: Vec<CongestionRequest> = vec![];
    let mut path_segment_map: Vec<(usize, usize)> = vec![];

    for (path_idx, path) in result.paths.iter().enumerate() {
        for (seg_idx, seg) in path.segments.iter().enumerate() {
            if seg.traffic_type == 1 {
                if let Some(lane_name) = &seg.lane_name {
                    if let (Some(start_name), Some(_end_name)) = (&seg.start_name, &seg.end_name) {
                        let line_name = lane_name
                            .replace("수도권 ", "")
                            .replace("(급행)", "")
                            .trim()
                            .to_string();

                        if !known_lines.contains(&line_name.as_str()) {
                            continue;
                        }

                        batch_requests.push(CongestionRequest {
                            day_type:     day_type.clone(),
                            line:         line_name,
                            station_no:   0,
                            station_name: start_name.clone(),
                            direction:    "상선".to_string(),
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
            let mut path_congestion: Vec<(usize, f64, usize)> = result.paths.iter()
                .enumerate()
                .map(|(i, _)| (i, 0.0_f64, 0_usize))
                .collect();

            for (pred, (path_idx, _)) in predictions.iter().zip(path_segment_map.iter()) {
                path_congestion[*path_idx].1 += pred.congestion;
                path_congestion[*path_idx].2 += 1;
            }

            let mut scored: Vec<(usize, f64)> = path_congestion.iter()
                .map(|(idx, total, count)| {
                    let avg = if *count > 0 { total / *count as f64 } else { 50.0 };
                    (*idx, avg)
                })
                .collect();

            scored.sort_by(|a, b| a.1.partial_cmp(&b.1).unwrap_or(std::cmp::Ordering::Equal));

            result.paths = scored.iter()
                .map(|(idx, _)| result.paths[*idx].clone())
                .collect();
        }
    }

    // Valkey 캐시 저장 (TTL 5분)
    if let Ok(json) = serde_json::to_string(&result) {
        let _ = state.cache.set_route(&cache_key, &json).await;
        return HttpResponse::Ok()
            .content_type("application/json")
            .body(json);
    }

    HttpResponse::Ok().json(result)
}

/// 경로 상세 조회
pub async fn search_route_detail(
    state: web::Data<AppState>,
    query: web::Query<RouteDetailQuery>,
) -> HttpResponse {

    let path_index = query.path_index.unwrap_or(0);
    let cache_key = format!(
        "route:detail:{:.4}:{:.4}:{:.4}:{:.4}:{}",
        query.sx, query.sy, query.ex, query.ey, path_index
    );

    // Valkey 캐시 조회
    if let Ok(Some(cached)) = state.cache.get_route(&cache_key).await {
        return HttpResponse::Ok()
            .content_type("application/json")
            .body(cached);
    }

    // ODSay 경로 조회
    match state.odsay.search_route(query.sx, query.sy, query.ex, query.ey).await {
        Ok(raw) => {
            match OdsayService::to_route_detail(&raw, path_index) {
                Some(detail) => {
                    // Valkey 캐시 저장 (TTL 5분)
                    if let Ok(json) = serde_json::to_string(&detail) {
                        let _ = state.cache.set_route(&cache_key, &json).await;
                        return HttpResponse::Ok()
                            .content_type("application/json")
                            .body(json);
                    }
                    HttpResponse::Ok().json(detail)
                }
                None => HttpResponse::NotFound().body("해당 경로를 찾을 수 없습니다."),
            }
        }
        Err(e) => HttpResponse::InternalServerError().body(format!("에러: {}", e)),
    }
}

/// 도보 경로 조회
pub async fn search_walking(
    state: web::Data<AppState>,
    query: web::Query<RouteQuery>,
) -> HttpResponse {

    match state.routes.search_walking_route(query.sy, query.sx, query.ey, query.ex).await {
        Ok(result) => HttpResponse::Ok().json(result),
        Err(e)     => HttpResponse::InternalServerError().body(format!("에러: {}", e)),
    }
}