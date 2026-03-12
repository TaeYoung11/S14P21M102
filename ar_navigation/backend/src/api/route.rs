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

    let raw = match state.odsay.search_route(query.sx, query.sy, query.ex, query.ey).await {
        Ok(r)  => r,
        Err(e) => return HttpResponse::InternalServerError().body(format!("에러: {}", e)),
    };

    let mut result = OdsayService::to_route_list(&raw);

    // 지하철 구간 전체 수집 → 배치 예측 요청
    let day_type  = current_day_type();
    let time_slot = current_time_slot();

    // 각 경로의 지하철 구간 정보 수집
    let mut batch_requests: Vec<CongestionRequest> = vec![];
    // 어느 경로의 몇 번째 구간인지 인덱스 추적
    let mut path_segment_map: Vec<(usize, usize)> = vec![]; // (path_idx, segment_idx)

    for (path_idx, path) in result.paths.iter().enumerate() {
        for (seg_idx, seg) in path.segments.iter().enumerate() {
            if seg.traffic_type == 1 {
                // 지하철 구간만 혼잡도 예측 대상
                if let Some(lane_name) = &seg.lane_name {
                    if let (Some(start_name), Some(_end_name)) = (&seg.start_name, &seg.end_name) {
                        
                        let known_lines = ["1호선","2호선","3호선","4호선","5호선","6호선","7호선","8호선"];
                        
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
                            line:         line_name,  // lane_name 대신 line_name 사용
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

    // 배치 예측 호출
    if !batch_requests.is_empty() {
        if let Ok(predictions) = state.congestion.predict_batch(batch_requests).await {

            // 경로별 평균 혼잡도 계산
            let mut path_congestion: Vec<(usize, f64, usize)> = 
                result.paths.iter().enumerate()
                    .map(|(i, _)| (i, 0.0_f64, 0_usize))
                    .collect();

            for (pred, (path_idx, _seg_idx)) in predictions.iter().zip(path_segment_map.iter()) {
                path_congestion[*path_idx].1 += pred.congestion;
                path_congestion[*path_idx].2 += 1;
            }

            // 평균 혼잡도 기준으로 경로 정렬 (낮을수록 앞)
            // 지하철 구간 없는 경로(버스/도보만)는 혼잡도 0으로 처리
            let mut scored: Vec<(usize, f64)> = path_congestion.iter()
                .map(|(idx, total, count)| {
                    let avg = if *count > 0 { total / *count as f64 } else { 50.0 };
                    (*idx, avg)
                })
                .collect();

            scored.sort_by(|a, b| a.1.partial_cmp(&b.1).unwrap_or(std::cmp::Ordering::Equal));

            // 정렬된 순서로 paths 재배열
            let sorted_paths = scored.iter()
                .map(|(idx, _)| result.paths[*idx].clone())
                .collect();
            result.paths = sorted_paths;
        }

    }

    HttpResponse::Ok().json(result)
}

/// 경로 상세 조회
pub async fn search_route_detail(
    state: web::Data<AppState>,
    query: web::Query<RouteDetailQuery>,
) -> HttpResponse {

    match state.odsay.search_route(query.sx, query.sy, query.ex, query.ey).await {
        Ok(raw) => {
            let path_index = query.path_index.unwrap_or(0);
            match OdsayService::to_route_detail(&raw, path_index) {
                Some(detail) => HttpResponse::Ok().json(detail),
                None         => HttpResponse::NotFound().body("해당 경로를 찾을 수 없습니다."),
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