import 'package:geocoding/geocoding.dart';

class AddressFormatter {
  const AddressFormatter._();

  static String? sanitizePoiName(String? value) {
    if (value == null) {
      return null;
    }

    final trimmed = value.trim();
    if (trimmed.isEmpty || _looksLikeOnlyBuildingNumber(trimmed)) {
      return null;
    }

    if (trimmed.contains('특별시') ||
        trimmed.contains('광역시') ||
        trimmed.contains('로 ') ||
        trimmed.contains('길 ')) {
      return null;
    }

    return trimmed;
  }

  static String? sanitizeBuildingName(String? value) {
    if (value == null) {
      return null;
    }

    final trimmed = value.trim();
    if (trimmed.isEmpty || _looksLikeOnlyBuildingNumber(trimmed)) {
      return null;
    }

    return trimmed;
  }

  static String? compressAddress(String? fullAddress) {
    if (fullAddress == null) {
      return null;
    }

    final tokens = fullAddress
        .split(RegExp(r'\s+'))
        .where((part) => part.trim().isNotEmpty)
        .toList();

    if (tokens.isEmpty) {
      return null;
    }

    final filtered = tokens.where((token) {
      return token != '대한민국' && token != '서울특별시';
    }).toList();

    if (filtered.isEmpty) {
      return fullAddress.trim();
    }

    if (filtered.length >= 3) {
      return filtered.sublist(filtered.length - 3).join(' ');
    }

    return filtered.join(' ');
  }

  static String? firstNonEmpty(List<String?> values) {
    for (final value in values) {
      if (value == null) {
        continue;
      }

      final trimmed = value.trim();
      if (trimmed.isNotEmpty) {
        return trimmed;
      }
    }
    return null;
  }

  static String? pickBuildingName(Placemark place) {
    final candidate = place.name?.trim();
    if (candidate == null || candidate.isEmpty) {
      return null;
    }

    if (_looksLikeOnlyBuildingNumber(candidate)) {
      return null;
    }

    final lowerCandidate = candidate.toLowerCase();
    final road = place.street?.trim().toLowerCase();
    final locality = place.locality?.trim().toLowerCase();
    final subLocality = place.subLocality?.trim().toLowerCase();
    final admin = place.subAdministrativeArea?.trim().toLowerCase();

    final isGeneric =
        lowerCandidate == '대한민국' ||
        lowerCandidate == locality ||
        lowerCandidate == subLocality ||
        lowerCandidate == admin ||
        lowerCandidate == road;

    return isGeneric ? null : candidate;
  }

  static String? composeRoadAddress(Placemark place) {
    final district = firstNonEmpty([
      place.subAdministrativeArea,
      place.locality,
    ]);

    final roadName = firstNonEmpty([
      place.thoroughfare,
      _extractRoadNameFromStreet(place.street),
    ]);

    final roadNumber = firstNonEmpty([
      place.subThoroughfare,
      _extractRoadNumberFromStreet(place.street, roadName),
    ]);

    if (roadName == null) {
      return district;
    }

    final roadPart = [roadName, roadNumber]
        .where((part) => part != null && part.trim().isNotEmpty)
        .cast<String>()
        .join(' ');

    return [district, roadPart]
        .where((part) => part != null && part.trim().isNotEmpty)
        .cast<String>()
        .join(' ');
  }

  static bool _looksLikeOnlyBuildingNumber(String value) {
    final normalized = value.trim();
    return RegExp(r'^[0-9\-]+$').hasMatch(normalized);
  }

  static String? _extractRoadNameFromStreet(String? street) {
    if (street == null) {
      return null;
    }

    final trimmed = street.trim();
    if (trimmed.isEmpty) {
      return null;
    }

    final match = RegExp(r'^(.+?)\s+[0-9\-]+$').firstMatch(trimmed);
    if (match == null) {
      return trimmed;
    }

    return match.group(1)?.trim();
  }

  static String? _extractRoadNumberFromStreet(String? street, String? roadName) {
    if (street == null) {
      return null;
    }

    final trimmed = street.trim();
    if (trimmed.isEmpty) {
      return null;
    }

    if (roadName != null && trimmed.startsWith(roadName)) {
      final tail = trimmed.substring(roadName.length).trim();
      if (tail.isNotEmpty && RegExp(r'^[0-9\-]+$').hasMatch(tail)) {
        return tail;
      }
    }

    final match = RegExp(r'([0-9\-]+)$').firstMatch(trimmed);
    return match?.group(1);
  }
}
