import 'package:flutter/foundation.dart';
import '../models/route_api_models.dart';
import '../models/route_ui_models.dart';

class RouteRealtimeAdapter {
  /// 지하철 도착 API 응답을 화면용 문구(헤드라인/상세 목록)로 변환한다.
  static RealtimePanelData buildSubwayFromArrival(
    List<Map<String, dynamic>> records, {
    List<String>? targetStationNames,
    String? laneName,
  }) {
    if (records.isEmpty) {
      return const RealtimePanelData.empty();
    }

    var filteredRecords = records;

    if (laneName != null && laneName.isNotEmpty) {
      final targetSubwayId = _getSubwayId(laneName);
      if (targetSubwayId != null) {
        final lineRecords = filteredRecords
            .where((r) {
              final sid = _toString(r['subwayId'] ?? r['subway_id'] ?? r['subwayID']);
              return sid == targetSubwayId;
            })
            .toList();
        if (lineRecords.isNotEmpty) {
          filteredRecords = lineRecords;
        }
      }
    }
    if (targetStationNames != null && targetStationNames.isNotEmpty) {
      final normalizedTargets = targetStationNames
          .map(normalizeStationName)
          .where((e) => e.isNotEmpty)
          .toList();

      if (normalizedTargets.isNotEmpty) {
        // 1) 각 레코드별로 가장 먼저 매칭되는 역의 인덱스를 찾는다.
        final recordScores = <Map<String, dynamic>, int>{};
        int overallMinIndex = 999;

        for (final r in records) {
          final lineNm = normalizeStationName(_toString(r['train_line_nm'] ?? r['trainLineNm']));
          final bstatn = normalizeStationName(_toString(r['bstatn_nm'] ?? r['bstatnNm']));
          
          int recordMinIndex = 999;
          for (var i = 0; i < normalizedTargets.length; i++) {
            final target = normalizedTargets[i];
            // '방면' 정보 우선 매칭, 종착역은 보조적으로만 확인
            if (lineNm.contains(target) || bstatn.contains(target)) {
              recordMinIndex = i;
              break; 
            }
          }
          recordScores[r] = recordMinIndex;
          if (recordMinIndex < overallMinIndex) {
            overallMinIndex = recordMinIndex;
          }
        }

        // 2) 전체 레코드 중 가장 적합한 방면(최소 인덱스)을 찾았다면, 
        //    해당 방면과 같은 'updnLine'을 가진 레코드들만 남긴다.
        if (overallMinIndex < 999) {
          final bestRecords = filteredRecords.where((r) => recordScores[r] == overallMinIndex).toList();
          if (bestRecords.isNotEmpty) {
            final bestDirection = _toString(bestRecords.first['updnLine'] ?? bestRecords.first['updn_line']);
            
            filteredRecords = filteredRecords.where((r) {
              final dir = _toString(r['updnLine'] ?? r['updn_line']);
              return dir == bestDirection;
            }).toList();
          }
        }
      }
    }

    final sorted = [...filteredRecords]
      ..sort((a, b) => _toInt(a['barvl_dt'] ?? a['barvlDt']).compareTo(_toInt(b['barvl_dt'] ?? b['barvlDt'])));

    final first = sorted.first;
    final topSeconds = _toInt(first['barvl_dt'] ?? first['barvlDt']);
    final topMinutesCeil = _secondsToMinutesCeil(topSeconds);
    final topStops = _estimateSubwayStopsAway(first, topMinutesCeil);
    final lineText = _toString(first['train_line_nm'] ?? first['trainLineNm']);
    final formatDirectionText = (lineText.isNotEmpty && !lineText.contains('방면')) 
        ? ' / $lineText 방면' 
        : (lineText.isNotEmpty ? ' / $lineText' : '');

    String extraInfo = lineText.replaceAll(' - ', ' | ').replaceAll('-', '|');
    if (!extraInfo.contains('방면') && extraInfo.isNotEmpty) {
      extraInfo = '$extraInfo 방면';
    }

    String? message;
    final firstArvlMsg = _toString(first['arvl_msg2']);
    bool isArrivingSoon = firstArvlMsg.contains('당역') || firstArvlMsg.contains('진입') || firstArvlMsg.contains('도착') || (topSeconds <= 0 && topStops <= 0);
    
    if (isArrivingSoon) {
      if (firstArvlMsg.contains('곧 도착') || firstArvlMsg.contains('도착') || firstArvlMsg.contains('진입') || firstArvlMsg.contains('당역')) {
        message = firstArvlMsg.isNotEmpty ? firstArvlMsg : '곧 도착';
        if (message.contains('곧 도착') || message.contains('도착')) message = '곧 도착';
      } else {
        message = firstArvlMsg.isNotEmpty ? firstArvlMsg : '도착 중';
      }
    }

    // 상위 3개 도착 정보를 패널 상세 항목으로 구성.
    final details = sorted.take(3).map((item) {
      final rawDt = _toInt(item['barvl_dt'] ?? item['barvlDt']);
      final minutes = rawDt > 0 
          ? _secondsToMinutesCeil(rawDt)
          : null;
      final stops = _estimateSubwayStopsAway(item, minutes ?? 0);
      final displayMinutes = minutes ?? (stops > 0 ? stops * 2 : 0);
      
      final lane = _toString(item['train_line_nm'] ?? item['trainLineNm']);
      final dirText = (lane.isNotEmpty && !lane.contains('방면')) 
          ? ' / $lane 방면' 
          : (lane.isNotEmpty ? ' / $lane' : '');
      
      final msg = _toString(item['arvl_msg2']);
      final isArrived = msg.contains('당역') || msg.contains('도착') || msg.contains('진입') || (displayMinutes <= 0 && stops <= 0);

      if (isArrived) {
        final stMsg = _toString(item['arvl_msg2']);
        final displayMsg = (stMsg.contains('도착') || stMsg.isNotEmpty) ? stMsg : '도착 중';
        return '$displayMsg$dirText';
      }
      return '$displayMinutes분 / $stops정거장 전$dirText';
    }).toList();

    // 헤드라인 재계산 (상세 로직과 맞춤)
    final topMinutes = topSeconds > 0 ? topMinutesCeil : (topStops > 0 ? topStops * 2 : 0);
    final isArrivingActual = message != null || (topMinutes <= 0 && topStops <= 0);
    final finalHeadline = isArrivingActual 
        ? (message ?? '도착 중') + formatDirectionText
        : '$topMinutes분 / $topStops정거장 전$formatDirectionText';

    // snapshots 리스트를 BusArrivalSnapshot 모델로 채움 (차량 추적 용도)
    final snapshots = sorted.map((item) {
      final rawDt = _toInt(item['barvl_dt'] ?? item['barvlDt']);
      final minutes = rawDt > 0 ? _secondsToMinutesCeil(rawDt) : 0;
      final stops = _estimateSubwayStopsAway(item, minutes);
      final msg = _toString(item['arvl_msg2']);
      final isArrived = msg.contains('당역') || msg.contains('도착') || msg.contains('진입') || (minutes <= 0 && stops <= 0);
      
      final bt1 = item['btrainNo'];
      final bt2 = item['btrain_no'];
      final bt3 = item['trainNo'];
      final extractedVehId = _toString(bt1 ?? bt2 ?? bt3);
      
      if (kDebugMode) {
        debugPrint('🚇 [Subway-Parse] Raw Item keys -> ${item.keys.join(', ')}');
        debugPrint('🚇 [Subway-Parse] Raw Item -> btrainNo: $bt1, btrain_no: $bt2, trainNo: $bt3');
        debugPrint('🚇 [Subway-Parse] Extracted VehID: $extractedVehId');
      }

      return BusArrivalSnapshot(
        routeNo: (laneName != null && laneName.isNotEmpty) ? laneName : lineText,
        remainMinutes: minutes,
        stationsLeft: stops,
        plateNo: extractedVehId,
        vehId: extractedVehId,
        isArrivingSoon: isArrived,
        congestion: _toString(item['trainStatus'] ?? item['train_status']),
      );
    }).toList();

    return RealtimePanelData(
      headline: finalHeadline.trim(),
      details: details,
      expandLabel: '지하철 도착 정보 더보기',
      minutes: isArrivingActual ? null : topMinutes,
      stops: isArrivingActual ? null : topStops,
      message: message,
      extraInfo: extraInfo,
      snapshots: snapshots,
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
          return SubwayLocationSnapshot(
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
            return SubwayLocationSnapshot(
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
        snapshots: const [],
      );
    }

    final first = matched.first;
    final trainNoText = first.trainNo.isEmpty ? '' : '${first.trainNo} ';
    final headline = '$trainNoText${_subwayLocationStatusLabel(first.trainStatus)} / $selectedStation 방면';
    final details = matched.take(3).map((item) {
      final tNo = item.trainNo.isEmpty ? '' : '열차 ${item.trainNo} · ';
      return '$tNo${_subwayLocationStatusLabel(item.trainStatus)} / $selectedStation 방면';
    }).toList();

    return RealtimePanelData(
      headline: headline,
      details: details,
      expandLabel: '지하철 위치 정보 더보기',
      message: _subwayLocationStatusLabel(first.trainStatus),
      extraInfo: '$selectedStation 방면',
      snapshots: const [],
    );
  }


  static RealtimePanelData buildBusFromLocationSnapshots(
    List<Map<String, dynamic>> records, {
    String? laneName,
    int? boardingSeq,
  }) {
    if (records.isEmpty) return const RealtimePanelData.empty();
    
    final snapshots = records.map((rec) {
      final seq = _toInt(rec['stationSeq'] ?? rec['stSeq'] ?? rec['curr_st_seq']);
      final stopsLeft = (boardingSeq != null) ? (boardingSeq - seq) : 0;
      
      return BusArrivalSnapshot(
        routeNo: laneName ?? '',
        remainMinutes: 0,
        stationsLeft: stopsLeft >= 0 ? stopsLeft : 0,
        plateNo: _toString(rec['plainNo'] ?? rec['plateNo'] ?? rec['plate_no']),
        vehId: _toString(rec['vehId'] ?? rec['veh_id']),
        congestion: _parseCongestion(rec),
        isArrivingSoon: stopsLeft == 1,
      );
    }).toList();

    return RealtimePanelData(
      headline: snapshots.isNotEmpty 
          ? '${snapshots.first.plateNo} 운행 중' 
          : '후속 차량 조회 성공',
      details: snapshots.map((s) => s.plateNo ?? '').toList(),
      expandLabel: '버스 위치 정보 더보기',
      message: '후속 차량 물리적 순서 조회 완료',
      snapshots: snapshots,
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
    
    // [Resilient Check] records가 이미 해당 노선 정보만 담고 있을 경우(단일 레코드)에는 필터림 무시
    List<Map<String, dynamic>> filteredRecords;
    if (canonicalLaneName.isEmpty) {
      filteredRecords = records;
    } else if (records.length == 1) {
      filteredRecords = records;
    } else {
      filteredRecords = records.where((raw) {
        final routeName = canonicalRouteKey(
          _firstText(raw, const [
            'routeNm',
            'rtNm',
            'routeName',
            'routeNo',
            'route_name',
            'busNo',
            'route',
          ]),
        );
        if (routeName.isEmpty) return false;
        return routeName == canonicalLaneName;
      }).toList();
    }

    if (canonicalLaneName.isNotEmpty && filteredRecords.isEmpty) {
      return const RealtimePanelData.empty();
    }

    final snapshots = <BusArrivalSnapshot>[];
    for (final raw in filteredRecords) {
      final itemSnapshots = _buildBusSnapshotsFromRecord(raw, fallbackLaneName: laneName);
      snapshots.addAll(itemSnapshots);
    }

    if (snapshots.isEmpty) {
      // 이제 _buildBusSnapshotsFromRecord에서 최소 한 개의 placeholder를 생성하므로 
      // 여기에 도달했다면 정말 데이터가 없는 경우입니다.
      return const RealtimePanelData.empty();
    }

    snapshots.sort((a, b) => a.remainMinutes.compareTo(b.remainMinutes));

    final first = snapshots.first;
    final lane = laneName?.trim() ?? '';
    final headRoute = (first.routeNo.isNotEmpty) ? first.routeNo : lane;
    final plate = (first.plateNo != null && first.plateNo!.isNotEmpty) ? ' (${first.plateNo})' : '';
    
    final bool hasTiming = first.remainMinutes > 0 || first.stationsLeft > 0 || first.isArrivingSoon;
    
    final headline = hasTiming
        ? (headRoute.isNotEmpty
            ? '$headRoute$plate ${_formatRealtimeStatus(first.stationsLeft, first.remainMinutes)}'
            : '$plate ${_formatRealtimeStatus(first.stationsLeft, first.remainMinutes)}'.trim())
        : (headRoute.isNotEmpty ? '$headRoute 정보 없음' : '도착 정보 없음');

    String? message;
    if (hasTiming && (first.isArrivingSoon || (first.remainMinutes <= 0 && first.stationsLeft <= 0))) {
      message = '곧 도착';
    } else if (!hasTiming) {
      message = '운행 정보 없음';
    }

    final details = snapshots.take(8).map((item) {
      final route = item.routeNo.isNotEmpty ? item.routeNo : (lane.isEmpty ? '버스' : lane);
      final status = (item.isArrivingSoon || (item.remainMinutes <= 0 && item.stationsLeft <= 0))
          ? '곧 도착'
          : _formatRealtimeStatus(item.stationsLeft, item.remainMinutes);
      final congestion = item.congestion ?? '';
      
      String plate = '';
      if (item.plateNo != null && item.plateNo!.isNotEmpty) {
        final rawPlate = item.plateNo!.trim();
        final last4 = rawPlate.length >= 4 
            ? rawPlate.substring(rawPlate.length - 4) 
            : rawPlate;
        plate = ' ($last4)';
      }
      
      return '$route$plate@@$status@@$congestion';
    }).toList();

    return RealtimePanelData(
      headline: headline,
      details: details,
      expandLabel: '버스 도착 정보 더보기',
      minutes: (first.isArrivingSoon || (first.remainMinutes <= 0 && first.stationsLeft <= 0)) ? null : first.remainMinutes,
      stops: (first.isArrivingSoon || (first.remainMinutes <= 0 && first.stationsLeft <= 0)) ? null : first.stationsLeft,
      message: message,
      extraInfo: [first.congestion, first.plateNo].whereType<String>().where((e) => e.isNotEmpty).join(' · '),
      snapshots: snapshots,
    );
  }

  static RealtimePanelData filterWithTargetVehicle(
    RealtimePanelData data, {
    String? vehId,
    String? plateNo,
  }) {
    if (data.snapshots.isEmpty) return data;
    
    BusArrivalSnapshot? best;
    
    if (vehId != null || plateNo != null) {
      final targetPlateSuffix = (plateNo != null && plateNo.length >= 4)
          ? plateNo.substring(plateNo.length - 4)
          : plateNo;

      final matches = data.snapshots.where((s) {
        if (vehId != null && s.vehId == vehId) return true;
        if (targetPlateSuffix != null && s.plateNo != null && s.plateNo!.length >= 4) {
          final sP = s.plateNo!;
          final sPSuffix = sP.substring(sP.length - 4);
          if (sPSuffix == targetPlateSuffix) return true;
        }
        return false;
      }).toList();
      
      if (matches.isNotEmpty) {
        best = matches.first;
      }
    }

    best ??= data.snapshots.first;

    final status = (best.isArrivingSoon || (best.remainMinutes <= 0 && best.stationsLeft <= 0))
        ? '곧 도착'
        : _formatRealtimeStatus(best.stationsLeft, best.remainMinutes);
        
    final originalExtra = data.extraInfo ?? '';
    final plate = best.plateNo ?? '';
    final congestion = best.congestion ?? '';
    
    final infoParts = <String>[];
    if (originalExtra.isNotEmpty) infoParts.add(originalExtra);
    if (congestion.isNotEmpty && !originalExtra.contains(congestion)) infoParts.add(congestion);
    if (plate.isNotEmpty && !originalExtra.contains(plate)) infoParts.add(plate);

    return RealtimePanelData(
      headline: '${best.routeNo} $plate $status'.trim(),
      details: data.details,
      expandLabel: data.expandLabel,
      minutes: (best.isArrivingSoon || (best.remainMinutes <= 0 && best.stationsLeft <= 0)) ? null : best.remainMinutes,
      stops: (best.isArrivingSoon || (best.remainMinutes <= 0 && best.stationsLeft <= 0)) ? null : best.stationsLeft,
      message: (best.isArrivingSoon || (best.remainMinutes <= 0 && best.stationsLeft <= 0)) ? '곧 도착' : null,
      extraInfo: infoParts.join(' · '),
      snapshots: data.snapshots,
      matchedSnapshot: best,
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
          candidates.add('$normalized역');
        }
      }
    }

    addCandidateVariants(segment.startName);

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

    final normalized = text
        .replaceAll(RegExp(r'\([^)]*\)'), '')
        .replaceAll(RegExp(r'\s+'), '')
        .trim();
    
    String result = normalized;
    if (normalized.endsWith('역') && normalized.length > 1) {
      result = normalized.substring(0, normalized.length - 1);
    }
    
    return result;
  }

  static String? _getSubwayId(String laneName) {
    if (laneName.contains('1호선')) return '1001';
    if (laneName.contains('2호선')) return '1002';
    if (laneName.contains('3호선')) return '1003';
    if (laneName.contains('4호선')) return '1004';
    if (laneName.contains('5호선')) return '1005';
    if (laneName.contains('6호선')) return '1006';
    if (laneName.contains('7호선')) return '1007';
    if (laneName.contains('8호선')) return '1008';
    if (laneName.contains('9호선')) return '1009';
    if (laneName.contains('중앙선') || laneName.contains('경의중앙선')) return '1063';
    if (laneName.contains('공항철도')) return '1065';
    if (laneName.contains('경춘선')) return '1067';
    if (laneName.contains('수인분당선') || laneName.contains('분당선') || laneName.contains('수인선')) return '1075';
    if (laneName.contains('신분당선')) return '1077';
    if (laneName.contains('우이신설')) return '1092';
    if (laneName.contains('서해선')) return '1093';
    if (laneName.contains('신림선')) return '1094';
    if (laneName.contains('GTX')) return '1095';
    return null;
  }

  static List<String> buildFutureStationNames(RouteSegmentDetail segment, String currentStation) {
    final normalizedCurrent = normalizeStationName(currentStation);
    final targets = <String>[];
    
    bool foundCurrent = false;
    for (final station in segment.stations) {
      final normalized = normalizeStationName(station.name);
      if (foundCurrent) {
        targets.add(station.name);
      } else if (normalized == normalizedCurrent) {
        foundCurrent = true;
      }
    }

    if (segment.endName != null) {
      final normalizedEnd = normalizeStationName(segment.endName);
      if (normalizedEnd != normalizedCurrent && !targets.contains(segment.endName)) {
        targets.add(segment.endName!);
      }
    }

    return targets;
  }

  static String canonicalRouteKey(dynamic value) {
    final normalized = _normalizeRouteName(value);
    if (normalized.isEmpty) {
      return '';
    }

    final match = RegExp(r'([0-9]+)([A-Z]?)').firstMatch(normalized);
    if (match != null) {
      final numPart = match.group(1) ?? '';
      final alphaPart = match.group(2) ?? '';
      final numeric = int.tryParse(numPart);
      if (numeric != null) {
        return '$numeric$alphaPart';
      }
      return '$numPart$alphaPart';
    }
    return normalized;
  }

  static String? _parseCongestion(Map<String, dynamic> source) {
    final value = source['congestion'] ??
        source['crowded'] ??
        source['crowded1'] ??
        source['crowded2'] ??
        source['reride_Num1'] ??
        source['rerideNum1'] ??
        source['rerideNum'];

    if (value == null) return null;
    return _parseCongestionFromValue(value, source: source);
  }



  static List<BusArrivalSnapshot> _buildBusSnapshotsFromRecord(
    Map<String, dynamic> raw, {
    String? fallbackLaneName,
  }) {
    String routeNo = _firstText(raw, const [
      'routeNm',
      'rtNm',
      'routeNo',
      'busNo',
      'route_name',
      'route',
    ]);
    
    if (routeNo.isEmpty && fallbackLaneName != null && fallbackLaneName.isNotEmpty) {
      routeNo = fallbackLaneName.trim();
    }

    final snapshots = <BusArrivalSnapshot>[];

    for (final key in ['arrival1', 'arrival2']) {
      final s = _buildBusSnapshot(raw[key], routeNo: routeNo, fallbackLaneName: fallbackLaneName);
      if (s.remainMinutes > 0 || s.stationsLeft > 0 || s.isArrivingSoon) {
        snapshots.add(s);
      }
    }
    for (final suffix in ['1', '2']) {
      final s = _buildBusSnapshot(
        {
          'arrivalSec': raw['arrival$suffix.arrivalSec'],
          'leftStation': raw['arrival$suffix.leftStation'],
          'plainNo': raw['arrival$suffix.plainNo'],
          'plateNo': raw['arrival$suffix.plateNo'],
        },
        routeNo: routeNo,
        fallbackLaneName: fallbackLaneName,
      );
      if (s.remainMinutes > 0 || s.stationsLeft > 0 || s.isArrivingSoon) {
        snapshots.add(s);
      }
    }
    for (final idx in ['1', '2']) {
      final timeSec = raw['predict_time_sec$idx'] ?? raw['predictTimeSec$idx'];
      final timeMin = raw['predict_time$idx'] ?? raw['predictTime$idx'];
      final locNo = raw['location_no$idx'] ?? raw['locationNo$idx'];
      final congestion = raw['crowded$idx'];

      if (timeSec != null || timeMin != null || locNo != null) {
        final int seconds = _toInt(timeSec);
        final int minutes = seconds > 0
            ? _secondsToMinutesCeil(seconds)
            : _toInt(timeMin);
        final int stations = _toInt(locNo);

        final bool dataExists = timeSec != null || timeMin != null;
        final bool isArrivingSoon = dataExists && minutes <= 0 && stations <= 0;

        if (minutes > 0 || stations > 0 || isArrivingSoon) {
          snapshots.add(BusArrivalSnapshot(
            routeNo: routeNo.isNotEmpty ? routeNo : (fallbackLaneName?.trim() ?? ''),
            remainMinutes: minutes,
            stationsLeft: stations,
            congestion: _parseCongestionFromValue(congestion, source: raw),
            isArrivingSoon: isArrivingSoon,
            plateNo: _toString(raw['plate_no$idx'] ?? raw['plateNo$idx'] ?? raw['busPlateNo$idx'] ?? raw['bus_plate_no$idx'] ?? raw['plainNo$idx']),
            vehId: _toString(raw['veh_id$idx'] ?? raw['vehId$idx'] ?? raw['busId$idx'] ?? raw['veh_Id$idx']),
            timeToSlot: _toString(raw['time_to_slot$idx'] ?? raw['time_to_slot']),
          ));
        }
      }
    }

    if (snapshots.isEmpty) {
      final minutes = _firstMinute(raw);
      final stations = _firstNonNegativeInt(raw, const [
        'leftStation',
        'locationNo1',
        'location_no1',
        'remainStationCnt',
        'stationCnt',
      ]);
      if (minutes > 0 || stations > 0) {
        snapshots.add(
          BusArrivalSnapshot(
            routeNo: routeNo.isNotEmpty ? routeNo : (fallbackLaneName?.trim() ?? ''),
            remainMinutes: minutes,
            stationsLeft: stations,
            congestion: _parseCongestion(raw),
            plateNo: _toString(raw['plainNo'] ?? raw['plateNo'] ?? raw['busPlateNo'] ?? raw['bus_plate_no'] ?? raw['plain_no']),
            vehId: _toString(raw['vehId'] ?? raw['veh_id'] ?? raw['busId'] ?? raw['veh_Id']),
            timeToSlot: _toString(raw['timeToSlot'] ?? raw['time_to_slot']),
          ),
        );
      } else {
        // [Info Placeholder] 도착 시간 데이터는 없지만 매칭된 노선 정보가 있다면 
        // 빈 데이터라도 추가하여 "운행 정보 없음"을 표시할 수 있게 함
        snapshots.add(
          BusArrivalSnapshot(
            routeNo: routeNo.isNotEmpty ? routeNo : (fallbackLaneName?.trim() ?? ''),
            remainMinutes: 0,
            stationsLeft: 0,
            isArrivingSoon: false,
            plateNo: '',
          ),
        );
      }
    }

    return snapshots;
  }

  static BusArrivalSnapshot _buildBusSnapshot(
    dynamic source, {
    required String routeNo,
    String? fallbackLaneName,
  }) {
    if (source is! Map) {
      return BusArrivalSnapshot(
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

    return BusArrivalSnapshot(
      routeNo: routeNo.isNotEmpty ? routeNo : (fallbackLaneName?.trim() ?? ''),
      remainMinutes: _secondsToMinutesCeil(arrivalSeconds),
      stationsLeft: leftStation,
      congestion: congestionText,
      plateNo: _toString(map['plainNo'] ?? map['plateNo'] ?? map['busPlateNo'] ?? map['plate_no']),
      vehId: _toString(map['vehId'] ?? map['veh_id'] ?? map['busId']),
    );
  }

  static int _firstNonNegativeInt(Map<String, dynamic> source, List<String> keys) {
    for (final key in keys) {
      final value = source[key];
      if (value == null) continue;
      final parsed = _toInt(value);
      if (value is int || value is double || (value is String && value.isNotEmpty)) {
        return parsed;
      }
    }
    return -1;
  }

  static String? _parseCongestionFromValue(dynamic congestion, {Map<String, dynamic>? source}) {
    if (congestion == null) return null;
    final code = _toInt(congestion);
    if (code == 0) return null;

    final isSeoul = source != null && (
      source.containsKey('rerideNum') || 
      source.containsKey('reride_Num1') || 
      source.containsKey('arvlMsg1') ||
      source.containsKey('arrival1')
    );

    if (isSeoul) {
      if (code == 3) return '여유';
      if (code == 4) return '보통';
      if (code >= 5) return '혼잡';
    } else {
      if (code == 1) return '여유';
      if (code == 2) return '보통';
      if (code >= 3) return '혼잡';
    }

    return null;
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
      return '$stopsAway정거장 $minutes분전';
    }
    if (stopsAway > 0) {
      return '$stopsAway정거장 전';
    }
    return '$minutes분전';
  }

  static int _estimateSubwayStopsAway(Map<String, dynamic> source, int minutes) {
    final message = _toString(source['arvl_msg2']);
    final code = _toString(source['arvl_cd']);

    final specialMatch = RegExp(r'\[(\d+)\]번째\s*전역').firstMatch(message);
    if (specialMatch != null) {
      return int.tryParse(specialMatch.group(1) ?? '') ?? 0;
    }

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
    return text
        .replaceAll('버스', '')
        .replaceAll('마을', '')
        .replaceAll('경기', '')
        .replaceAll('서울', '')
        .replaceAll('지선', '')
        .replaceAll('간선', '')
        .replaceAll('광역', '')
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

