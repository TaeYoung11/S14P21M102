use reqwest::Client;

pub struct RoutesService {
    client: Client,
    api_key: String,
}

impl RoutesService {
    pub fn new(api_key: String) -> Self {
        RoutesService {
            client: Client::new(),
            api_key,
        }
    }

    pub async fn search_walking_route(
        &self,
        origin_lat: f64,
        origin_lng: f64,
        dest_lat: f64,
        dest_lng: f64,
    ) -> Result<serde_json::Value, reqwest::Error> {

        let url = "https://apis.openapi.sk.com/tmap/routes/pedestrian?version=1";

        let body = serde_json::json!({
            "startX": origin_lng,
            "startY": origin_lat,
            "endX": dest_lng,
            "endY": dest_lat,
            "startName": "출발지",
            "endName": "목적지"
        });

        let response = self.client
            .post(url)
            .header("appKey", &self.api_key)
            .header("Content-Type", "application/json")
            .json(&body)
            .send()
            .await?;

        println!("상태 코드: {}", response.status());

        let text = response.text().await?;
        println!("응답: {}", &text[..500.min(text.len())]);

        let json: serde_json::Value = serde_json::from_str(&text)
            .unwrap_or(serde_json::json!({"error": "파싱 실패"}));

        Ok(json)
    }
}