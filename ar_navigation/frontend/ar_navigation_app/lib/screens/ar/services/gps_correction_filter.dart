import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

class GpsCorrectionResult {
  final double rawLat;
  final double rawLng;
  final double correctedLat;
  final double correctedLng;
  final bool isJump;

  const GpsCorrectionResult({
    required this.rawLat,
    required this.rawLng,
    required this.correctedLat,
    required this.correctedLng,
    required this.isJump,
  });
}

class GpsCorrectionFilter {
  GpsCorrectionFilter({
    this.movingAverageWindow = 2,
    this.jumpSpeedThresholdMps = 25.0,
    this.jumpDistanceFloorMeters = 25.0,
    this.jumpDistanceMultiplier = 2.0,
    this.logInterval = const Duration(seconds: 2),
  });

  final int movingAverageWindow;
  final double jumpSpeedThresholdMps;
  final double jumpDistanceFloorMeters;
  final double jumpDistanceMultiplier;
  final Duration logInterval;

  final _Kalman1D _latFilter = _Kalman1D();
  final _Kalman1D _lngFilter = _Kalman1D();
  final List<_GeoPoint> _window = [];

  _GeoPoint? _lastAccepted;
  DateTime? _lastTimestamp;
  int _jumpStreak = 0;
  DateTime? _lastLogAt;

  void reset() {
    _latFilter.reset();
    _lngFilter.reset();
    _window.clear();
    _lastAccepted = null;
    _lastTimestamp = null;
    _jumpStreak = 0;
    _lastLogAt = null;
  }

  GpsCorrectionResult filter(Position raw) {
    final timestamp = raw.timestamp ?? DateTime.now();
    final dtSec = _lastTimestamp == null
        ? 1.0
        : (timestamp.difference(_lastTimestamp!).inMilliseconds / 1000.0)
            .clamp(0.05, 5.0);
    _lastTimestamp = timestamp;

    final rawPoint = _GeoPoint(raw.latitude, raw.longitude);
    final accuracy = raw.accuracy.isFinite ? raw.accuracy : 50.0;

    var isJump = false;
    if (_lastAccepted != null) {
      final distance = Geolocator.distanceBetween(
        _lastAccepted!.lat,
        _lastAccepted!.lng,
        raw.latitude,
        raw.longitude,
      );
      final speed = distance / dtSec;
      final jumpThreshold = math.max(
        jumpDistanceFloorMeters,
        accuracy * jumpDistanceMultiplier,
      );
      if (distance > jumpThreshold && speed > jumpSpeedThresholdMps) {
        isJump = true;
      }
    }

    if (isJump && _lastAccepted != null && _jumpStreak < 2) {
      _jumpStreak += 1;
      _maybeLog(rawPoint, _lastAccepted!, isJump, accuracy);
      return GpsCorrectionResult(
        rawLat: raw.latitude,
        rawLng: raw.longitude,
        correctedLat: _lastAccepted!.lat,
        correctedLng: _lastAccepted!.lng,
        isJump: true,
      );
    }

    if (isJump) {
      _jumpStreak = 0;
      _latFilter.reset(raw.latitude);
      _lngFilter.reset(raw.longitude);
      _window.clear();
      _lastAccepted = rawPoint;
      _window.add(rawPoint);
      _maybeLog(rawPoint, rawPoint, true, accuracy);
      return GpsCorrectionResult(
        rawLat: raw.latitude,
        rawLng: raw.longitude,
        correctedLat: raw.latitude,
        correctedLng: raw.longitude,
        isJump: true,
      );
    }

    _jumpStreak = 0;

    final meterToLat = 1 / 111111.0;
    final cosLat = math.cos(raw.latitude * math.pi / 180).abs().clamp(0.2, 1.0);
    final meterToLng = 1 / (111111.0 * cosLat);
    final processNoiseMeters =
        math.max(0.8, (raw.speed.isFinite ? raw.speed : 1.0) * dtSec);

    final qLat = math.pow(processNoiseMeters * meterToLat, 2).toDouble();
    final qLng = math.pow(processNoiseMeters * meterToLng, 2).toDouble();
    final rLat = math.pow(math.max(accuracy, 5.0) * meterToLat, 2).toDouble();
    final rLng = math.pow(math.max(accuracy, 5.0) * meterToLng, 2).toDouble();

    final kalmanLat = _latFilter.update(raw.latitude, q: qLat, r: rLat);
    final kalmanLng = _lngFilter.update(raw.longitude, q: qLng, r: rLng);

    _window.add(_GeoPoint(kalmanLat, kalmanLng));
    if (_window.length > movingAverageWindow) {
      _window.removeAt(0);
    }

    final avg = _average(_window);
    final correctedLat = (kalmanLat * 0.6) + (avg.lat * 0.4);
    final correctedLng = (kalmanLng * 0.6) + (avg.lng * 0.4);

    final corrected = _GeoPoint(correctedLat, correctedLng);
    _lastAccepted = corrected;

    _maybeLog(rawPoint, corrected, false, accuracy);
    return GpsCorrectionResult(
      rawLat: raw.latitude,
      rawLng: raw.longitude,
      correctedLat: correctedLat,
      correctedLng: correctedLng,
      isJump: false,
    );
  }

  void _maybeLog(
    _GeoPoint raw,
    _GeoPoint corrected,
    bool isJump,
    double accuracy,
  ) {
    if (!kDebugMode) return;
    final now = DateTime.now();
    if (_lastLogAt != null && now.difference(_lastLogAt!) < logInterval) {
      return;
    }
    _lastLogAt = now;

    final delta = Geolocator.distanceBetween(
      raw.lat,
      raw.lng,
      corrected.lat,
      corrected.lng,
    );

    debugPrint(
      '[GPS] raw=(${raw.lat.toStringAsFixed(6)}, '
      '${raw.lng.toStringAsFixed(6)}) '
      'corrected=(${corrected.lat.toStringAsFixed(6)}, '
      '${corrected.lng.toStringAsFixed(6)}) '
      'delta=${delta.toStringAsFixed(1)}m '
      'acc=${accuracy.toStringAsFixed(1)}m '
      'jump=$isJump',
    );
  }

  _GeoPoint _average(List<_GeoPoint> points) {
    var lat = 0.0;
    var lng = 0.0;
    for (final p in points) {
      lat += p.lat;
      lng += p.lng;
    }
    final count = points.isEmpty ? 1 : points.length;
    return _GeoPoint(lat / count, lng / count);
  }
}

class _Kalman1D {
  double? _x;
  double _p = 1.0;

  void reset([double? value]) {
    _x = value;
    _p = 1.0;
  }

  double update(double measurement, {required double q, required double r}) {
    _x ??= measurement;
    _p += q;
    final k = _p / (_p + r);
    _x = _x! + k * (measurement - _x!);
    _p = (1 - k) * _p;
    return _x!;
  }
}

class _GeoPoint {
  final double lat;
  final double lng;

  const _GeoPoint(this.lat, this.lng);
}
