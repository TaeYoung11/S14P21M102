use std::sync::Arc;
use tokio::sync::RwLock;

#[derive(Clone, Debug)]
pub struct DynamicConfig {
    pub odsay_api_key: String,
    pub tmap_api_key: String,
    pub kakao_api_key: String,
    pub seoul_api_key: String,
    pub gyeonggi_api_key: String,
    pub ai_server_url: String,
    pub subway_lines: Vec<String>,
    pub subway_stations: Vec<String>,
}

impl DynamicConfig {
    pub fn new(
        odsay_api_key: String,
        tmap_api_key: String,
        kakao_api_key: String,
        seoul_api_key: String,
        gyeonggi_api_key: String,
        ai_server_url: String,
        subway_lines: Vec<String>,
        subway_stations: Vec<String>,
    ) -> Self {
        DynamicConfig {
            odsay_api_key,
            tmap_api_key,
            kakao_api_key,
            seoul_api_key,
            gyeonggi_api_key,
            ai_server_url,
            subway_lines,
            subway_stations,
        }
    }
}

pub type SharedConfig = Arc<RwLock<DynamicConfig>>;

pub fn new_shared_config(config: DynamicConfig) -> SharedConfig {
    Arc::new(RwLock::new(config))
}
