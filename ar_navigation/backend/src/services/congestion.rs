use reqwest::Client;
use serde::{Deserialize, Serialize};

pub struct CongestionService {

    client: Client,
    ai_url: String,

}

#[derive(Serialize)]
pub struct CongestionRequest {

    pub day_type: String,
    pub line: String,
    pub station_no: i32,
    pub station_name: String,
    pub direction: String,
    pub time_slot: i32,

}

#[derive(Deserialize, Serialize, Debug)]
pub struct CongestionResponse {

    pub congestion: f64,
    pub grade: String,

}

impl CongestionService{

    pub fn new(ai_url: String) -> Self {

        CongestionService{

            client: Client::new(),
            ai_url,

        }

    }

    pub async fn predict(
        &self,
        req: CongestionRequest,
    ) -> Result<CongestionResponse, reqwest::Error>{

        let url = format!("{}/predict", self.ai_url);

        let response = self.client
            .post(&url)
            .json(&req)
            .send()
            .await?;

        println!("AI 서버 상태: {}", response.status());

        let result = response.json::<CongestionResponse>().await?;
        println!("혼잡도: {}% ({})", result.congestion, result.grade);

        Ok(result)

    }

}
