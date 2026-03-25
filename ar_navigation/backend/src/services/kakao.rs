use crate::services::config::SharedConfig;
use reqwest::Client;

pub struct KakaoService {
    client: Client,
    config: SharedConfig,
}

impl KakaoService {
    pub fn new(config: SharedConfig) -> Self {
        KakaoService {
            client: Client::new(),
            config,
        }
    }

    // 주소 -> 좌표 변환
    pub async fn address_to_coords(&self, address: &str) -> Result<serde_json::Value, String> {
        let api_key = self.config.read().await.kakao_api_key.clone();
        let url = format!(
            "https://dapi.kakao.com/v2/local/search/keyword.json?query={}",
            urlencoding::encode(address)
        );

        let text = self
            .client
            .get(&url)
            .header("Authorization", format!("KakaoAK {}", api_key))
            .header("KA", "sdk/1.0.0 os/server")
            .send()
            .await
            .map_err(|e| format!("요청 실패: {}", e))?
            .text()
            .await
            .map_err(|e| format!("응답 읽기 실패: {}", e))?;

        serde_json::from_str(&text).map_err(|e| format!("JSON 파싱 실패: {}", e))
    }
}
