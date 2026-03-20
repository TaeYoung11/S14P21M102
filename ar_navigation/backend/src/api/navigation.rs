use crate::AppState;
use actix_web::{HttpResponse, web};
use serde::Deserialize;
use std::sync::atomic::Ordering;
use std::time::{Duration, Instant};

#[derive(Deserialize)]
pub struct NavigationStartRequest {
    pub session_id: String,
    pub total_time: u64,
}

#[derive(Deserialize)]
pub struct NavigationStopRequest {
    pub session_id: String,
}

pub async fn navigation_start(
    state: web::Data<AppState>,
    body: web::Json<NavigationStartRequest>,
) -> HttpResponse {
    let expire_secs = (body.total_time + 60) * 60;
    let expires_at = Instant::now() + Duration::from_secs(expire_secs);

    let mut sessions = state.nav_sessions.lock().await;
    sessions.insert(body.session_id.clone(), expires_at);
    let count = sessions.len();
    state.is_navigating.store(count, Ordering::Relaxed);

    println!(
        "[Navigation] 시작 → 세션: {} / 만료: {}분 후",
        body.session_id,
        body.total_time + 60
    );

    HttpResponse::Ok().json(serde_json::json!({
        "status": "started",
        "session_id": body.session_id,
        "expires_in_minutes": body.total_time + 60,
        "active_count": count
    }))
}

pub async fn navigation_stop(
    state: web::Data<AppState>,
    body: web::Json<NavigationStopRequest>,
) -> HttpResponse {
    let mut sessions = state.nav_sessions.lock().await;
    let removed = sessions.remove(&body.session_id).is_some();
    let count = sessions.len();
    state.is_navigating.store(count, Ordering::Relaxed);

    println!(
        "[Navigation] 종료 → 세션: {} / 남은 세션: {}개",
        body.session_id, count
    );

    HttpResponse::Ok().json(serde_json::json!({
        "status": if removed { "stopped" } else { "not_found" },
        "active_count": count
    }))
}
