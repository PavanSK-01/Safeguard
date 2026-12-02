import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart' as geo;

import 'location_provider.dart';

/// The `geolocator`-backed provider (ADR-003 baseline).
///
/// Its Android implementation already runs a native foreground service, so it
/// is a truthful baseline. It is retained as the desktop/fallback path and as
/// the reference the native provider must match; the native provider is
/// preferred on mobile because this adapter ties the service lifetime to the
/// Dart stream subscription, which the native service does not.
///
/// It never persists or transmits a fix.
class PluginLocationProvider implements LocationProvider {
  PluginLocationProvider();

  @override
  String get name => 'geolocator';

  StreamSubscription<geo.Position>? _sub;
  StreamSubscription<geo.ServiceStatus>? _serviceSub;
  final StreamController<BackgroundSessionState> _sessionState =
      StreamController<BackgroundSessionState>.broadcast();

  BackgroundSessionState _state = BackgroundSessionState.inactive;
  BatteryPolicy _policy = BatteryPolicy.movingFar;
  int _fixCount = 0;
  DateTime? _lastFixAt;
  String? _lastError;
  bool _sessionActive = false;

  @override
  bool get sessionActive => _sessionActive;

  @override
  Stream<LocationFix> get fixes => _fixController.stream;
  final StreamController<LocationFix> _fixController =
      StreamController<LocationFix>.broadcast();

  @override
  Stream<BackgroundSessionState> get sessionState {
    // Replay the current state so a listener that attaches after start still
    // learns the session is running.
    return _sessionState.stream
        .transform(_PrependStreamTransformer<BackgroundSessionState>(_state));
  }

  @override
  Future<bool> isServiceEnabled() async {
    try {
      return await geo.Geolocator.isLocationServiceEnabled();
    } catch (error) {
      _lastError = '$error';
      return false;
    }
  }

  @override
  Future<LocationPermissionState> checkPermission() async {
    try {
      return _mapPermission(await geo.Geolocator.checkPermission());
    } catch (error) {
      _lastError = '$error';
      return LocationPermissionState.denied;
    }
  }

  @override
  Future<LocationPermissionState> requestPermission({
    bool background = false,
  }) async {
    try {
      final result = await geo.Geolocator.requestPermission();
      // geolocator has no all-the-time prompt: on Android 11+ the user must
      // choose it in system settings, and on iOS the second escalation is
      // handled by the system dialog. Report the truth and let the caller
      // explain the remaining settings trip (PRD §12.3).
      return _mapPermission(result);
    } catch (error) {
      _lastError = '$error';
      return LocationPermissionState.denied;
    }
  }

  @override
  Future<void> openLocationSettings() async {
    try {
      await geo.Geolocator.openAppSettings();
    } catch (error) {
      _lastError = '$error';
    }
  }

  @override
  Future<void> startSession(BatteryPolicy policy) async {
    if (_sessionActive && identical(policy, _policy)) return;
    _policy = policy;
    if (_sessionActive) {
      await applyPolicy(policy);
      return;
    }
    try {
      _sub = geo.Geolocator.getPositionStream(
        locationSettings: _settings(policy),
      ).listen(
        _onPosition,
        onError: _onError,
        cancelOnError: false,
      );
      _serviceSub = geo.Geolocator.getServiceStatusStream().listen(
        (status) => _emit(
          status == geo.ServiceStatus.enabled
              ? BackgroundSessionState.active
              : BackgroundSessionState.suspended,
        ),
        onError: (Object _) {},
      );
      _sessionActive = true;
      _emit(BackgroundSessionState.active);
    } catch (error) {
      _lastError = '$error';
      _sessionActive = false;
      _emit(BackgroundSessionState.inactive);
      throw LocationProviderException('Unable to start GPS: $error');
    }
  }

  @override
  Future<void> applyPolicy(BatteryPolicy policy) async {
    if (!_sessionActive || identical(policy, _policy)) return;
    _policy = policy;
    // geolocator can only change the settings object by restarting the stream.
    // The native provider reconfigures in place; this adapter is the fallback
    // path, so a brief restart is acceptable there.
    await _sub?.cancel();
    _sub = geo.Geolocator.getPositionStream(
      locationSettings: _settings(policy),
    ).listen(_onPosition, onError: _onError, cancelOnError: false);
  }

  @override
  Future<void> stopSession() async {
    await _sub?.cancel();
    _sub = null;
    await _serviceSub?.cancel();
    _serviceSub = null;
    _sessionActive = false;
    _emit(BackgroundSessionState.inactive);
  }

  @override
  Future<LocationDiagnostics> diagnostics() async {
    final permission = await checkPermission();
    return LocationDiagnostics(
      provider: name,
      sessionActive: _sessionActive,
      sessionState: _state,
      permission: permission,
      serviceEnabled: await isServiceEnabled(),
      fixCount: _fixCount,
      // geolocator exposes no precise/approximate distinction, so this adapter
      // cannot report it. The native provider reads it from the platform.
      approximateOnly: false,
      lastFixAt: _lastFixAt,
      lastError: _lastError,
    );
  }

  @override
  Future<void> dispose() async {
    await _sub?.cancel();
    _sub = null;
    await _serviceSub?.cancel();
    _serviceSub = null;
    await _fixController.close();
    await _sessionState.close();
  }

  // --- internals -----------------------------------------------------------

  geo.LocationSettings _settings(BatteryPolicy policy) {
    if (defaultTargetPlatform == TargetPlatform.android) {
      return geo.AndroidSettings(
        accuracy: _accuracy(policy.accuracy),
        distanceFilter: policy.distanceFilterMeters,
        intervalDuration: policy.interval,
        foregroundNotificationConfig: const geo.ForegroundNotificationConfig(
          notificationTitle: 'Rider Guard is monitoring your route',
          notificationText: 'Watching for restricted pedestrian zones',
          enableWakeLock: true,
          setOngoing: true,
        ),
      );
    }
    return geo.AppleSettings(
      accuracy: _accuracy(policy.accuracy),
      distanceFilter: policy.distanceFilterMeters,
      activityType: _activity(policy.activityType),
      pauseLocationUpdatesAutomatically: policy.pauseAutomatically,
      showBackgroundLocationIndicator: policy.showBackgroundIndicator,
      allowBackgroundLocationUpdates: policy.allowBackground,
    );
  }

  void _onPosition(geo.Position position) {
    _fixCount++;
    _lastFixAt = position.timestamp;
    _lastError = null;
    if (_fixController.isClosed) return;
    _fixController.add(
      LocationFix(
        latitude: position.latitude,
        longitude: position.longitude,
        timestamp: position.timestamp,
        accuracyMeters: position.accuracy,
        altitudeMeters: position.altitude,
        speedMetersPerSecond: position.speed,
        headingDegrees: position.heading,
        isMocked: position.isMocked,
      ),
    );
  }

  void _onError(Object error) {
    _lastError = '$error';
    _emit(BackgroundSessionState.suspended);
  }

  void _emit(BackgroundSessionState state) {
    _state = state;
    if (!_sessionState.isClosed) _sessionState.add(state);
  }

  static LocationPermissionState _mapPermission(geo.LocationPermission p) =>
      switch (p) {
        geo.LocationPermission.always => LocationPermissionState.always,
        geo.LocationPermission.whileInUse => LocationPermissionState.whileInUse,
        geo.LocationPermission.denied => LocationPermissionState.denied,
        geo.LocationPermission.deniedForever =>
          LocationPermissionState.deniedForever,
        geo.LocationPermission.unableToDetermine =>
          LocationPermissionState.notDetermined,
      };

  static geo.LocationAccuracy _accuracy(LocationAccuracyMode mode) =>
      switch (mode) {
        LocationAccuracyMode.high => geo.LocationAccuracy.high,
        LocationAccuracyMode.balanced => geo.LocationAccuracy.medium,
        LocationAccuracyMode.low => geo.LocationAccuracy.low,
        LocationAccuracyMode.passive => geo.LocationAccuracy.reduced,
      };

  static geo.ActivityType _activity(LocationActivityType type) =>
      switch (type) {
        LocationActivityType.other => geo.ActivityType.other,
        LocationActivityType.automotive => geo.ActivityType.automotiveNavigation,
        LocationActivityType.fitness => geo.ActivityType.fitness,
        LocationActivityType.navigation => geo.ActivityType.otherNavigation,
        LocationActivityType.airborne => geo.ActivityType.airborne,
      };
}

/// Emits [first] before forwarding the source stream, so a late listener still
/// sees the current session state.
class _PrependStreamTransformer<T> extends StreamTransformerBase<T, T> {
  const _PrependStreamTransformer(this.first);

  final T first;

  @override
  Stream<T> bind(Stream<T> stream) async* {
    yield first;
    yield* stream;
  }
}
