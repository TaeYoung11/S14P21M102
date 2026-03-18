import '../models/route_api_models.dart';

/// 상세 카드에 붙일 실시간 요약 패널 데이터 모델.
class RealtimePanelData {
  const RealtimePanelData({
    required this.headline,
    required this.details,
    required this.expandLabel,
    this.minutes,
    this.stops,
    this.message,
    this.extraInfo,
  });

  const RealtimePanelData.empty()
      : headline = '',
        details = const [],
        expandLabel = '상세 정보 더보기',
        minutes = null,
        stops = null,
        message = null,
        extraInfo = null;

  final String headline;
  final List<String> details;
  final String expandLabel;
  final int? minutes;
  final int? stops;
  final String? message;
  final String? extraInfo;
}

class RouteRealtimeAdapter {
  /// 지하철 도착 API 응답을 화면용 문구(헤드라인/상세 목록)로 변환한다.
  static RealtimePanelData buildSubwayFromArrival(
    List<Map<String, dynamic>> records,
  ) {
    if (records.isEmpty) {
      return const RealtimePanelData.empty();
    }

    final sorted = [...records]
      ..sort((a, b) => _toInt(a['barvl_dt']).compareTo(_toInt(b['barvl_dt'])));

    final first = sorted.first;
    final topSeconds = _toInt(first['barvl_dt']);
    final topMinutes = _secondsToMinutesCeil(topSeconds);
    final topStops = _estimateSubwayStopsAway(first, topMinutes);
    final lineText = _toString(first['train_line_nm']);
    final formatDirectionText = lineText.isNotEmpty ? ' / $lineText 방면' : '';
    final headline =
        '${topMinutes}분 / ${topStops}정거장 전$formatDirectionText'
            .trim();

    String extraInfo = lineText.replaceAll(' - ', ' | ').replaceAll('-', '|');
    if (!extraInfo.contains('방면') && extraInfo.isNotEmpty) {
      extraInfo = '$extraInfo 방면';
    }

    String? message;
    bool isArriving = topMinutes <= 0 || topStops <= 0;
    
    if (isArriving) {
      final msg = _toString(first['arvl_msg2']);
      if (msg.contains('곧 도착') || msg.contains('도착')) {
        message = '곧 도착';
      } else {
        message = msg.isNotEmpty ? msg : '도착 중';
      }
    }

    // 상위 3개 도착 정보를 패널 상세 항목으로 구성.
    final details = sorted.take(3).map((item) {
      final minutes = _secondsToMinutesCeil(_toInt(item['barvl_dt']));
      final stops = _estimateSubwayStopsAway(item, minutes);
      final lane = _toString(item['train_line_nm']);
      final dirText = lane.isNotEmpty ? ' / $lane 방면' : '';
      
      if (minutes <= 0 || stops <= 0) {
        final stMsg = _toString(item['arvl_msg2']);
        final displayMsg = (stMsg.contains('도착') || stMsg.isNotEmpty) ? stMsg : '도착 중';
        return '$displayMsg$dirText';
      }
      return '${minutes}분 / ${stops}정거장 전$dirText';
    }).toList();

    return RealtimePanelData(
      headline: headline,
      details: details,
      expandLabel: '지하철 도착 정보 더보기',
      minutes: isArriving ? null : topMinutes,
      stops: isArriving ? null : topStops,
      message: message,
      extraInfo: extraInfo,
    );
  }

  static RealtimePanelData buildSubwayFromLocations(
    List<Map<String, dynamic>> records, {
    required List<String> stationCandidates,
    required String lineName,
    required String selectedStation,
  }) {
    if (records.isEmpty) {
      return const RealtimePanelData.empty();
    }

    final normalizedStations = normalizedStationSet(stationCandidates);

    final matched = records
        .where((item) {
          final currentStation = normalizeStationName(item['statn_nm']);
          return normalizedStations.contains(currentStation);
        })
        .map((item) {
          return _SubwayLocationSnapshot(
            trainNo: _toString(item['train_no']),
            stationName: normalizeStationName(item['statn_nm']),
            trainStatus: _toInt(item['train_status']),
            updnLine: _toInt(item['updn_line']),
            delaySeconds: _toInt(item['delay_seconds']),
          );
        })
        .where((item) => item.trainStatus != 2)
        .toList()
      ..sort((a, b) {
        final byPriority =
            _subwayLocationPriority(a.trainStatus).compareTo(_subwayLocationPriority(b.trainStatus));
        if (byPriority != 0) {
          return byPriority;
        }
        return a.delaySeconds.compareTo(b.delaySeconds);
      });

    if (matched.isEmpty) {
      final moving = records
          .map((item) {
            return _SubwayLocationSnapshot(
              trainNo: _toString(item['train_no']),
              stationName: normalizeStationName(item['statn_nm']),
              trainStatus: _toInt(item['train_status']),
              updnLine: _toInt(item['updn_line']),
              delaySeconds: _toInt(item['delay_seconds']),
            );
          })
          .where((item) => item.trainStatus == 0 || item.trainStatus == 1)
          .toList()
        ..sort((a, b) => a.delaySeconds.compareTo(b.delaySeconds));

      if (moving.isEmpty) {
        return const RealtimePanelData.empty();
      }

      final details = moving.take(3).map((item) {
        final directionText = item.updnLine == 0 ? '상행' : '하행';
        final stationText = item.stationName.isEmpty ? '' : ' · ${item.stationName}';
        return '$directionText$stationText · ${_subwayLocationStatusLabel(item.trainStatus)}';
      }).toList();

      return RealtimePanelData(
        headline: '$lineName 실시간 열차 운행중',
        details: details,
        expandLabel: '지하철 위치 정보 더보기',
        message: '열차 운행중',
      );
    }

    final first = matched.first;
    final headline = '${_subwayLocationStatusLabel(first.trainStatus)} / $selectedStation 방면';
    final details = matched.take(3).map((item) {
      final trainNoText = item.trainNo.isEmpty ? '' : '열차 ${item.trainNo} · ';
      return '$trainNoText${_subwayLocationStatusLabel(item.trainStatus)} / $selectedStation 방면';
    }).toList();

    return RealtimePanelData(
      headline: headline,
      details: details,
      expandLabel: '지하철 위치 정보 더보기',
      message: _subwayLocationStatusLabel(first.trainStatus),
      extraInfo: '$selectedStation 방면',
    );
  }

  static RealtimePanelData buildBus(
    List<Map<String, dynamic>> records, {
    String? laneName,
  }) {
    if (records.isEmpty) {
      return const RealtimePanelData.empty();
    }

    final canonicalLaneName = canonicalRouteKey(laneName);
    final filteredRecords = canonicalLaneName.isEmpty
        ? records
        : records.where((raw) {
            final routeName = canonicalRouteKey(
              _firstText(raw, const [
                'routeNm',
                'routeName',
                'routeNo',
                'route_name',
                'busNo',
                'route',
              ]),
            );
            if (routeName.isEmpty && _isLikelyGyeonggiRecord(raw)) {
              return true;
            }
            return routeName == canonicalLaneName;
          }).toList();

    if (canonicalLaneName.isNotEmpty && filteredRecords.isEmpty) {
      return const RealtimePanelData.empty();
    }

    // 다양한 백엔드 포맷을 공통 snapshot으로 평탄화한다.
    final normalized = filteredRecords
        .expand((raw) => _buildBusSnapshotsFromRecord(raw, fallbackLaneName: laneName))
        .where((item) => item.remainMinutes > 0 || item.stationsLeft > 0)
        .toList()
      ..sort((a, b) => a.remainMinutes.compareTo(b.remainMinutes));

    if (normalized.isEmpty) {
      return const RealtimePanelData.empty();
    }

    final first = normalized.first;
    final lane = laneName?.trim() ?? '';
    final headRoute = first.routeNo.isNotEmpty ? first.routeNo : lane;
    final headline = headRoute.isNotEmpty
        ? '$headRoute ${_formatRealtimeStatus(first.stationsLeft, first.remainMinutes)}'
        : _formatRealtimeStatus(first.stationsLeft, first.remainMinutes);

    String? message;
    if (first.remainMinutes <= 0 && first.stationsLeft <= 0) {
      message = '곧 도착';
    }

    final details = normalized.take(3).map((item) {
      final route = item.routeNo.isNotEmpty ? item.routeNo : (lane.isEmpty ? '버스' : lane);
      return '$route · ${_formatRealtimeStatus(item.stationsLeft, item.remainMinutes)}';
    }).toList();

    return RealtimePanelData(
      headline: headline,
      details: details,
      expandLabel: '버스 도착 정보 더보기',
      minutes: first.remainMinutes > 0 || first.stationsLeft > 0 ? first.remainMinutes : null,
      stops: first.remainMinutes > 0 || first.stationsLeft > 0 ? first.stationsLeft : null,
      message: message,
      extraInfo: first.congestion,
    );
  }

  static List<String> buildSubwayLineCandidates(String? laneName) {
    final raw = (laneName ?? '').trim();
    if (raw.isEmpty) {
      return const [];
    }

    final candidates = <String>{};
    final normalized = normalizeSubwayLineName(raw);
    if (normalized.isNotEmpty) {
      candidates.add(normalized);
    }

    final lineMatch = RegExp(r'(\d+)').firstMatch(raw);
    if (lineMatch != null) {
      candidates.add('${lineMatch.group(1)}호선');
    }

    for (final keyword in const [
      '신분당선',
      '경의중앙선',
      '수인분당선',
      '신림선',
      '공항철도',
      '경춘선',
      '경강선',
      '서해선',
      '우이신설선',
      '김포골드라인',
    ]) {
      if (raw.contains(keyword)) {
        candidates.add(keyword);
      }
    }

    return candidates.toList();
  }

  static List<String> buildSubwayStationCandidates(RouteSegmentDetail segment) {
    final candidates = <String>{};

    void addCandidateVariants(String? rawName) {
      final raw = (rawName ?? '').trim();
      if (raw.isEmpty) {
        return;
      }

      final withoutParen = raw.replaceAll(RegExp(r'\([^)]*\)'), '').trim();
      final normalized = normalizeStationName(withoutParen);

      if (withoutParen.isNotEmpty) {
        candidates.add(withoutParen);
      }
      if (normalized.isNotEmpty) {
        candidates.add(normalized);
        if (!normalized.endsWith('역')) {
          candidates.add('${normalized}역');
        }
      }
    }

    addCandidateVariants(segment.startName);
    addCandidateVariants(segment.endName);
    for (final station in segment.stations) {
      addCandidateVariants(station.name);
    }

    return candidates.toList();
  }

  static Set<String> normalizedStationSet(List<String> stationCandidates) {
    return stationCandidates
        .map(normalizeStationName)
        .where((name) => name.isNotEmpty)
        .toSet();
  }

  static String normalizeSubwayLineName(String? laneName) {
    final text = (laneName ?? '').trim();
    if (text.isEmpty) {
      return '';
    }

    final match = RegExp(r'\d+호선').firstMatch(text);
    return match?.group(0) ?? text;
  }

  static String normalizeStationName(dynamic name) {
    final text = _toString(name);
    if (text.isEmpty) {
      return '';
    }

    var normalized = text
        .replaceAll(RegExp(r'\([^)]*\)'), '')
        .replaceAll(RegExp(r'\s+'), '')
        .trim();
    if (normalized.endsWith('역') && normalized.length > 1) {
      normalized = normalized.substring(0, normalized.length - 1);
    }
    return normalized;
  }

  static String canonicalRouteKey(dynamic value) {
    final normalized = _normalizeRouteName(value);
    if (normalized.isEmpty) {
      return '';
    }

    final match = RegExp(r'^[0-9]+[A-Z]?').firstMatch(normalized);
    return match?.group(0) ?? normalized;
  }

  static String? _parseCongestion(Map<String, dynamic> source) {
    final code = _firstInt(source, const [
      'congestion',
      'crowded',
      'crowded1',
      'crowded2',
      'reride_Num1',
      'rerideNum1',
      'rerideNum',
    ]);
    if (code == 3 || code == 1) return '여유';
    if (code == 4 || code == 2 || code == 0) return '보통';
    if (code == 5 || code == 6) return '혼잡';
    return null;
  }

  static bool _isLikelyGyeonggiRecord(Map<String, dynamic> source) {
    return source.containsKey('predict_time1') ||
        source.containsKey('predict_time_sec1') ||
        source.containsKey('location_no1') ||
        source.containsKey('route_id') ||
        source.containsKey('crowded1');
  }

  static List<_BusArrivalSnapshot> _buildBusSnapshotsFromRecord(
    Map<String, dynamic> raw, {
    String? fallbackLaneName,
  }) {
    String routeNo = _firstText(raw, const [
      'routeNm',
      'routeNo',
      'busNo',
      'route_name',
      'route',
    ]);
    
    if (routeNo.isEmpty && fallbackLaneName != null && fallbackLaneName.isNotEmpty) {
      routeNo = fallbackLaneName.trim();
    }

    final snapshots = <_BusArrivalSnapshot>[
      _buildBusSnapshot(
        raw['arrival1'],
        routeNo: routeNo,
        fallbackLaneName: fallbackLaneName,
      ),
      _buildBusSnapshot(
        raw['arrival2'],
        routeNo: routeNo,
        fallbackLaneName: fallbackLaneName,
      ),
      _buildBusSnapshot(
        {
          'arrivalSec': raw['arrival1.arrivalSec'],
          'leftStation': raw['arrival1.leftStation'],
        },
        routeNo: routeNo,
        fallbackLaneName: fallbackLaneName,
      ),
      _buildBusSnapshot(
        {
          'arrivalSec': raw['arrival2.arrivalSec'],
          'leftStation': raw['arrival2.leftStation'],
        },
        routeNo: routeNo,
        fallbackLaneName: fallbackLaneName,
      ),
      _buildBusSnapshot(
        {
          'arrivalSec': raw['predict_time_sec1'] ?? raw['predictTimeSec1'],
          'leftStation': raw['location_no1'] ?? raw['locationNo1'],
          'congestion': raw['crowded1'],
        },
        routeNo: routeNo,
        fallbackLaneName: fallbackLaneName,
      ),
      _buildBusSnapshot(
        {
          'arrivalSec': raw['predict_time_sec2'] ?? raw['predictTimeSec2'],
          'leftStation': raw['location_no2'] ?? raw['locationNo2'],
          'congestion': raw['crowded2'],
        },
        routeNo: routeNo,
        fallbackLaneName: fallbackLaneName,
      ),
    ];

    if (snapshots.every((item) => item.remainMinutes == 0 && item.stationsLeft == 0)) {
      snapshots.add(
        _BusArrivalSnapshot(
          routeNo: routeNo.isNotEmpty ? routeNo : (fallbackLaneName?.trim() ?? ''),
          remainMinutes: _firstMinute(raw),
          stationsLeft: _firstInt(raw, const [
            'leftStation',
            'locationNo1',
            'location_no1',
            'remainStationCnt',
            'stationCnt',
          ]),
          congestion: _parseCongestion(raw),
        ),
      );
    }

    return snapshots;
  }

  static _BusArrivalSnapshot _buildBusSnapshot(
    dynamic source, {
    required String routeNo,
    String? fallbackLaneName,
  }) {
    if (source is! Map) {
      return _BusArrivalSnapshot(
        routeNo: routeNo.isNotEmpty ? routeNo : (fallbackLaneName?.trim() ?? ''),
        remainMinutes: 0,
        stationsLeft: 0,
      );
    }

    final map = source.cast<String, dynamic>();
    final arrivalSeconds = _firstInt(map, const [
      'arrivalSec',
      'arrtime',
      'arrivalTime',
      'predictTimeSec',
      'predict_time_sec',
    ]);
    final leftStation = _firstInt(map, const [
      'leftStation',
      'left_station',
      'locationNo',
      'location_no',
    ]);
    final congestionText = _parseCongestion(map);

    return _BusArrivalSnapshot(
      routeNo: routeNo.isNotEmpty ? routeNo : (fallbackLaneName?.trim() ?? ''),
      remainMinutes: _secondsToMinutesCeil(arrivalSeconds),
      stationsLeft: leftStation,
      congestion: congestionText,
    );
  }

  static int _secondsToMinutesCeil(int seconds) {
    if (seconds <= 0) {
      return 0;
    }
    return (seconds / 60).ceil();
  }

  static String _formatRealtimeStatus(int stopsAway, int minutes) {
    if (stopsAway <= 0 && minutes <= 0) {
      return '곧 도착';
    }
    if (stopsAway > 0 && minutes > 0) {
      return '${stopsAway}정거장 ${minutes}분전';
    }
    if (stopsAway > 0) {
      return '${stopsAway}정거장 전';
    }
    return '${minutes}분전';
  }

  static int _estimateSubwayStopsAway(Map<String, dynamic> source, int minutes) {
    final message = _toString(source['arvl_msg2']);
    final code = _toString(source['arvl_cd']);
    final inlineStops = RegExp(r'(\d+)\s*정거장').firstMatch(message);
    if (inlineStops != null) {
      return int.tryParse(inlineStops.group(1) ?? '') ?? 0;
    }

    if (message.contains('전전역')) {
      return 2;
    }
    if (message.contains('전역')) {
      return 1;
    }
    if (message.contains('당역') || code == '0' || code == '1' || code == '2') {
      return 0;
    }
    if (code == '3' || code == '4' || code == '5') {
      return 1;
    }

    if (minutes >= 4) {
      return (minutes / 2).ceil();
    }
    if (minutes >= 2) {
      return 1;
    }
    return 0;
  }

  static String _normalizeRouteName(dynamic value) {
    final text = _toString(value).toUpperCase();
    if (text.isEmpty) {
      return '';
    }

    return text
        .replaceAll('번', '')
        .replaceAll(RegExp(r'\s+'), '')
        .replaceAll('-', '')
        .replaceAll('_', '');
  }

  static int _subwayLocationPriority(int trainStatus) {
    switch (trainStatus) {
      case 0:
        return 0;
      case 1:
        return 1;
      case 3:
        return 2;
      default:
        return 3;
    }
  }

  static String _subwayLocationStatusLabel(int trainStatus) {
    switch (trainStatus) {
      case 0:
        return '곧 도착';
      case 1:
        return '도착 중';
      case 2:
        return '막 출발';
      default:
        return '접근 중';
    }
  }

  static int _firstMinute(Map<String, dynamic> source) {
    final secondValue = _firstInt(source, const [
      'arrtime',
      'arrivalSec',
      'leftSec',
      'predict_time_sec1',
      'predictTimeSec1',
    ]);
    if (secondValue > 0) {
      return (secondValue / 60).ceil();
    }

    final minuteValue = _firstInt(source, const [
      'predictTime1',
      'predict_time1',
      'leftTime',
      'remainMin',
    ]);
    if (minuteValue > 0) {
      return minuteValue;
    }

    return 0;
  }

  static int _firstInt(Map<String, dynamic> source, List<String> keys) {
    for (final key in keys) {
      final value = source[key];
      final parsed = _toInt(value);
      if (parsed > 0) {
        return parsed;
      }
    }
    return 0;
  }

  static String _firstText(Map<String, dynamic> source, List<String> keys) {
    for (final key in keys) {
      final value = _toString(source[key]);
      if (value.isNotEmpty) {
        return value;
      }
    }
    return '';
  }

  static int _toInt(dynamic value) {
    if (value is int) {
      return value;
    }
    if (value is double) {
      return value.round();
    }
    if (value is String) {
      return int.tryParse(value) ?? 0;
    }
    return 0;
  }

  static String _toString(dynamic value) {
    if (value == null) {
      return '';
    }
    return value.toString().trim();
  }
}

class _BusArrivalSnapshot {
  const _BusArrivalSnapshot({
    required this.routeNo,
    required this.remainMinutes,
    required this.stationsLeft,
    this.congestion,
  });

  final String routeNo;
  final int remainMinutes;
  final int stationsLeft;
  final String? congestion;
}

class _SubwayLocationSnapshot {
  const _SubwayLocationSnapshot({
    required this.trainNo,
    required this.stationName,
    required this.trainStatus,
    required this.updnLine,
    required this.delaySeconds,
  });

  final String trainNo;
  final String stationName;
  final int trainStatus;
  final int updnLine;
  final int delaySeconds;
}
