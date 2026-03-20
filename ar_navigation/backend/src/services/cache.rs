use redis::aio::Connection;
use redis::{AsyncCommands, Client};

pub struct CacheService {
    client: Client,
}

impl CacheService {
    pub fn new(valkey_url: &str) -> Self {
        CacheService {
            client: Client::open(valkey_url).expect("Valkey 연결 실패"),
        }
    }

    // 경로 캐시 저장 (TTL 5분)
    pub async fn set_route(&self, key: &str, value: &str) -> redis::RedisResult<()> {
        let mut con: Connection = self.client.get_async_connection().await?;
        con.set_ex(key, value, 300).await
    }

    // 경로 캐시 조회
    pub async fn get_route(&self, key: &str) -> redis::RedisResult<Option<String>> {
        let mut con: Connection = self.client.get_async_connection().await?;
        let result: Option<String> = con.get(key).await?;
        Ok(result)
    }

    // 실시간 위치 저장 (TTL 30초)
    pub async fn set_realtime(&self, key: &str, value: &str) -> redis::RedisResult<()> {
        let mut con: Connection = self.client.get_async_connection().await?;
        con.set_ex(key, value, 30).await
    }

    // 실시간 위치 조회
    pub async fn get_realtime(&self, key: &str) -> redis::RedisResult<Option<String>> {
        let mut con: Connection = self.client.get_async_connection().await?;
        con.get(key).await
    }

    pub async fn set_lane(&self, key: &str, value: &str) -> redis::RedisResult<()> {
        let mut con: Connection = self.client.get_async_connection().await?;
        con.set_ex(key, value, 3600).await
    }
}
