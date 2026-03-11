use reqwest::Client;
use serde::{Deserialize, Serialize};
use urlencoding::encode;

#[derive(Debug, Serialize, Deserialize)]
pub struct RouteResponse {

    pub result: serde_json::Value,

}

#[derive(Debug, Serialize, Deserialize)]
pub struct FareInfo {

    pub total_fare: i64,
    pub total_transfer_count: i64,
    pub bus_transfer_count: i64,
    pub subway_transfer_count: i64,

}

#[derive(Debug, Serialize, Deserialize)]
pub struct SubPathFare {

    pub traffic_type: i64, // 1: 지하철, 2: 버스, 3: 도보
    pub fare: i64,

}

pub struct OdsayService {

    client: Client,
    api_key: String,

}

impl OdsayService
{

    pub fn new(api_key: String) -> Self {

        OdsayService {

            client: Client::new(),
            api_key,

        }

    }

    // 대중교통 경로 검색
    pub async fn search_route (

        &self,
        sx: f64,    // 출발지 경도
        sy: f64,    // 출발지 위도
        ex: f64,    // 목적지 경도
        ey: f64,    // 목적지 위도

    ) -> Result<serde_json::Value, reqwest::Error> {

        let encoded_key = encode(&self.api_key).to_string();

        let url = format!(
            "https://api.odsay.com/v1/api/searchPubTransPathT?SX={}&SY={}&EX={}&EY={}&apiKey={}",
            sx, sy, ex, ey, encoded_key
        );

        let response = self.client
            .get(&url)
            .send()
            .await?
            .json::<serde_json::Value>()
            .await?;

        Ok(response)

    }

    pub fn extract_fare(response: &serde_json::Value, path_index: usize) -> Option<FareInfo> {

        let path = response["result"]["path"].as_array()?;
        let selected = path.get(path_index)?;

        let total_fare = selected["info"]["payment"].as_i64().unwrap_or(0);
        let bus_transfer_count = selected["info"]["busTransitCount"].as_i64().unwrap_or(0);
        let subway_transfer_count = selected["info"]["subwayTransitCount"].as_i64().unwrap_or(0);
        let total_transfer_count = bus_transfer_count + subway_transfer_count;

        Some(FareInfo {

            total_fare,
            total_transfer_count,
            bus_transfer_count,
            subway_transfer_count,
        
        })
        
    }

    pub async fn get_subway_realtime(

        &self,
        station_id: &str,

    ) -> Result<serde_json::Value, reqwest::Error>{

        let encoded_key = encode(&self.api_key).to_string();
        let url = format!(
            
            "https://api.odsay.com/v1/api/realtimeStation?stationID={}&apiKey={}",
            station_id, encoded_key

        );

        let response = self.client
            .get(&url)
            .send()
            .await?
            .json::<serde_json::Value>()
            .await?;

        Ok(response)

    }

    pub async fn get_bus_realtime(
        &self,
        station_id: &str,
    ) -> Result<serde_json::Value, reqwest::Error>{

        let encoded_key = encode(&self.api_key).to_string();

        let url = format!(
            "https://api.odsay.com/v1/api/realtimeRoute?busID={}&apiKey={}",
            station_id, encoded_key
        );

        let response = self.client
            .get(&url)
            .send()
            .await?
            .json::<serde_json::Value>()
            .await?;

        Ok(response)

    }

}