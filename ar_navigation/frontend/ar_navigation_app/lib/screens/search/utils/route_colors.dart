import 'package:flutter/material.dart';

import 'transit_labels.dart';

class RouteColors {
  // 기본 색상
  static const Color walkColor = Color(0xFFAAAAAA);
  static const Color defaultTrainColor = Color(0xFF8652A1);
  static const Color defaultBusColor = Color(0xFF4B89DC);
  static const Color defaultSubwayColor = Color(0xFF2B9E5A);
  
  // 지하철 노선 색상 매핑
  static const Map<String, Color> _subwayColors = {
    '1호선': Color(0xFF0052A4),
    '2호선': Color(0xFF00A84D),
    '3호선': Color(0xFFEF7C1C),
    '4호선': Color(0xFF00A5DE),
    '5호선': Color(0xFF996CAC),
    '6호선': Color(0xFFCD7C2F),
    '7호선': Color(0xFF747F00),
    '8호선': Color(0xFFE6186C),
    '9호선': Color(0xFFBDB092),
    '경의중앙선': Color(0xFF77C4A3),
    '수인분당선': Color(0xFFF5A200),
    '경춘선': Color(0xFF0C8E72),
    '공항철도': Color(0xFF0090D2),
    '신분당선': Color(0xFFD4003B),
    '경강선': Color(0xFF003DA5),
    '서해선': Color(0xFF81A914),
    '우이신설선': Color(0xFFB0CE18),
    '신림선': Color(0xFF6789CA),
    '동북선': Color(0xFFB21935),
    '위례선': Color(0xFF808080),
    'GTX-A': Color(0xFF9A6292),
    'GTX-B': Color(0xFF234699),
    'GTX-C': Color(0xFF306E5B),
    '김포골드라인': Color(0xFFA17800),
    '인천 1호선': Color(0xFF7CA8D5),
    '인천 2호선': Color(0xFFED8B00),
    '자기부상철도': Color(0xFFFFCD12),
    '에버라인': Color(0xFF509F22),
    '의정부경전철': Color(0xFFFDA600),
    '신안산선': Color(0xFFF04938),
    'KTX': Color(0xFF204080),
    'ITX': Color(0xFF505457),
    'ITX-새마을': Color(0xFFC30E2F),
    'ITX-청춘': Color(0xFF1CAE4C),
    '새마을호': Color(0xFF5288F5),
    '무궁화호': Color(0xFFE06040),
    'SRT': Color(0xFF5A2149),
  };

  /// 버스 정보를 기반으로 색상 추출
  static Color getBusColor(String? typeOrName) {
    if (typeOrName == null || typeOrName.isEmpty) return defaultBusColor;

    final serviceType = TransitLabels.extractServiceType(2, typeOrName);
    switch (serviceType) {
      case '공항':
        return const Color(0xFF00a0e9);
      case '심야':
        return const Color(0xFF3d5bab);
      case '마을':
      case '지선':
        return const Color(0xFF53b332);
      case '순환':
        return const Color(0xFFf2b70a);
      case '광역':
      case '직행':
      case '급행':
      case 'BRT':
        return const Color(0xFFe60012);
      case '간선':
      case '좌석':
      case '리무진':
        return const Color(0xFF0068b7);
      case '시외':
        return const Color(0xFFa800ff);
    }
    
    // 단순 문자열 치환 전략: 이름이나 타입에 특정 키워드가 들어가면 해당 컬러 매핑 
    // 우선순위가 높은 광역/급행을 먼저 검사
    if (typeOrName.contains('광역') ||
        typeOrName.contains('급행') ||
        typeOrName.contains('직행') ||
        typeOrName.contains('BRT') ||
        typeOrName.contains('빨강') ||
        (typeOrName.contains('좌석') && (typeOrName.contains('급행') || typeOrName.contains('직행')))) {
      return const Color(0xFFe60012); // 광역, 급행버스 등 빨간색 계열
    }
    
    if (typeOrName.contains('간선') || typeOrName.contains('파랑')) {
      return const Color(0xFF0068b7); // 간선버스 등 파란색 계열
    }

    if (typeOrName.contains('지선') || typeOrName.contains('마을') || typeOrName.contains('초록')) {
      return const Color(0xFF53b332); // 지선, 마을버스 등 초록 무광 계열
    }

    if (typeOrName.contains('순환') || typeOrName.contains('노랑')) {
      return const Color(0xFFf2b70a); // 순환, 일반버스(노란)
    }

    if (typeOrName.contains('심야')) {
      return const Color(0xFF3d5bab); // 심야버스
    }

    if (typeOrName.contains('시외')) {
      return const Color(0xFFa800ff); // 시외버스 (보라)
    }

    if (typeOrName.contains('공항')) {
      return const Color(0xFF00a0e9); // 공항버스 (스카이블루)
    }

    if (typeOrName.contains('좌석') || typeOrName.contains('리무진')) {
      return const Color(0xFF0068b7); // 일반, 시내 좌석 (파란 계열)
    }

    return defaultBusColor;
  }

  /// trafficType과 레인(노선) 이름을 통한 컬러 추출
  static Color getColor(int trafficType, String? laneName) {
    switch (trafficType) {
      case 1: // 지하철
        if (laneName == null || laneName.isEmpty) return defaultSubwayColor;

        final extractedLineName = TransitLabels.extractSubwayLineName(laneName);
        if (extractedLineName.isNotEmpty &&
            _subwayColors.containsKey(extractedLineName)) {
          return _subwayColors[extractedLineName]!;
        }
        
        // 정규화된 이름으로 매핑 검색
        final normalized = laneName
            .replaceAll('수도권 전철 ', '')
            .replaceAll('서울 지하철 ', '')
            .replaceAll('도시철도 ', '')
            .replaceAll('.', '')
            .replaceAll('·', '')
            .trim();
        
        // Exact match
        if (_subwayColors.containsKey(normalized)) {
          return _subwayColors[normalized]!;
        }
        
        // 키워드 검사 매칭 (예: "수도권 전철 1호선" -> "1호선")
        for (var entry in _subwayColors.entries) {
          if (laneName.contains(entry.key) || normalized.contains(entry.key)) {
            return entry.value;
          }
        }
        
        return defaultSubwayColor;

      case 2: // 버스
        // 만약 Odsay API에서 구체적인 bus type (예: 간선버스 11, 지선버스 12 등)이 
        // string으로 따로 주어지지 않는다면, 이름 기반 추정에 한계가 있지만
        // api 특성상 type번호가 올 수도, laneName이 올 수도 있으므로 이름만 우선 사용
        return getBusColor(laneName);
        
      case 3: // 걷기
        return walkColor;
        
      case 4: // 일반(고속/시외/기차)
      case 5:
      case 6:
      case 7:
        if (laneName != null) {
          for (var entry in _subwayColors.entries) {
            if (laneName.contains(entry.key)) return entry.value;
          }
        }
        return defaultTrainColor;

      default:
        return const Color(0xFF999999);
    }
  }

  static IconData getIcon(int trafficType) {
    switch (trafficType) {
      case 1:
        return Icons.directions_subway;
      case 2:
        return Icons.directions_bus;
      case 3:
        return Icons.directions_walk;
      case 4:
      case 5:
      case 6:
      case 7:
        return Icons.directions_railway;
      default:
        return Icons.route;
    }
  }
}
