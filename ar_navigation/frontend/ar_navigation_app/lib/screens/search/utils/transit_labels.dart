/// 교통수단 라벨/호선명/서비스 타입 표준화 유틸리티.
class TransitLabels {
  /// 카드 상단에 표시할 '수단 / 호선 / 서비스' 형태의 라벨을 구성한다.
  static String buildModeLabel(int trafficType, String? laneName) {
    final lane = (laneName ?? '').trim();

    if (trafficType == 1) {
      final lineName = extractSubwayLineName(lane);
      final serviceType = extractServiceType(trafficType, lane);
      if (lineName.isNotEmpty && serviceType.isNotEmpty) {
        return '지하철 / $lineName / $serviceType';
      }
      if (lineName.isNotEmpty) {
        return '지하철 / $lineName';
      }
      if (serviceType.isNotEmpty) {
        return '지하철 / $serviceType';
      }
      return '지하철';
    }

    if (trafficType == 2) {
      final serviceType = extractServiceType(trafficType, lane);
      if (serviceType.isNotEmpty) {
        return '버스 / $serviceType';
      }
      return '버스';
    }

    if (trafficType == 3) {
      return '도보';
    }

    return '이동';
  }

  static String extractSubwayLineName(String? laneName) {
    final lane = (laneName ?? '').trim();
    if (lane.isEmpty) {
      return '';
    }

    final normalized = lane
        .replaceAll('수도권 전철 ', '')
        .replaceAll('서울 지하철 ', '')
        .replaceAll('도시철도 ', '')
        .trim();

    final numbered = RegExp(
      r'(?:[1-9]|1[0-9]|2[0-9])호선',
    ).firstMatch(normalized)?.group(0);
    if (numbered != null) {
      return numbered;
    }

    final incheon = RegExp(r'인천\s?[12]호선').firstMatch(normalized)?.group(0);
    if (incheon != null) {
      return incheon.replaceAll(RegExp(r'\s+'), ' ');
    }

    const knownLines = [
      '경의중앙선',
      '수인분당선',
      '수인·분당선',
      '신분당선',
      '공항철도',
      '경춘선',
      '경강선',
      '서해선',
      '우이신설선',
      '신림선',
      '김포골드라인',
      '의정부경전철',
      '에버라인',
      '자기부상철도',
      'GTX-A',
      'GTX-B',
      'GTX-C',
      '동북선',
      '위례선',
      '인천 1호선',
      '인천 2호선',
      '신안산선',
    ];

    for (final line in knownLines) {
      if (normalized.contains(line)) {
        return line == '수인·분당선' ? '수인분당선' : line;
      }
    }

    return '';
  }

  static String extractServiceType(int trafficType, String? laneName) {
    final lane = (laneName ?? '').trim();
    if (lane.isEmpty) {
      return '';
    }

    if (trafficType == 1) {
      if (lane.contains('직행')) {
        return '직행';
      }
      if (lane.contains('급행')) {
        return '급행';
      }
      if (lane.contains('특급')) {
        return '특급';
      }
      return '';
    }

    if (trafficType != 2) {
      return '';
    }

    if (lane.contains('공항')) {
      return '공항';
    }
    if (lane.contains('심야')) {
      return '심야';
    }
    if (lane.contains('마을')) {
      return '마을';
    }
    if (lane.contains('순환')) {
      return '순환';
    }
    if (lane.contains('지선') || lane.contains('초록')) {
      return '지선';
    }
    if (lane.contains('간선') || lane.contains('파랑')) {
      return '간선';
    }
    if (lane.contains('광역')) {
      return '광역';
    }
    if (lane.contains('직행')) {
      return '직행';
    }
    if (lane.contains('급행')) {
      return '급행';
    }
    if (lane.contains('BRT')) {
      return 'BRT';
    }
    if (lane.contains('시외')) {
      return '시외';
    }
    if (lane.contains('좌석')) {
      return '좌석';
    }
    if (lane.contains('리무진')) {
      return '리무진';
    }

    final normalized = lane
        .toUpperCase()
        .replaceAll('번', '')
        .replaceAll(RegExp(r'\s+'), '');

    if (normalized.startsWith('M')) {
      return '광역';
    }

    if (RegExp(r'^5\d{3}[A-Z]?$').hasMatch(normalized)) {
      return '직행';
    }

    if (RegExp(r'^\d{3}[A-Z]?$').hasMatch(normalized)) {
      return '간선';
    }

    return '';
  }

  /// 모드 라벨과 lane 이름이 사실상 동일하면 lane 텍스트 중복 노출을 생략한다.
  static bool shouldShowLaneName(String modeLabel, String? laneName) {
    final lane = (laneName ?? '').trim();
    if (lane.isEmpty) {
      return false;
    }

    final normalizedMode = modeLabel
        .replaceFirst('지하철 / ', '')
        .replaceFirst('버스 / ', '')
        .trim();

    if (normalizedMode.isEmpty) {
      return true;
    }

    if (lane == normalizedMode ||
        lane.contains(normalizedMode) ||
        normalizedMode.contains(lane)) {
      return false;
    }

    return true;
  }
}