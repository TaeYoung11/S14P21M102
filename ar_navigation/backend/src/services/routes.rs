use reqwest::Client;
use crate::services::config::SharedConfig;

pub struct RoutesService {
    client: Client,
    config: SharedConfig,
}

impl RoutesService {
    pub fn new(config: SharedConfig) -> Self {
        RoutesService { client: Client::new(), config }
    }
    pub async fn search_walking_route(
        &self,
        origin_lat: f64,
        origin_lng: f64,
        dest_lat: f64,
        dest_lng: f64,
    ) -> Result<serde_json::Value, reqwest::Error> {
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

        let response = self
            .client
            .post(url)
            .header("appKey", &api_key)
            .header("Content-Type", "application/json")
            .json(&body)
            .send()
            .await?;

        let text = response.text().await?;

        let json: serde_json::Value =
            serde_json::from_str(&text).unwrap_or(serde_json::json!({"error": "파싱 실패"}));

        Ok(json)
    }
}
