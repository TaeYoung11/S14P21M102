/// 경로(Route) 단계에서 어떤 화면/기능을 보여줄지 결정하는 타입.
///
/// 예)
/// - `AR_OUTDOOR`: 실외 AR(버스/지하철/도보 공통 UI)
/// - `AR_INDOOR`: 실내 AR(지하철만)
/// - `BOARDING`: 탑승 확인
/// - `RIDING`: 이동(차량 탑승 중)
/// - `ALIGHT`: 하차 알림/확인
/// - `DESTINATION`: 목적지 도착 화면
enum StepType {
  arOutdoor,
  arIndoor,
  boarding,
  riding,
  alight,
  destination,
}
