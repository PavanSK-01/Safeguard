import 'dart:async';

import 'package:krefeld_rider_guard/services/location/location_provider.dart';

/// A scriptable in-memory [LocationProvider] for automated tests.
///
/// It records every lifecycle call so the tests can assert the single-session
/// guarantee, and it lets a test drive fixes and platform session states as if
/// they came from the operating system.
class FakeLocationProvider implements LocationProvider {
  FakeLocationProvider({
    this.permission = LocationPermissionState.always,
    this.serviceEnabled = true,
    this.approximateOnly = false,
    this.providerName = 'fake',
    this.sessionAlreadyActive = false,
  }) : _sessionActive = sessionAlreadyActive;

  LocationPermissionState permission;
  bool serviceEnabled;
  bool approximateOnly;
  String providerName;

  /// Seeds the native session as already running, to simulate the Flutter
  /// interface being reopened while monitoring continues.
  bool sessionAlreadyActive;

  /// How many times a session was requested.
  int startSessionCount = 0;

  /// How many times the session was explicitly stopped.
  int stopSessionCount = 0;

  /// How many times the provider was disposed (detached).
  int disposeCount = 0;

  /// Every policy handed to [startSession] or [applyPolicy], in order.
  final List<BatteryPolicy> policies = <BatteryPolicy>[];

  final StreamController<LocationFix> _fixes =
      StreamController<LocationFix>.broadcast();
  final StreamController<BackgroundSessionState> _states =
      StreamController<BackgroundSessionState>.broadcast();

  bool _sessionActive;

  @override
  String get name => providerName;

  @override
  bool get sessionActive => _sessionActive;

  @override
  Stream<LocationFix> get fixes => _fixes.stream;

  @override
  Stream<BackgroundSessionState> get sessionState => _states.stream;

  @override
  Future<bool> isServiceEnabled() async => serviceEnabled;

  @override
  Future<LocationPermissionState> checkPermission() async => permission;

  @override
  Future<LocationPermissionState> requestPermission({
    bool background = false,
  }) async =>
      permission;

  @override
  Future<void> openLocationSettings() async {}

  @override
  Future<void> startSession(BatteryPolicy policy) async {
    startSessionCount++;
    policies.add(policy);
    if (_sessionActive) return;
    _sessionActive = true;
    _states.add(BackgroundSessionState.active);
  }

  @override
  Future<void> applyPolicy(BatteryPolicy policy) async {
    policies.add(policy);
  }

  @override
  Future<void> stopSession() async {
    stopSessionCount++;
    _sessionActive = false;
    if (!_states.isClosed) _states.add(BackgroundSessionState.inactive);
  }

  @override
  Future<LocationDiagnostics> diagnostics() async => LocationDiagnostics(
        provider: providerName,
        sessionActive: _sessionActive,
        sessionState:
            _sessionActive ? BackgroundSessionState.active : BackgroundSessionState.inactive,
        permission: permission,
        serviceEnabled: serviceEnabled,
        fixCount: 0,
        approximateOnly: approximateOnly,
      );

  @override
  Future<void> dispose() async {
    disposeCount++;
    // Deliberately does not stop the session: a running native session
    // survives the Flutter interface closing.
  }

  // --- test drivers --------------------------------------------------------

  void emitFix(LocationFix fix) => _fixes.add(fix);

  void emitSessionState(BackgroundSessionState state) => _states.add(state);

  Future<void> close() async {
    await _fixes.close();
    await _states.close();
  }
}
