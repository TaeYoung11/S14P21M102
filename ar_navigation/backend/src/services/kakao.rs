use reqwest::Client;

pub struct KakaoService {

    client: Client,
    api_key: String,

}

impl KakaoService {

    pub fn new(api_key: String) -> Self {

        KakaoService{

            client: Client::new(),
            api_key,

        }

    }

    // 주소 -> 좌표 변환
    pub async fn address_to_coords(
        &self,
        address: &str,
    ) -> Result<serde_json::Value, reqwest::Error>{

        let url =  format!(
            "https://dapi.kakao.com/v2/local/search/keyword.json?query={}",
            urlencoding::encode(address)
        );

        let response = self.client
            .get(&url)
            .header("Authorization", format!("KakaoAK {}", self.api_key))
            .header("KA", "sdk/1.0.0 os/web origin/http://localhost")
            .send()
            .await?;

        println!("상태 코드: {}", response.status());

        let text = response.text().await?;
        println!("응답: {}", text);

        let json: serde_json::Value = serde_json::from_str(&text)
            .unwrap_or(serde_json::json!({"error": "파싱 실패"}));

        Ok(json)

    }

}