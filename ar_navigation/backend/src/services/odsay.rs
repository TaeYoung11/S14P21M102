use crate::services::config::SharedConfig;
use reqwest::Client;
use serde::{Deserialize, Serialize};
use urlencoding::encode;

#[derive(Debug, Serialize, Deserialize)]
pub struct FareInfo {
    pub total_fare: i64,
    pub total_transfer_count: i64,
    pub bus_transfer_count: i64,
    pub subway_transfer_count: i64,
}

#[derive(Debug, Serialize, Deserialize)]
pub struct RouteListResponse {
    pub paths: Vec<RouteSummary>,
}

#[derive(Debug, Serialize, Deserialize, Clone)]
pub struct RouteSummary {
    pub path_index: usize,
    pub path_type: i64,                // 1: 지하철 위주, 2: 버스 위주
    pub total_time: i64,               // 총 소요시간 (분)
    pub total_distance: f64,           // 총 거리 (m)
    pub total_fare: i64,               // 요금 (원)
    pub total_walk: i64,               // 총 도보 거리 (m)
    pub bus_count: i64,                // 버스 환승 횟수
    pub subway_count: i64,             // 지하철 환승 횟수
    pub first_start: String,           // 첫 출발지 이름
    pub last_end: String,              // 최종 도착지 이름
    pub segments: Vec<SegmentSummary>, // 구간 요약 목록
}

#[derive(Debug, Serialize, Deserialize, Clone)]
pub struct SegmentSummary {
    pub traffic_type: i64, // 1: 지하철, 2: 버스, 3: 도보
    pub section_time: i64, // 구간 소요시간 (분)
    pub distance: i64,     // 구간 거리 (m)
    pub start_name: Option<String>,
    pub end_name: Option<String>,
    pub lane_name: Option<String>, // 버스번호 or 지하철 호선명
}

#[derive(Debug, Serialize, Deserialize)]
pub struct RouteDetailResponse {
    pub path_index: usize,
    pub total_time: i64,
    pub total_fare: i64,
    pub segments: Vec<SegmentDetail>,
}

#[derive(Debug, Serialize, Deserialize)]
pub struct SegmentDetail {
    pub traffic_type: i64, // 1: 지하철, 2: 버스, 3: 도보
    pub section_time: i64,
    pub distance: i64,
    pub start_name: Option<String>,
    pub end_name: Option<String>,
    pub start_x: Option<f64>,
    pub start_y: Option<f64>,
    pub end_x: Option<f64>,
    pub end_y: Option<f64>,
    pub lane_name: Option<String>,   // 버스번호 or 지하철 호선명
    pub stations: Vec<StationPoint>, // 경유 정류장/역 (AR waypoint용)
    // AR 전용 필드
    pub start_exit_x: Option<f64>, // 지하철 출발 출구 좌표
    pub start_exit_y: Option<f64>,
    pub end_exit_x: Option<f64>, // 지하철 도착 출구 좌표
    pub end_exit_y: Option<f64>,
    pub start_exit_no: Option<String>,
    pub end_exit_no: Option<String>,
    pub station_id: Option<i64>, // 지하철/버스 정류장 ID (실시간 조회용)
    pub bus_id: Option<i64>,
    pub bus_local_id: Option<String>,
    pub local_station_id: Option<String>,
    pub ars_id: Option<String>,
    pub map_object: Option<String>,
}

/// 경유 정류장/역 좌표 (AR waypoint)
#[derive(Debug, Serialize, Deserialize)]
pub struct StationPoint {
    pub index: i64,
    pub name: String,
    pub x: f64,
    pub y: f64,
    pub station_id: Option<i64>,
    pub local_station_id: Option<String>,
    pub ars_id: Option<String>,
}

pub struct OdsayService {
    client: Client,
    config: SharedConfig,
}

impl OdsayService {
    pub fn new(config: SharedConfig) -> Self {
        OdsayService {
            client: Client::new(),
            config,
        }
    }

    // 대중교통 경로 검색
    pub async fn search_route(
        &self,
        sx: f64, // 출발지 경도
        sy: f64, // 출발지 위도
        ex: f64, // 목적지 경도
        ey: f64, // 목적지 위도
    ) -> Result<serde_json::Value, reqwest::Error> {
        let api_key = self.config.read().await.odsay_api_key.clone();
        let encoded_key = encode(&api_key).to_string();
        let url = format!(
            "https://api.odsay.com/v1/api/searchPubTransPathT?SX={}&SY={}&EX={}&EY={}&apiKey={}",
            sx, sy, ex, ey, encoded_key
        );
        let response = self
            .client
            .get(&url)
            .send()
            .await?
            .json::<serde_json::Value>()
            .await?;

        Ok(response)
    }

    pub fn to_route_list(response: &serde_json::Value) -> RouteListResponse {
        let paths = response["result"]["path"]
            .as_array()
            .unwrap_or(&vec![])
            .iter()
            .enumerate()
            .filter_map(|(i, path)| {
                let info = &path["info"];
                let sub_paths = path["subPath"].as_array().unwrap_or(&vec![]).to_vec();

                let segments: Vec<SegmentSummary> = sub_paths
                    .iter()
                    .filter_map(|sp| {
                        let traffic_type = sp["trafficType"].as_i64().unwrap_or(3);
                        let first_lane = sp["lane"].as_array().and_then(|arr| arr.first());
                        let lane_name = match traffic_type {
                            1 => first_lane
                                .and_then(|l| l["name"].as_str())
                                .map(|s| s.to_string()),
                            2 => first_lane
                                .and_then(|l| l["busNo"].as_str())
                                .map(|s| s.to_string()),
                            _ => None,
                        };
                        Some(SegmentSummary {
                            traffic_type,
                            section_time: sp["sectionTime"].as_i64()?,
                            distance: sp["distance"].as_i64()?,
                            start_name: sp["startName"].as_str().map(|s| s.to_string()),
                            end_name: sp["endName"].as_str().map(|s| s.to_string()),
                            lane_name,
                        })
                    })
                    .collect();

                Some(RouteSummary {
                    path_index: i,
                    path_type: path["pathType"].as_i64()?,
                    total_time: info["totalTime"].as_i64()?,
                    total_distance: info["totalDistance"].as_f64()?,
                    total_fare: info["payment"].as_i64()?,
                    total_walk: info["totalWalk"].as_i64()?,
                    bus_count: info["busTransitCount"].as_i64()?,
                    subway_count: info["subwayTransitCount"].as_i64()?,
                    first_start: info["firstStartStation"].as_str()?.to_string(),
                    last_end: info["lastEndStation"].as_str()?.to_string(),
                    segments,
                })
            })
            .collect();

        RouteListResponse { paths }
    }

    pub fn to_route_detail(
        response: &serde_json::Value,
        path_index: usize,
    ) -> Option<RouteDetailResponse> {
        let path = response["result"]["path"].as_array()?.get(path_index)?;
        let info = &path["info"];
        let global_map_obj = info["mapObj"].as_str();
        let sub_paths = path["subPath"].as_array()?;

        let segments = sub_paths
            .iter()
            .filter_map(|sp| {
                let traffic_type = sp["trafficType"].as_i64().unwrap_or(3);

                let first_lane = sp["lane"].as_array().and_then(|arr| arr.first());

                let lane_name = match traffic_type {
                    1 => first_lane
                        .and_then(|l| l["name"].as_str())
                        .map(|s| s.to_string()),
                    2 => first_lane
                        .and_then(|l| l["busNo"].as_str())
                        .map(|s| s.to_string()),
                    _ => None,
                };

                let (mut bus_id, mut bus_local_id) = (None, None);

                if traffic_type == 2 {
                    bus_id = first_lane.and_then(|l| l["busID"].as_i64());
                    bus_local_id = first_lane
                        .and_then(|l| l["busLocalBlID"].as_str())
                        .map(|s| s.to_string());
                }

                let local_station_id = sp["passStopList"]["stations"]
                    .as_array()
                    .and_then(|arr| arr.first())
                    .and_then(|st| st["localStationID"].as_str())
                    .map(|s| s.to_string())
                    .or_else(|| sp["startLocalStationID"].as_str().map(|s| s.to_string()));

                let ars_id = sp["passStopList"]["stations"]
                    .as_array()
                    .and_then(|arr| arr.first())
                    .and_then(|st| st["arsID"].as_str())
                    .map(|s| s.to_string());

                let (start_exit_no, end_exit_no) = parse_exit_no(sp, traffic_type);
                let map_object = build_map_object(sp, traffic_type, global_map_obj);
                let stations = parse_stations(sp);

                Some(SegmentDetail {
                    traffic_type,
                    section_time: sp["sectionTime"].as_i64()?,
                    distance: sp["distance"].as_i64()?,
                    start_name: sp["startName"].as_str().map(|s| s.to_string()),
                    end_name: sp["endName"].as_str().map(|s| s.to_string()),
                    start_x: sp["startX"]
                        .as_f64()
                        .or_else(|| sp["startX"].as_str().and_then(|s| s.parse().ok())),
                    start_y: sp["startY"]
                        .as_f64()
                        .or_else(|| sp["startY"].as_str().and_then(|s| s.parse().ok())),
                    end_x: sp["endX"]
                        .as_f64()
                        .or_else(|| sp["endX"].as_str().and_then(|s| s.parse().ok())),
                    end_y: sp["endY"]
                        .as_f64()
                        .or_else(|| sp["endY"].as_str().and_then(|s| s.parse().ok())),
                    lane_name,
                    stations,
                    start_exit_x: sp["startExitX"]
                        .as_f64()
                        .or_else(|| sp["startExitX"].as_str().and_then(|s| s.parse().ok())),
                    start_exit_y: sp["startExitY"]
                        .as_f64()
                        .or_else(|| sp["startExitY"].as_str().and_then(|s| s.parse().ok())),
                    end_exit_x: sp["endExitX"]
                        .as_f64()
                        .or_else(|| sp["endExitX"].as_str().and_then(|s| s.parse().ok())),
                    end_exit_y: sp["endExitY"]
                        .as_f64()
                        .or_else(|| sp["endExitY"].as_str().and_then(|s| s.parse().ok())),
                    start_exit_no,
                    end_exit_no,
                    station_id: sp["startID"].as_i64(),
                    bus_id,
                    bus_local_id,
                    local_station_id,
                    ars_id,
                    map_object,
                })
            })
            .collect();

        Some(RouteDetailResponse {
            path_index,
            total_time: info["totalTime"].as_i64()?,
            total_fare: info["payment"].as_i64()?,
            segments,
        })
    }

    pub fn extract_fare(response: &serde_json::Value, path_index: usize) -> Option<FareInfo> {
        let path = response["result"]["path"].as_array()?;
        let selected = path.get(path_index)?;

        let total_fare = selected["info"]["payment"].as_i64()?;
        let bus_transfer_count = selected["info"]["busTransitCount"].as_i64()?;
        let subway_transfer_count = selected["info"]["subwayTransitCount"].as_i64()?;
        let total_transfer_count = bus_transfer_count + subway_transfer_count;

        Some(FareInfo {
            total_fare,
            total_transfer_count,
            bus_transfer_count,
            subway_transfer_count,
        })
    }

    pub async fn get_bus_arrival(
        &self,
        station_id: &str,
    ) -> Result<serde_json::Value, reqwest::Error> {
        let api_key = self.config.read().await.odsay_api_key.clone();
        let encoded_key = encode(&api_key).to_string();
        let url = format!(
            "https://api.odsay.com/v1/api/realtimeStation?stationID={}&apiKey={}",
            station_id, encoded_key
        );

        self.client
            .get(&url)
            .send()
            .await?
            .json::<serde_json::Value>()
            .await
    }

    pub async fn get_bus_realtime(
        &self,
        bus_id: &str,
    ) -> Result<serde_json::Value, reqwest::Error> {
        let api_key = self.config.read().await.odsay_api_key.clone();
        let encoded_key = encode(&api_key).to_string();

        let url = format!(
            "https://api.odsay.com/v1/api/realtimeRoute?busID={}&apiKey={}",
            bus_id, encoded_key
        );

        self.client
            .get(&url)
            .send()
            .await?
            .json::<serde_json::Value>()
            .await
    }

    pub async fn get_lane_graphic(
        &self,
        map_object: &str,
    ) -> Result<serde_json::Value, reqwest::Error> {
        let converted = map_object.to_string();
        let api_key = self.config.read().await.odsay_api_key.clone();
        let encoded_key = encode(&api_key).to_string();
        let encoded_map = encode(&converted).to_string();

        // loadLane을 사용하고 lang=0을 고정합니다.
        let url = format!(
            "https://api.odsay.com/v1/api/loadLane?mapObject={}&apiKey={}&lang=0",
            encoded_map, encoded_key
        );

        let response = self.client.get(&url).send().await?;
        let status = response.status();
        let text = response.text().await?;

        println!("[loadLane] ODSay Status: {}, URL: {}", status, url);
        if !status.is_success() {
            println!("[loadLane] ODSay Error Body: {}", text);
        }

        let json: serde_json::Value = serde_json::from_str(&text).unwrap_or(
            serde_json::json!({"error": "파싱 실패", "status": status.as_u16(), "raw": text}),
        );

        Ok(json)
    }
}

// stations 파싱
fn parse_stations(sp: &serde_json::Value) -> Vec<StationPoint> {
    sp["passStopList"]["stations"]
        .as_array()
        .unwrap_or(&vec![])
        .iter()
        .filter_map(|st| {
            Some(StationPoint {
                index: st["index"].as_i64()?,
                name: st["stationName"].as_str()?.to_string(),
                x: st["x"]
                    .as_f64()
                    .or_else(|| st["x"].as_str().and_then(|s| s.parse().ok()))?,
                y: st["y"]
                    .as_f64()
                    .or_else(|| st["y"].as_str().and_then(|s| s.parse().ok()))?,
                station_id: st["stationID"].as_i64(),
                local_station_id: st["localStationID"].as_str().map(|s| s.to_string()),
                ars_id: st["arsID"].as_str().map(|s| s.to_string()),
            })
        })
        .collect()
}

// map_object 조합
fn build_map_object(
    sp: &serde_json::Value,
    traffic_type: i64,
    global_map_obj: Option<&str>,
) -> Option<String> {
    if traffic_type != 1 && traffic_type != 2 {
        return None;
    }

    let segment_obj = sp["mapObject"].as_str().or_else(|| sp["mapObj"].as_str());

    if let Some(obj) = segment_obj {
        Some(obj.to_string())
    } else if let Some(global) = global_map_obj {
        Some(global.to_string())
    } else {
        let first_lane = sp["lane"].as_array().and_then(|arr| arr.first());
        let class = if traffic_type == 1 { 2 } else { 1 };
        let id = if traffic_type == 1 {
            first_lane.and_then(|l| l["subwayCode"].as_i64())
        } else {
            first_lane.and_then(|l| l["busID"].as_i64())
        }?;
        let s_idx = sp["startID"].as_i64()?;
        let e_idx = sp["endID"].as_i64()?;
        Some(format!("0:0@{}:{}:{}:{}", id, class, s_idx, e_idx))
    }
}

// 출입구 번호 파싱
fn parse_exit_no(sp: &serde_json::Value, traffic_type: i64) -> (Option<String>, Option<String>) {
    if traffic_type != 1 {
        return (None, None);
    }
    (
        sp["startExitNo"].as_str().map(|s| s.to_string()),
        sp["endExitNo"].as_str().map(|s| s.to_string()),
    )
}
