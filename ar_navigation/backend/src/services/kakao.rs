use reqwest::Client;
use crate::services::config::SharedConfig;

pub struct KakaoService {
    client: Client,
    config: SharedConfig,
}

impl KakaoService {
    pub fn new(config: SharedConfig) -> Self {
        KakaoService { client: Client::new(), config }
    }

    // 주소 -> 좌표 변환
    pub async fn address_to_coords(
        &self,
        address: &str,
    ) -> Result<serde_json::Value, reqwest::Error> {
        let api_key = self.config.read().await.kakao_api_key.clone();
        let url = format!(
            "https://dapi.kakao.com/v2/local/search/keyword.json?query={}",
            urlencoding::encode(address)
        );

        let response = self
            .client
            .get(&url)
            .header("Authorization", format!("KakaoAK {}", api_key))
            .header("KA", "sdk/1.0.0 os/server")
            .send()
            .await?;

        let text = response.text().await?;

        let json: serde_json::Value =
            serde_json::from_str(&text).unwrap_or(serde_json::json!({"error": "파싱 실패"}));

        Ok(json)
    }
}
