use crate::services::config::SharedConfig;
use reqwest::Client;

pub struct RoutesService {
    client: Client,
    config: SharedConfig,
}

impl RoutesService {
    pub fn new(config: SharedConfig) -> Self {
        RoutesService {
            client: Client::new(),
            config,
        }
    }
    pub async fn search_walking_route(
        &self,
        origin_lat: f64,
        origin_lng: f64,
        dest_lat: f64,
        dest_lng: f64,
    ) -> Result<serde_json::Value, String> {
        let url = "https://apis.openapi.sk.com/tmap/routes/pedestrian?version=1";

        let api_key = self.config.read().await.tmap_api_key.clone();

        let body = serde_json::json!({
            "startX": origin_lng,
            "startY": origin_lat,
            "endX": dest_lng,
            "endY": dest_lat,
            "startName": "출발지",
            "endName": "목적지"
        });

        let text = self
            .client
            .post(url)
            .header("appKey", &api_key)
            .header("Content-Type", "application/json")
            .json(&body)
            .send()
            .await
            .map_err(|e| format!("요청 실패: {}", e))?
            .text()
            .await
            .map_err(|e| format!("응답 읽기 실패: {}", e))?;

        serde_json::from_str(&text).map_err(|e| format!("JSON 파싱 실패: {}", e))
    }
}
