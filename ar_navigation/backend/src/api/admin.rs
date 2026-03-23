use actix_web::{web, HttpRequest, HttpResponse};
use serde::Deserialize;
use crate::AppState;

#[derive(Deserialize)]
pub struct ConfigUpdateRequest {
    pub key: String,
    pub value: String,
}

pub async fn update_config(
    req: HttpRequest,
    state: web::Data<AppState>,
    body: web::Json<ConfigUpdateRequest>,
) -> HttpResponse {
    let admin_key = std::env::var("ADMIN_SECRET_KEY").unwrap_or_default();
    let provided_key = req
        .headers()
        .get("X-Admin-Key")
        .and_then(|v| v.to_str().ok())
        .unwrap_or("");

    if provided_key != admin_key || admin_key.is_empty() {
        return HttpResponse::Unauthorized().json(serde_json::json!({
            "error": "인증 실패"
        }));
    }

    let mut config = state.config.write().await;

    match body.key.as_str() {
        "ODSAY_API_KEY"    => config.odsay_api_key    = body.value.clone(),
        "TMAP_API_KEY"     => config.tmap_api_key     = body.value.clone(),
        "KAKAO_API_KEY"    => config.kakao_api_key    = body.value.clone(),
        "SEOUL_API_KEY"    => config.seoul_api_key    = body.value.clone(),
        "GYEONGGI_API_KEY" => config.gyeonggi_api_key = body.value.clone(),
        "AI_SERVER_URL"    => config.ai_server_url    = body.value.clone(),
        "SUBWAY_LINES" => {
            config.subway_lines = body.value
                .split(',')
                .map(|s| s.trim().to_string())
                .collect();
        }
        "SUBWAY_STATIONS" => {
            config.subway_stations = body.value
                .split(',')
                .map(|s| s.trim().to_string())
                .collect();
        }
        _ => {
            return HttpResponse::BadRequest().json(serde_json::json!({
                "error": format!("알 수 없는 키: {}", body.key)
            }));
        }
    }

    println!("[Admin] 설정 변경: {} 업데이트 완료", body.key);

    HttpResponse::Ok().json(serde_json::json!({
        "status": "updated",
        "key": body.key
    }))
}

pub async fn get_config(
    req: HttpRequest,
    state: web::Data<AppState>,
) -> HttpResponse {
    let admin_key = std::env::var("ADMIN_SECRET_KEY").unwrap_or_default();
    let provided_key = req
        .headers()
        .get("X-Admin-Key")
        .and_then(|v| v.to_str().ok())
        .unwrap_or("");

    if provided_key != admin_key || admin_key.is_empty() {
        return HttpResponse::Unauthorized().json(serde_json::json!({
            "error": "인증 실패"
        }));
    }

    let config = state.config.read().await;

    HttpResponse::Ok().json(serde_json::json!({
        "SUBWAY_LINES":     config.subway_lines,
        "SUBWAY_STATIONS":  config.subway_stations,
        "AI_SERVER_URL":    config.ai_server_url,
        "ODSAY_API_KEY":    &config.odsay_api_key[..10.min(config.odsay_api_key.len())],
        "TMAP_API_KEY":     &config.tmap_api_key[..10.min(config.tmap_api_key.len())],
        "KAKAO_API_KEY":    &config.kakao_api_key[..10.min(config.kakao_api_key.len())],
        "SEOUL_API_KEY":    &config.seoul_api_key[..10.min(config.seoul_api_key.len())],
        "GYEONGGI_API_KEY": &config.gyeonggi_api_key[..10.min(config.gyeonggi_api_key.len())],
    }))
}