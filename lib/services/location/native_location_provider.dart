import 'dart:async';

import 'package:flutter/services.dart';

import 'location_provider.dart';

/// The channel-backed provider that talks to the native monitoring engines:
/// a Kotlin foreground location service on Android and a Swift Core Location
/// manager on iOS (PRD §12.2–§12.4).
///
/// The native side owns the acquisition session, so it keeps running while the
/// Flutter interface is closed and the screen is locked, and re-attaching the
/// interface observes the same session instead of starting a new one. The
/// Dart engine stays authoritative for evaluation (ADR-004): this provider
/// only produces fixes.
///
/// Nothing here persists or transmits a fix.
class NativeLocationProvider implements LocationProvider {
  NativeLocationProvider({
    MethodChannel? methodChannel,
    EventChannel? fixesChannel,
    EventChannel? sessionChannel,
  })  : _method = methodChannel ??
            const MethodChannel('de.krefeld.rider_guard/location'),
        _fixesChannel = fixesChannel ??
            const EventChannel('de.krefeld.rider_guard/location_fixes'),
        _sessionChannel = sessionChannel ??
            const EventChannel('de.krefeld.rider_guard/location_session');

  final MethodChannel _method;
  final EventChannel _fixesChannel;
  final EventChannel _sessionChannel;

  @override
  String get name => 'native';

  Stream<LocationFix>? _fixes;
  Stream<BackgroundSessionState>? _sessionState;
  final StreamController<BackgroundSessionState> _stateController =
      StreamController<BackgroundSessionState>.broadcast();
  StreamSubscription<Object?>? _nativeStateSub;

  BackgroundSessionState _state = BackgroundSessionState.inactive;
  BatteryPolicy _policy = BatteryPolicy.movingFar;
  bool _sessionActive = false;

  @override
  bool get sessionActive => _sessionActive;

  @override
  Stream<LocationFix> get fixes => _fixes ??= _fixesChannel
      .receiveBroadcastStream()
      .map((event) => _decodeFix(Map<Object?, Object?>.from(event as Map)));

  @override
  Stream<BackgroundSessionState> get sessionState {
    if (_sessionState != null) return _sessionState!;
    _nativeStateSub = _sessionChannel.receiveBroadcastStream().listen(
      (event) => _emitLocal(
        _decodeState(Map<Object?, Object?>.from(event as Map)),
      ),
      onError: (Object _) {},
    );
    // Replay the last known state so a listener attaching after start still
    // learns the session is running.
    return _sessionState = _stateController.stream
        .transform(_PrependStateTransformer(_state));
  }

  @override
  Future<bool> isServiceEnabled() async {
    try {
      return await _method.invokeMethod<bool>('isServiceEnabled') ?? false;
    } on PlatformException catch (error) {
      throw LocationProviderException(error.message ?? error.code);
    } on MissingPluginException {
      throw const LocationProviderException(
        'The native location service is not registered on this build.',
      );
    }
  }

  @override
  Future<LocationPermissionState> checkPermission() async {
    try {
      final raw = await _method.invokeMethod<String>('checkPermission');
      return _decodePermission(raw);
    } on PlatformException catch (error) {
      throw LocationProviderException(error.message ?? error.code);
    } on MissingPluginException {
      throw const LocationProviderException(
        'The native location service is not registered on this build.',
      );
    }
  }

  @override
  Future<LocationPermissionState> requestPermission({
    bool background = false,
  }) async {
    try {
      final raw = await _method.invokeMethod<String>('requestPermission',
          <String, Object?>{'background': background});
      return _decodePermission(raw);
    } on PlatformException catch (error) {
      throw LocationProviderException(error.message ?? error.code);
    } on MissingPluginException {
      throw const LocationProviderException(
        'The native location service is not registered on this build.',
      );
    }
  }

  @override
  Future<void> openLocationSettings() async {
    try {
      await _method.invokeMethod<void>('openLocationSettings');
    } on PlatformException catch (error) {
      throw LocationProviderException(error.message ?? error.code);
    } on MissingPluginException {
      throw const LocationProviderException(
        'The native location service is not registered on this build.',
      );
    }
  }

  @override
  Future<void> startSession(BatteryPolicy policy) async {
    _policy = policy;
    // Idempotent: a session already owned by the native service is never
    // restarted, which is how re-opening the Flutter interface avoids a
    // duplicate monitoring session.
    final alreadyActive = await _probeActive();
    try {
      await _method.invokeMethod<void>('startSession', policy.toWire());
    } on PlatformException catch (error) {
      throw LocationProviderException(error.message ?? error.code);
    } on MissingPluginException {
      throw const LocationProviderException(
        'The native location service is not registered on this build.',
      );
    }
    _sessionActive = true;
    if (!alreadyActive) _emitLocal(BackgroundSessionState.active);
  }

  @override
  Future<void> applyPolicy(BatteryPolicy policy) async {
    if (!_sessionActive || identical(policy, _policy)) return;
    _policy = policy;
    try {
      await _method.invokeMethod<void>('applyPolicy', policy.toWire());
    } on PlatformException catch (error) {
      throw LocationProviderException(error.message ?? error.code);
    } on MissingPluginException {
      throw const LocationProviderException(
        'The native location service is not registered on this build.',
      );
    }
  }

  @override
  Future<void> stopSession() async {
    try {
      await _method.invokeMethod<void>('stopSession');
    } on PlatformException catch (error) {
      throw LocationProviderException(error.message ?? error.code);
    } on MissingPluginException {
      throw const LocationProviderException(
        'The native location service is not registered on this build.',
      );
    }
    _sessionActive = false;
    _emitLocal(BackgroundSessionState.inactive);
  }

  @override
  Future<LocationDiagnostics> diagnostics() async {
    try {
      final raw = await _method.invokeMethod<Object?>('diagnostics');
      if (raw is! Map) {
        return _fallbackDiagnostics();
      }
      final map = Map<Object?, Object?>.from(raw);
      _sessionActive = map['sessionActive'] == true;
      _state = _decodeState(map);
      return LocationDiagnostics(
        provider: name,
        sessionActive: _sessionActive,
        sessionState: _state,
        permission: _decodePermission(map['permission'] as String?),
        serviceEnabled: map['serviceEnabled'] == true,
        fixCount: (map['fixCount'] as num?)?.toInt() ?? 0,
        approximateOnly: map['approximateOnly'] == true,
        lastFixAt: _decodeTimestamp(map['lastFixAtMs']),
        lastError: map['lastError'] as String?,
      );
    } on PlatformException catch (error) {
      throw LocationProviderException(error.message ?? error.code);
    } on MissingPluginException {
      throw const LocationProviderException(
        'The native location service is not registered on this build.',
      );
    }
  }

  @override
  Future<void> dispose() async {
    await _nativeStateSub?.cancel();
    _nativeStateSub = null;
    await _stateController.close();
    // The native session is deliberately left running: stopping it is the
    // explicit, user-visible action, not an artefact of the interface closing.
  }

  // --- internals -----------------------------------------------------------

  /// Reads the native session flag without starting anything. Used to make
  /// [startSession] idempotent across interface restarts.
  Future<bool> _probeActive() async {
    if (_sessionActive) return true;
    try {
      final raw = await _method.invokeMethod<Object?>('sessionActive');
      _sessionActive = raw == true;
    } on PlatformException {
      // Fall through: a probe failure must not block the rider's action.
    } on MissingPluginException {
      // Let startSession raise the clear, actionable error.
    }
    return _sessionActive;
  }

  void _emitLocal(BackgroundSessionState state) {
    _state = state;
    if (!_stateController.isClosed) _stateController.add(state);
  }

  LocationDiagnostics _fallbackDiagnostics() => LocationDiagnostics(
        provider: name,
        sessionActive: _sessionActive,
        sessionState: _state,
        permission: LocationPermissionState.denied,
        serviceEnabled: false,
        fixCount: 0,
      );

  static LocationFix _decodeFix(Map<Object?, Object?> map) => LocationFix(
        latitude: (map['latitude'] as num).toDouble(),
        longitude: (map['longitude'] as num).toDouble(),
        timestamp: _decodeTimestamp(map['timestampMs']) ?? DateTime.now().toUtc(),
        accuracyMeters: (map['accuracyMeters'] as num?)?.toDouble() ?? 0,
        altitudeMeters: (map['altitudeMeters'] as num?)?.toDouble(),
        speedMetersPerSecond: (map['speedMetersPerSecond'] as num?)?.toDouble(),
        headingDegrees: (map['headingDegrees'] as num?)?.toDouble(),
        isMocked: map['isMocked'] == true,
      );

  static BackgroundSessionState _decodeState(Map<Object?, Object?> map) {
    final raw = map['sessionState'] as String? ?? map['state'] as String?;
    return switch (raw) {
      'active' => BackgroundSessionState.active,
      'suspended' => BackgroundSessionState.suspended,
      _ => BackgroundSessionState.inactive,
    };
  }

  static LocationPermissionState _decodePermission(String? raw) =>
      switch (raw) {
        'always' => LocationPermissionState.always,
        'whileInUse' => LocationPermissionState.whileInUse,
        'deniedForever' => LocationPermissionState.deniedForever,
        'notDetermined' => LocationPermissionState.notDetermined,
        _ => LocationPermissionState.denied,
      };

  static DateTime? _decodeTimestamp(Object? raw) {
    if (raw is! num) return null;
    return DateTime.fromMillisecondsSinceEpoch(raw.toInt(), isUtc: true);
  }
}

/// Emits [first] before forwarding the source stream, so a late listener still
/// sees the current session state.
class _PrependStateTransformer
    extends StreamTransformerBase<BackgroundSessionState, BackgroundSessionState> {
  const _PrependStateTransformer(this.first);

  final BackgroundSessionState first;

  @override
  Stream<BackgroundSessionState> bind(Stream<BackgroundSessionState> stream) async* {
    yield first;
    yield* stream;
  }
}
