use crate::services::config::SharedConfig;
use reqwest::Client;
use serde::Serialize;

pub struct GyeonggiService {
    client: Client,
    config: SharedConfig,
}

#[derive(Serialize)]
pub struct BusArrivalInfo {
    pub route_id: i64,
    pub route_name: String,
    pub predict_time1: Option<i64>,     // 첫번째 버스 도착 예정 (분)
    pub predict_time_sec1: Option<i64>, // 첫번째 버스 도착 예정 (초)
    pub predict_time2: Option<i64>,
    pub predict_time_sec2: Option<i64>,
    pub plate_no1: Option<String>, // 첫번째 차량번호
    pub plate_no2: Option<String>,
    pub location_no1: Option<i64>, // 첫번째 차량 위치 (몇 정류소 전)
    pub location_no2: Option<i64>,
    pub low_plate1: Option<i64>, // 저상버스 여부
    pub low_plate2: Option<i64>,
    pub crowded1: Option<i64>, // 혼잡도 (1:여유 2:보통 3:혼잡 4:매우혼잡)
    pub crowded2: Option<i64>,
    pub remain_seat1: Option<i64>, // 빈자리 수
    pub remain_seat2: Option<i64>,
    pub flag: Option<String>, // 운행상태 (RUN/PASS/STOP/WAIT)
    pub station_id: i64,
    pub sta_order: i64,
}

impl GyeonggiService {
    pub fn new(config: SharedConfig) -> Self {
        GyeonggiService {
            client: Client::new(),
            config,
        }
    }

    // 경기 버스 도착정보 조회
    pub async fn get_bus_arrival(
        &self,
        local_station_id: &str,
        local_route_id: &str,
    ) -> Result<Option<BusArrivalInfo>, String> {
        let api_key = self.config.read().await.gyeonggi_api_key.clone();
        let url = format!(
            "http://apis.data.go.kr/6410000/busarrivalservice/v2/getBusArrivalListv2\
            ?serviceKey={}&stationId={}&format=json",
            api_key, local_station_id
        );

        let resp_text = self
            .client
            .get(&url)
            .send()
            .await
            .map_err(|e| format!("요청 실패: {}", e))?
            .text()
            .await
            .map_err(|e| format!("텍스트 변환 실패: {}", e))?;

        let resp: serde_json::Value =
            serde_json::from_str(&resp_text).map_err(|e| format!("파싱 실패: {}", e))?;

        let result_code = resp["response"]["msgHeader"]["resultCode"]
            .as_i64()
            .unwrap_or(-1);

        if result_code != 0 {
            return Ok(None);
        }

        // routeId 매칭으로 해당 노선 찾기
        let list = resp["response"]["msgBody"]["busArrivalList"]
            .as_array()
            .ok_or("버스 도착 목록 없음")?;

        let item = list.iter().find(|item| {
            item["routeId"].as_str() == Some(local_route_id)
                || item["routeId"].as_i64().map(|id| id.to_string()).as_deref()
                    == Some(local_route_id)
        });

        let item = match item {
            Some(i) => i,
            None => {
                return Ok(None);
            }
        };

        let route_id = match item["routeId"].as_i64() {
            Some(v) => v,
            None => return Ok(None),
        };
        let sta_order = match item["staOrder"].as_i64() {
            Some(v) => v,
            None => return Ok(None),
        };
        let station_id = local_station_id.parse::<i64>().map_err(|e| e.to_string())?;
        let route_name = item["routeName"]
            .as_str()
            .map(|s| s.to_string())
            .or_else(|| item["routeName"].as_i64().map(|n| n.to_string()))
            .unwrap_or_default();

        Ok(Some(BusArrivalInfo {
            route_id,
            route_name,
            predict_time1: item["predictTime1"].as_i64(),
            predict_time_sec1: item["predictTimeSec1"].as_i64(),
            predict_time2: item["predictTime2"].as_i64(),
            predict_time_sec2: item["predictTimeSec2"].as_i64(),
            plate_no1: item["plateNo1"].as_str().map(|s| s.to_string()),
            plate_no2: item["plateNo2"].as_str().map(|s| s.to_string()),
            location_no1: item["locationNo1"].as_i64(),
            location_no2: item["locationNo2"].as_i64(),
            low_plate1: item["lowPlate1"].as_i64(),
            low_plate2: item["lowPlate2"].as_i64(),
            crowded1: item["crowded1"].as_i64(),
            crowded2: item["crowded2"].as_i64(),
            remain_seat1: item["remainSeatCnt1"].as_i64(),
            remain_seat2: item["remainSeatCnt2"].as_i64(),
            flag: item["flag"].as_str().map(|s| s.to_string()),
            station_id,
            sta_order,
        }))
    }
}
