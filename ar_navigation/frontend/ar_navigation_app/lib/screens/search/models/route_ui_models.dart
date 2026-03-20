import 'route_api_models.dart';

/// 실시간 도착 정보 요약 데이터
class RealtimePanelData {
  const RealtimePanelData({
    required this.headline,
    required this.details,
    required this.expandLabel,
    this.minutes,
    this.stops,
    this.message,
    this.extraInfo,
    this.snapshots = const [],
  });

  const RealtimePanelData.empty()
      : headline = '',
        details = const [],
        expandLabel = '상세 정보 더보기',
        minutes = null,
        stops = null,
        message = null,
        extraInfo = null,
        snapshots = const [];

  final String headline;
  final List<String> details;
  final String expandLabel;
  final int? minutes;
  final int? stops;
  final String? message;
  final String? extraInfo;
  final List<BusArrivalSnapshot> snapshots;
}

/// 버스 한 대의 실시간 도착 스냅샷
class BusArrivalSnapshot {
  const BusArrivalSnapshot({
    required this.routeNo,
    required this.remainMinutes,
    required this.stationsLeft,
    this.congestion,
    this.plateNo,
    this.vehId,
    this.isArrivingSoon = false,
    this.timeToSlot,
  });

  final String routeNo;
  final int remainMinutes;
  final int stationsLeft;
  final String? congestion;
  final String? plateNo;
  final String? vehId;
  final bool isArrivingSoon;
  final String? timeToSlot;
}

/// 타임라인의 각 구간 정보를 담는 모델
class TimelineSegment {
  const TimelineSegment({
    required this.trafficType,
    required this.sectionTime,
    required this.distance,
    this.startName,
    this.endName,
    this.laneName,
    this.stationId,
    this.localStationId,
    this.arsId,
    this.endLocalStationId,
    this.endArsId,
    this.stations = const [],
    this.startX,
    this.startY,
    this.endX,
    this.endY,
    this.startExitNo,
    this.endExitNo,
    this.isTransfer = false,
    this.displayExitName,
  });

  final int trafficType;
  final int sectionTime;
  final int distance;
  final String? startName;
  final String? endName;
  final String? laneName;
  final int? stationId;
  final String? localStationId;
  final String? arsId;
  final String? endLocalStationId;
  final String? endArsId;
  final List<RouteStation> stations;
  final double? startX;
  final double? startY;
  final double? endX;
  final double? endY;
  final String? startExitNo;
  final String? endExitNo;
  final bool isTransfer;
  final String? displayExitName;
}

/// 지도상의 좌표 포인트 (UI 표현용)
class UIMapPoint {
  const UIMapPoint({required this.lat, required this.lng});

  final double lat;
  final double lng;

  Map<String, double> toJson() => {'lat': lat, 'lng': lng};
}

/// 지도에 그려질 선분 정보 (UI 표현용)
class UIMapLineSegment {
  const UIMapLineSegment({
    required this.trafficType,
    required this.color,
    required this.points,
    this.laneName,
    this.startName,
  });

  final int trafficType;
  final String color;
  final List<UIMapPoint> points;
  final String? laneName;
  final String? startName;

  Map<String, dynamic> toJson() => {
    'trafficType': trafficType,
    'color': color,
    'points': points,
    'laneName': laneName,
    'startName': startName,
  };
}
