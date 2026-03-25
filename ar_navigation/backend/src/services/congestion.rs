use crate::services::config::SharedConfig;
use chrono::{Datelike, Local, Timelike};
use reqwest::Client;
use serde::{Deserialize, Serialize};

pub struct CongestionService {
    client: Client,
    config: SharedConfig,
}

#[derive(Serialize)]
pub struct CongestionRequest {
    pub day_type: String,
    pub line: String,
    pub station_no: i32,
    pub station_name: String,
    pub direction: String,
    pub time_slot: i32,
}

#[derive(Deserialize, Serialize, Debug, Clone)]
pub struct CongestionResponse {
    pub congestion: f64,
    pub grade: String,
}

pub fn current_time_slot() -> i32 {
    let now = Local::now();
    let hour = now.hour() as i32;
    let minute = now.minute() as i32;
    hour * 2 + if minute >= 30 { 1 } else { 0 }
}

pub fn current_day_type() -> String {
    let now = Local::now();
    match now.weekday() {
        chrono::Weekday::Sat => "토요일".to_string(),
        chrono::Weekday::Sun => "일요일".to_string(),
        _ => "평일".to_string(),
    }
}

impl CongestionService {
    pub fn new(config: SharedConfig) -> Self {
        CongestionService {
            client: Client::new(),
            config,
        }
    }

    /// 단건 예측
    pub async fn predict(
        &self,
        req: CongestionRequest,
    ) -> Result<CongestionResponse, reqwest::Error> {
        let ai_url = self.config.read().await.ai_server_url.clone();
        let url = format!("{}/predict", ai_url);
        self.client
            .post(&url)
            .json(&req)
            .send()
            .await?
            .json::<CongestionResponse>()
            .await
    }

    /// 배치 예측 - 여러 구간 한 번에 요청 (경로 정렬용)
    pub async fn predict_batch(
        &self,
        reqs: Vec<CongestionRequest>,
    ) -> Result<Vec<CongestionResponse>, reqwest::Error> {
        if reqs.is_empty() {
            return Ok(vec![]);
        }
        let ai_url = self.config.read().await.ai_server_url.clone();
        let url = format!("{}/predict/batch", ai_url);
        self.client
            .post(&url)
            .json(&reqs)
            .send()
            .await?
            .json::<Vec<CongestionResponse>>()
            .await
    }
}
