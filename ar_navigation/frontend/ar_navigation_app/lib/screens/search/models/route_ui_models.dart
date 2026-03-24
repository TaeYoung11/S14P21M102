import 'route_api_models.dart';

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
    this.matchedSnapshot,
  });

  const RealtimePanelData.empty()
      : headline = '',
        details = const [],
        expandLabel = '상세 정보 더보기',
        minutes = null,
        stops = null,
        message = null,
        extraInfo = null,
        snapshots = const [],
        matchedSnapshot = null;

  final String headline;
  final List<String> details;
  final String expandLabel;
  final int? minutes;
  final int? stops;
  final String? message;
  final String? extraInfo;
  final List<BusArrivalSnapshot> snapshots;
  final BusArrivalSnapshot? matchedSnapshot;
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

/// /api/realtime/bus/location 응답 1건 (탑승 후 노선 전체 버스 위치)
class BusLocationSnapshot {
  const BusLocationSnapshot({
    required this.busPlateNo,
    this.positionX,
    this.positionY,
    this.fromStationId,
    this.toStationId,
    this.fromStationSeq,
    this.toStationSeq,
    this.congestion,
    this.lowBusYn,
    this.fromStationName,
  });

  final String busPlateNo;        // 차량 번호
  final double? positionX;        // 경도
  final double? positionY;        // 위도
  final String? fromStationId;    // 현재 출발 정류장 ID
  final String? toStationId;      // 다음 도착 정류장 ID
  final int? fromStationSeq;      // 현재 정류장 순번 (1-based)
  final int? toStationSeq;        // 다음 정류장 순번 (1-based)
  final String? congestion;       // 혼잡도 레이블
  final String? lowBusYn;         // 저상버스 여부 (Y/N)
  final String? fromStationName;  // 현재 출발 정류장 이름

  factory BusLocationSnapshot.fromJson(Map<String, dynamic> json) {
    int? parseCongestion(dynamic v) {
      if (v is int) return v;
      if (v is double) return v.toInt();
      if (v is String) return int.tryParse(v);
      return null;
    }
    const congestionLabels = {1: '여유', 2: '보통', 3: '혼잡', 4: '매우혼잡'};
    final congInt = parseCongestion(json['congestion']);
    double? tryDouble(dynamic v) {
      if (v is num) return v.toDouble();
      if (v is String) return double.tryParse(v);
      return null;
    }
    int? tryInt(dynamic v) {
      if (v is int) return v;
      if (v is double) return v.toInt();
      if (v is String) return int.tryParse(v);
      return null;
    }
    return BusLocationSnapshot(
      busPlateNo: (json['busPlateNo'] ?? json['plateNo'] ?? json['plate_no'] ?? '').toString(),
      positionX: tryDouble(json['positionX'] ?? json['position_x']),
      positionY: tryDouble(json['positionY'] ?? json['position_y']),
      fromStationId: json['fromStationId']?.toString() ?? json['from_station_id']?.toString(),
      toStationId: json['toStationId']?.toString() ?? json['to_station_id']?.toString(),
      fromStationSeq: tryInt(json['fromStationSeq'] ?? json['from_station_seq']),
      toStationSeq: tryInt(json['toStationSeq'] ?? json['to_station_seq']),
      congestion: congInt != null ? congestionLabels[congInt] : null,
      lowBusYn: json['lowBusYn']?.toString() ?? json['low_bus_yn']?.toString(),
      fromStationName: json['stNm']?.toString() ?? json['fromStationName']?.toString() ?? json['from_station_name']?.toString(),
    );
  }
}

/// /api/realtime/subway/location 응답 1건 (탑승 후 호선 전체 열차 위치)
class SubwayLocationSnapshot {
  const SubwayLocationSnapshot({
    required this.trainNo,
    required this.stationName,
    required this.trainStatus,
    required this.updnLine,
    this.delaySeconds = 0,
  });

  /// 생성자를 통해 API 응답(JSON)을 변환
  factory SubwayLocationSnapshot.fromJson(Map<String, dynamic> json) {
    return SubwayLocationSnapshot(
      trainNo: (json['train_no'] ?? '').toString().trim(),
      stationName: (json['statn_nm'] ?? '').toString().trim(),
      trainStatus: int.tryParse(json['train_status']?.toString() ?? '3') ?? 3,
      updnLine: int.tryParse(json['updn_line']?.toString() ?? '0') ?? 0,
      delaySeconds: int.tryParse(json['delay_seconds']?.toString() ?? '0') ?? 0,
    );
  }

  final String trainNo;
  final String stationName;
  final int trainStatus;
  final int updnLine;
  final int delaySeconds;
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
