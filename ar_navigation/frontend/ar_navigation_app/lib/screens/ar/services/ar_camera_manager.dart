import 'dart:async';
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';

/// AR 카메라를 싱글톤으로 관리하여 화면 전환 시 자원 충돌을 방지하고 성능을 개선합니다.
/// 클라이언트 추적(Set<Object>)을 도입하여 중복 초기화 및 잘못된 해제를 방지합니다.
class ArCameraManager {
  ArCameraManager._();
  static final ArCameraManager instance = ArCameraManager._();

  CameraController? _controller;
  bool _isInitializing = false;
  bool _isDisposing = false;
  final Set<Object> _clients = {};
  Timer? _disposeTimer;
  List<CameraDescription>? _cachedCameras;

  // busy-wait 대신 Completer를 사용하여 CPU 스핀 방지
  Completer<void>? _disposeCompleter;
  Completer<void>? _initCompleter;

  bool get isInitialized {
    if (_controller == null || _isDisposing) return false;
    try {
      return _controller!.value.isInitialized;
    } catch (_) {
      return false;
    }
  }

  /// 카메라 컨트롤러를 가져옵니다. 이미 초기화되어 있다면 재사용합니다.
  /// [token]은 통상적으로 화면(State) 자신을 전달합니다.
  Future<CameraController?> getController(Object token) async {
    _clients.add(token);
    _disposeTimer?.cancel(); // 새로운 클라이언트가 오면 정리 타이머 취소

    // 이미 해제 중이라면 완료될 때까지 대기 (Completer 기반, CPU 스핀 없음)
    if (_isDisposing && _disposeCompleter != null) {
      if (kDebugMode) debugPrint('[ArCameraManager] Waiting for disposal to complete...');
      await _disposeCompleter!.future;
    }

    if (_controller != null && _controller!.value.isInitialized) {
      if (kDebugMode) debugPrint('[ArCameraManager] Reusing existing camera controller for client: ${token.hashCode}');
      return _controller;
    }

    // 이미 초기화 중이라면 완료될 때까지 대기 (Completer 기반)
    if (_isInitializing && _initCompleter != null) {
      if (kDebugMode) debugPrint('[ArCameraManager] Already initializing, waiting...');
      await _initCompleter!.future;
      return _controller;
    }

    _isInitializing = true;
    _initCompleter = Completer<void>();
    try {
      if (kDebugMode) debugPrint('[ArCameraManager] Starting new camera initialization for client: ${token.hashCode}');

      _cachedCameras ??= await availableCameras();
      if (_cachedCameras == null || _cachedCameras!.isEmpty) return null;

      // dispose가 대기 중이면 초기화를 시도하지 않음
      if (_isDisposing) {
        if (kDebugMode) debugPrint('[ArCameraManager] Disposal requested during init setup, aborting.');
        return null;
      }

      final controller = CameraController(
        _cachedCameras!.first,
        ResolutionPreset.medium, // 부하 최소화를 위해 medium 사용
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );

      await controller.initialize();

      // 초기화 완료 후 dispose가 요청되었으면 즉시 정리
      if (_isDisposing) {
        if (kDebugMode) debugPrint('[ArCameraManager] Disposal requested during init, disposing new controller.');
        await controller.dispose().timeout(const Duration(seconds: 4)).catchError((_) => null);
        return null;
      }

      _controller = controller;
      if (kDebugMode) debugPrint('[ArCameraManager] Initialization completed at ${DateTime.now()}');
      return _controller;
    } catch (e) {
      if (kDebugMode) debugPrint('[ArCameraManager] Initialization error: $e');
      _controller = null;
      return null;
    } finally {
      _isInitializing = false;
      _initCompleter?.complete();
      _initCompleter = null;
    }
  }

  /// 카메라 사용이 끝났음을 알립니다. 모든 클라이언트가 해제되면 일정 시간 후 정리합니다.
  /// [token]은 해제를 요청하는 주체(화면 등)입니다.
  /// [immediate]가 true이면 데드락 방지를 위해 즉시 정리합니다. (전환 모드가 다를 때 추천)
  void release(Object token, {bool immediate = false}) {
    _clients.remove(token);
    if (kDebugMode) debugPrint('[ArCameraManager] Client released: ${token.hashCode}. Remaining: ${_clients.length}');

    if (_clients.isEmpty) {
      if (immediate) {
        // [Non-blocking] 비동기로 즉시 Dispose 호출하되 caller를 기다리게 하지 않음
        forceDispose();
      } else {
        _scheduleDispose();
      }
    }
  }

  void _scheduleDispose() {
    _disposeTimer?.cancel();
    _disposeTimer = Timer(const Duration(seconds: 5), () {
      if (_clients.isEmpty) {
        forceDispose();
      }
    });
  }

  /// 강제 정리 (로그아웃이나 전체 경로 종료 시)
  Future<void> forceDispose() async {
    _disposeTimer?.cancel();

    // 초기화가 진행 중이면 완료될 때까지 대기 (Completer + 타임아웃)
    if (_isInitializing && _initCompleter != null) {
      if (kDebugMode) debugPrint('[ArCameraManager] Waiting for initialization to complete before disposing...');
      await _initCompleter!.future.timeout(
        const Duration(seconds: 5),
        onTimeout: () {
          if (kDebugMode) debugPrint('[ArCameraManager] Init wait timed out after 5s');
        },
      );
    }

    if (_controller != null && !_isDisposing) {
      if (kDebugMode) debugPrint('[ArCameraManager] Disposing camera resources... (Clients: ${_clients.length})');
      _isDisposing = true;
      _disposeCompleter = Completer<void>();
      _clients.clear();

      final toDispose = _controller!;
      _controller = null; // 재진입 시 null임을 미리 알림

      try {
        if (kDebugMode) debugPrint('[ArCameraManager] Calling native dispose... ${DateTime.now()}');
        // pausePreview가 일부 기기에서 Hang을 유발할 수 있어 제외하고 즉시 dispose 시도
        await toDispose.dispose()
            .timeout(const Duration(seconds: 4))
            .catchError((e) => null);
        if (kDebugMode) debugPrint('[ArCameraManager] Disposal completed at ${DateTime.now()}');
      } catch (e) {
        if (kDebugMode) debugPrint('[ArCameraManager] Dispose error: $e');
      } finally {
        _isDisposing = false;
        _disposeCompleter?.complete();
        _disposeCompleter = null;
      }
    }
  }
}
