use chrono::{DateTime, Local, NaiveDateTime};
use futures::future::join_all;
use reqwest::Client;
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::sync::Arc;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::time::Duration;
use std::time::Instant;
use tokio::sync::Mutex;
use tokio::time;

use crate::services::config::SharedConfig;
use crate::services::kafka::KafkaProducer;

const BASE_URL: &str = "http://swopenapi.seoul.go.kr/api/subway";

pub const TOPIC_TRAIN_LOCATION: &str = "subway-train-location";
pub const TOPIC_ARRIVAL_INFO: &str = "subway-arrival-info";

const POSITION_INTERVAL_SECS: u64 = 30;
const ARRIVAL_INTERVAL_SECS: u64 = 30;

// 원본 api 응답

#[derive(Debug, Deserialize)]
struct TrainPositionResponse {
    #[serde(rename = "realtimePositionList")]
    list: Option<Vec<TrainPositionRaw>>,
    #[serde(rename = "errorMessage")]
    error: Option<SeoulApiError>,
}

#[derive(Debug, Deserialize, Serialize, Clone)]
struct TrainPositionRaw {
    #[serde(rename = "subwayId")]
    subway_id: String,
    #[serde(rename = "trainNo")]
    train_no: String,
    #[serde(rename = "statnId")]
    statn_id: String,
    #[serde(rename = "statnNm")]
    statn_nm: String,
    #[serde(rename = "trainSttus")]
    train_status: String,
    #[serde(rename = "updnLine")]
    updn_line: String,
    #[serde(rename = "bstatnId")]
    bstatn_id: Option<String>,
    #[serde(rename = "bstatnNm")]
    bstatn_nm: Option<String>,
    #[serde(rename = "recptnDt")]
    recptn_dt: String,
    #[serde(rename = "directAt")]
    direct_at: Option<String>,
    #[serde(rename = "lstcarAt")]
    lstcar_at: Option<String>,
}

#[derive(Debug, Deserialize)]
struct ArrivalInfoResponse {
    #[serde(rename = "realtimeArrivalList")]
    list: Option<Vec<ArrivalInfoRaw>>,
    #[serde(rename = "errorMessage")]
    error: Option<SeoulApiError>,
}

#[derive(Debug, Deserialize, Serialize, Clone)]
struct ArrivalInfoRaw {
    #[serde(rename = "subwayId")]
    subway_id: String,
    #[serde(rename = "updnLine")]
    updn_line: String,
    #[serde(rename = "trainLineNm")]
    train_line_nm: String,
    #[serde(rename = "statnNm")]
    statn_nm: String,
    #[serde(rename = "bstatnNm")]
    bstatn_nm: String,
    #[serde(rename = "barvlDt")]
    barvl_dt: String,
    #[serde(rename = "arvlMsg2")]
    arvl_msg2: String,
    #[serde(rename = "arvlMsg3")]
    arvl_msg3: String,
    #[serde(rename = "arvlCd")]
    arvl_cd: String,
    #[serde(rename = "recptnDt")]
    recptn_dt: String,
    #[serde(rename = "btrainSttus")]
    btrain_sttus: Option<String>,
}

#[derive(Debug, Deserialize)]
struct SeoulApiError {
    pub status: Option<i32>,
    pub code: Option<String>,
    pub message: Option<String>,
}

// 클라이언트 Response

#[derive(Debug, Serialize, Deserialize, Clone)]
pub struct TrainPositionResult {
    pub subway_id: String,
    pub train_no: String,
    pub statn_nm: String,
    pub train_status: u8,
    pub updn_line: u8,
    pub bstatn_nm: String,
    pub is_express: bool,
    pub is_last: bool,
    pub delay_seconds: i64,
    pub recptn_dt: String,
}

#[derive(Debug, Serialize, Deserialize, Clone)]
pub struct ArrivalInfoResult {
    pub subway_id: String,
    pub updn_line: String,
    pub train_line_nm: String,
    pub bstatn_nm: String,
    pub barvl_dt: i64,
    pub arvl_msg2: String,
    pub arvl_cd: String,
    pub is_express: bool,
    pub delay_seconds: i64,
    pub recptn_dt: String,
}

// Service

#[derive(Clone)]
pub struct SeoulService {
    client: Client,
    config: SharedConfig,
}

impl SeoulService {
    pub fn new(config: SharedConfig) -> Self {
        Self {
            client: Client::builder()
                .timeout(Duration::from_secs(10))
                .build()
                .expect("HTTP 클라이언트 생성 실패"),
            config,
        }
    }

    pub async fn get_train_position(&self, line: &str) -> Result<Vec<TrainPositionResult>, String> {
        let api_key = self.config.read().await.seoul_api_key.clone();
        let url = format!(
            "{}/{}/json/realtimePosition/0/100/{}",
            BASE_URL,
            api_key,
            urlencoding::encode(line)
        );

        let resp = self
            .client
            .get(&url)
            .send()
            .await
            .map_err(|e| format!("요청 실패: {}", e))?
            .json::<TrainPositionResponse>()
            .await
            .map_err(|e| format!("파싱 실패: {}", e))?;

        if let Some(err) = &resp.error {
            let status = err.status.unwrap_or(0);
            if status != 200 && status != 0 {
                return Err(format!(
                    "Seoul API 오류: {} - {}",
                    err.code.as_deref().unwrap_or("UNKNOWN"),
                    err.message.as_deref().unwrap_or("")
                ));
            }
        }

        let now = Local::now();
        let results = resp
            .list
            .unwrap_or_default()
            .into_iter()
            .map(|t| {
                let delay = calc_delay_seconds(&t.recptn_dt, &now);
                TrainPositionResult {
                    subway_id: t.subway_id,
                    train_no: t.train_no,
                    statn_nm: t.statn_nm,
                    train_status: t.train_status.parse::<u8>().unwrap_or(3),
                    updn_line: t.updn_line.parse::<u8>().unwrap_or(0),
                    bstatn_nm: t.bstatn_nm.unwrap_or_default(),
                    is_express: t.direct_at.as_deref() == Some("1"),
                    is_last: t.lstcar_at.as_deref() == Some("1"),
                    delay_seconds: delay,
                    recptn_dt: t.recptn_dt,
                }
            })
            .collect();

        Ok(results)
    }

    pub async fn get_arrival_info(&self, station: &str) -> Result<Vec<ArrivalInfoResult>, String> {
        let api_key = self.config.read().await.seoul_api_key.clone();
        let url = format!(
            "{}/{}/json/realtimeStationArrival/0/30/{}",
            BASE_URL,
            api_key,
            urlencoding::encode(station)
        );

        let resp = self
            .client
            .get(&url)
            .send()
            .await
            .map_err(|e| format!("요청 실패: {}", e))?
            .json::<ArrivalInfoResponse>()
            .await
            .map_err(|e| format!("파싱 실패: {}", e))?;

        if let Some(err) = &resp.error {
            let status = err.status.unwrap_or(0);
            if status != 200 && status != 0 {
                return Err(format!(
                    "Seoul API 오류: {} - {}",
                    err.code.as_deref().unwrap_or("UNKNOWN"),
                    err.message.as_deref().unwrap_or("")
                ));
            }
        }

        let now = Local::now();
        let results = resp
            .list
            .unwrap_or_default()
            .into_iter()
            .map(|a| {
                let delay = calc_delay_seconds(&a.recptn_dt, &now);
                let adjusted = a.barvl_dt.parse::<i64>().unwrap_or(0) - delay;
                ArrivalInfoResult {
                    subway_id: a.subway_id,
                    updn_line: a.updn_line,
                    train_line_nm: a.train_line_nm,
                    bstatn_nm: a.bstatn_nm,
                    barvl_dt: adjusted.max(0),
                    arvl_msg2: a.arvl_msg2,
                    arvl_cd: a.arvl_cd,
                    is_express: a
                        .btrain_sttus
                        .as_deref()
                        .map(|s| s.contains("급행"))
                        .unwrap_or(false),
                    delay_seconds: delay,
                    recptn_dt: a.recptn_dt,
                }
            })
            .collect();

        Ok(results)
    }
}

pub async fn run_subway_producer(
    service: SeoulService,
    producer: KafkaProducer,
    is_navigating: Arc<AtomicUsize>,
    nav_sessions: Arc<Mutex<HashMap<String, Instant>>>,
    config: SharedConfig,
) {
    let mut location_interval = time::interval(Duration::from_secs(POSITION_INTERVAL_SECS));
    let mut arrival_interval = time::interval(Duration::from_secs(ARRIVAL_INTERVAL_SECS));

    loop {
        tokio::select! {
            _ = location_interval.tick() => {
                {
                    let mut sessions = nav_sessions.lock().await;
                    let before = sessions.len();
                    sessions.retain(|_, expires_at| Instant::now() < *expires_at);
                    let after = sessions.len();
                    if before != after {
                        is_navigating.store(after, Ordering::Relaxed);
                        println!("[Navigation] 만료 세션 정리: {}개 제거 / 남은 세션: {}개",
                            before - after, after);
                    }
                }
                if is_navigating.load(Ordering::Relaxed) > 0 {
                    let lines = config.read().await.subway_lines.clone();
                    produce_train_location(&service, &producer, &lines).await;
                }
            }
            _ = arrival_interval.tick() => {
                if is_navigating.load(Ordering::Relaxed) > 0 {
                    let stations = config.read().await.subway_stations.clone();
                    produce_arrival_info(&service, &producer, &stations).await;
                }
            }
        }
    }
}

async fn produce_train_location(
    service: &SeoulService,
    producer: &KafkaProducer,
    target_lines: &[String],
) {
    // API 호출 병렬화
    let fetches = target_lines
        .iter()
        .map(|line| async move { (line, service.get_train_position(line).await) });
    let results = join_all(fetches).await;

    for (line, result) in results {
        let data = match result {
            Ok(data) => data,
            Err(e) => {
                eprintln!("[Seoul] 열차 위치 조회 실패 ({}): {}", line, e);
                continue;
            }
        };
        let payload = match serde_json::to_string(&data) {
            Ok(p) => p,
            Err(e) => {
                eprintln!("[Seoul] 직렬화 실패 ({}): {}", line, e);
                continue;
            }
        };
        match producer
            .send_to_topic(TOPIC_TRAIN_LOCATION, line, &payload)
            .await
        {
            Ok(_) => println!("[Seoul] 열차 위치 전송 완료: {} ({} 건)", line, data.len()),
            Err(e) => eprintln!("[Seoul] Kafka 전송 실패 ({}): {}", line, e),
        }
    }
}

async fn produce_arrival_info(
    service: &SeoulService,
    producer: &KafkaProducer,
    target_stations: &[String],
) {
    let fetches = target_stations
        .iter()
        .map(|station| async move { (station, service.get_arrival_info(station).await) });
    let results = join_all(fetches).await;

    for (station, result) in results {
        let data = match result {
            Ok(data) => data,
            Err(e) => {
                eprintln!("[Seoul] 도착정보 조회 실패 ({}): {}", station, e);
                continue;
            }
        };
        let payload = match serde_json::to_string(&data) {
            Ok(p) => p,
            Err(e) => {
                eprintln!("[Seoul] 직렬화 실패 ({}): {}", station, e);
                continue;
            }
        };
        match producer
            .send_to_topic(TOPIC_ARRIVAL_INFO, station, &payload)
            .await
        {
            Ok(_) => println!(
                "[Seoul] 도착정보 전송 완료: {} ({} 건)",
                station,
                data.len()
            ),
            Err(e) => eprintln!("[Seoul] Kafka 전송 실패 ({}): {}", station, e),
        }
    }
}

// 헬퍼 함수

fn calc_delay_seconds(recptn_dt: &str, now: &DateTime<Local>) -> i64 {
    NaiveDateTime::parse_from_str(recptn_dt, "%Y-%m-%d %H:%M:%S")
        .map(|naive| {
            let recptn = naive.and_local_timezone(Local).earliest();
            recptn
                .map(|t: DateTime<Local>| (now.timestamp() - t.timestamp()).max(0))
                .unwrap_or(0)
        })
        .unwrap_or(0)
}
