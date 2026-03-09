use reqwest::Client;
use serde::{Deserialize, Serialize};
use urlencoding::encode;

#[derive(Debug, Serialize, Deserialize)]
pub struct RouteResponse {

    pub result: serde_json::Value,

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

}