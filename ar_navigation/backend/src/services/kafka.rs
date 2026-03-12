use rdkafka::config::ClientConfig;
use rdkafka::producer::{FutureProducer, FutureRecord};
use rdkafka::consumer::{StreamConsumer, Consumer};
use rdkafka::Message;
use futures::StreamExt;
use std::time::Duration;

use crate::services::cache::CacheService;


pub struct KafkaProducer {
    producer: FutureProducer,
}

impl KafkaProducer {

    pub fn new(broker: &str) -> Self {

        let producer: FutureProducer = ClientConfig::new()
            .set("bootstrap.servers", broker)
            .set("message.timeout.ms", "30000")
            .set("request.timeout.ms", "30000")
            .create()
            .expect("Kafka Producer 생성 실패");

        KafkaProducer { producer }

    }

    pub async fn send_bus_location(
        &self,
        route_id: &str,
        payload: &str,
    ) -> Result<(), String> {

        let record = FutureRecord::to("bus-location")
            .key(route_id)
            .payload(payload);

        self.producer
            .send(record, Duration::from_secs(5))
            .await
            .map(|_| ())
            .map_err(|(e, _)| format!("Kafka 전송 실패: {}", e))

    }

    pub async fn send_subway_location(
        &self,
        station_id: &str,
        payload: &str,
    ) -> Result<(), String> {

        let record = FutureRecord::to("subway-location")
            .key(station_id)
            .payload(payload);

        self.producer
            .send(record, Duration::from_secs(5))
            .await
            .map(|_| ())
            .map_err(|(e, _)| format!("Kafka 전송 실패: {}", e))

    }

    pub async fn send_to_topic(
        &self,
        topic: &str,
        key: &str,
        payload: &str,
    ) -> Result<(), String> {

        let record = FutureRecord::to(topic)
            .key(key)
            .payload(payload);

        self.producer
            .send(record, Duration::from_secs(5))
            .await
            .map(|_| ())
            .map_err(|(e, _)| format!("Kafka 전송 실패: {}", e))

    }


}

// 소비자
pub struct KafkaConsumer {
    consumer: StreamConsumer,
}

impl KafkaConsumer {

    pub fn new(broker: &str, group_id: &str) -> Self {

        let consumer: StreamConsumer = ClientConfig::new()
            .set("bootstrap.servers", broker)
            .set("group.id", group_id)
            .set("auto.offset.reset", "latest")
            .create()
            .expect("Kafka Consumer 생성 실패");

        KafkaConsumer { consumer }

    }

    pub fn subscribe(&self, topics: &[&str]) {

        self.consumer
            .subscribe(topics)
            .expect("토픽 구독 실패");

    }

    pub async fn run_background(self, cache: CacheService) {

        let mut stream = self.consumer.stream();

        println!("Kafka Consumer 백그라운드 시작");

        loop {

            match stream.next().await {

                Some(Ok(msg)) => {

                    let key = msg.key()
                        .and_then(|k| std::str::from_utf8(k).ok())
                        .unwrap_or("unknown")
                        .to_string();

                    let payload = msg.payload()
                        .and_then(|p| std::str::from_utf8(p).ok())
                        .unwrap_or("")
                        .to_string();

                    let topic = msg.topic();

                    let valkey_key = format!("realtime:{}:{}", topic, key);

                    if let Err(e) = cache.set_realtime(&valkey_key, &payload).await {
                        eprintln!("Valkey 저장 실패 [{}]: {}", valkey_key, e);
                    } else {
                        println!("Kafka 수신 → Valkey 저장: {}", valkey_key);
                    }

                }

                Some(Err(e)) => {
                    eprintln!("Kafka 메시지 에러: {}", e);
                }

                None => {
                    // 스트림 종료 (정상적으로는 발생 안 함)
                    println!("Kafka 스트림 종료");
                    break;
                }

            }

        }

    }

}