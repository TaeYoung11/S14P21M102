use rdkafka::config::ClientConfig;
use rdkafka::producer::{FutureProducer, FutureRecord};
use rdkafka::consumer::{StreamConsumer, Consumer};
use rdkafka::Message;
use std::time::Duration;

// 생산자
pub struct KafkaProducer{

    producer: FutureProducer,

}

impl KafkaProducer {

    pub fn new(broker: &str) -> Self {

        let producer : FutureProducer = ClientConfig::new()
            .set("bootstrap.servers", broker)
            .set("message.timeout.ms", "30000")
            .set("request.timeout.ms", "30000")
            .create()
            .expect("kafka Producer 생성 실패");

        KafkaProducer { producer }

    }

    // 버스 실시간 위치 발행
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
            .map_err(|(e, _)| format!("kafka 전송 실패: {}", e))

    }

    // 지하철 실시간 위치 반응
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

}

// Consumer
pub struct KafkaConsumer {

    consumer: StreamConsumer,

}

impl KafkaConsumer{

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

    pub async fn poll(&self) -> Option<(String, String)>{

        use rdkafka::consumer::stream_consumer::StreamConsumer;
        use futures::StreamExt;

        let mut stream = self.consumer.stream();

        if let Some(Ok(msg)) = stream.next().await {

            let key = msg.key()
                .and_then(|k| std::str::from_utf8(k).ok())
                .unwrap_or("")
                .to_string();

            let payload = msg.payload()
                .and_then(|p| std::str::from_utf8(p).ok())
                .unwrap_or("")
                .to_string();

            return Some((key, payload));

        }

        None

    }

}