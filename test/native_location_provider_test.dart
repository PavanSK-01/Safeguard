import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:krefeld_rider_guard/services/location/location_provider.dart';
import 'package:krefeld_rider_guard/services/location/native_location_provider.dart';

/// Captures the mock event sink so a test can push native events by hand.
class _FakeStreamHandler implements MockStreamHandler {
  MockStreamHandlerEventSink? sink;
  int listenCount = 0;
  int cancelCount = 0;

  @override
  void onListen(Object? arguments, MockStreamHandlerEventSink events) {
    listenCount++;
    sink = events;
  }

  @override
  void onCancel(Object? arguments) {
    cancelCount++;
    sink = null;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Distinct test channel names so the mocks never collide with a real bridge.
  const MethodChannel methodChannel = MethodChannel('test/rider_guard/location');
  const EventChannel fixesChannel = EventChannel('test/rider_guard/fixes');
  const EventChannel sessionChannel = EventChannel('test/rider_guard/session');

  final List<MethodCall> calls = <MethodCall>[];
  late _FakeStreamHandler fixesHandler;
  late _FakeStreamHandler sessionHandler;
  late TestDefaultBinaryMessenger messenger;

  // Values the mocked native side reports back.
  bool nativeSessionActive = false;
  Map<String, Object?> nativeDiagnostics = <String, Object?>{};
  String nativePermission = 'always';

  NativeLocationProvider provider() => NativeLocationProvider(
        methodChannel: methodChannel,
        fixesChannel: fixesChannel,
        sessionChannel: sessionChannel,
      );

  setUp(() {
    calls.clear();
    nativeSessionActive = false;
    nativeDiagnostics = <String, Object?>{};
    nativePermission = 'always';

    messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(methodChannel, (MethodCall call) async {
      calls.add(call);
      switch (call.method) {
        case 'sessionActive':
          return nativeSessionActive;
        case 'diagnostics':
          return nativeDiagnostics;
        case 'isServiceEnabled':
          return true;
        case 'checkPermission':
          return nativePermission;
        case 'requestPermission':
          return nativePermission;
        default:
          return null;
      }
    });

    fixesHandler = _FakeStreamHandler();
    sessionHandler = _FakeStreamHandler();
    messenger.setMockStreamHandler(fixesChannel, fixesHandler);
    messenger.setMockStreamHandler(sessionChannel, sessionHandler);
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(methodChannel, null);
    messenger.setMockStreamHandler(fixesChannel, null);
    messenger.setMockStreamHandler(sessionChannel, null);
  });

  group('NativeLocationProvider — method channel contract (PRD §12.2)', () {
    test('startSession sends the exact wire policy', () async {
      final subject = provider();
      await subject.startSession(BatteryPolicy.movingNear);

      final start = calls.singleWhere((call) => call.method == 'startSession');
      expect(start.arguments, BatteryPolicy.movingNear.toWire());
      expect(subject.sessionActive, isTrue);
    });

    test('startSession probes the native session without starting a second one',
        () async {
      nativeSessionActive = true;
      final subject = provider();
      await subject.startSession(BatteryPolicy.movingFar);

      // The probe runs first, the start still goes through once.
      expect(calls.first.method, 'sessionActive');
      expect(calls.where((call) => call.method == 'startSession').length, 1);
    });

    test('applyPolicy is skipped when the session is inactive', () async {
      final subject = provider();
      await subject.applyPolicy(BatteryPolicy.stationary);
      expect(calls, isEmpty);
    });

    test('applyPolicy is skipped when the policy is unchanged', () async {
      final subject = provider();
      await subject.startSession(BatteryPolicy.movingNear);
      calls.clear();

      await subject.applyPolicy(BatteryPolicy.movingNear);
      expect(calls, isEmpty);
    });

    test('applyPolicy forwards a changed policy once the session is active',
        () async {
      final subject = provider();
      await subject.startSession(BatteryPolicy.movingNear);
      calls.clear();

      await subject.applyPolicy(BatteryPolicy.stationary);
      final applied = calls.singleWhere((call) => call.method == 'applyPolicy');
      expect(applied.arguments, BatteryPolicy.stationary.toWire());
    });

    test('stopSession ends the session and reports it inactive', () async {
      final subject = provider();
      await subject.startSession(BatteryPolicy.movingFar);
      await subject.stopSession();

      expect(calls.where((call) => call.method == 'stopSession').length, 1);
      expect(subject.sessionActive, isFalse);
    });

    test('dispose detaches but never stops the native session', () async {
      final subject = provider();
      await subject.startSession(BatteryPolicy.movingFar);
      calls.clear();

      await subject.dispose();

      expect(calls.where((call) => call.method == 'stopSession'), isEmpty);
    });

    test('requestPermission forwards the background flag', () async {
      final subject = provider();
      nativePermission = 'whileInUse';

      final state = await subject.requestPermission(background: true);

      final call = calls.singleWhere((c) => c.method == 'requestPermission');
      expect(call.arguments, <String, Object?>{'background': true});
      expect(state, LocationPermissionState.whileInUse);
    });
  });

  group('NativeLocationProvider — wire decoding (PRD §12.2)', () {
    test('permission strings map to the platform-independent states', () async {
      final subject = provider();
      const Map<String, LocationPermissionState> expected =
          <String, LocationPermissionState>{
        'always': LocationPermissionState.always,
        'whileInUse': LocationPermissionState.whileInUse,
        'deniedForever': LocationPermissionState.deniedForever,
        'notDetermined': LocationPermissionState.notDetermined,
        'denied': LocationPermissionState.denied,
        // Anything unrecognised is treated as a plain denial, never as a grant.
        'somethingElse': LocationPermissionState.denied,
      };

      for (final MapEntry<String, LocationPermissionState> entry
          in expected.entries) {
        nativePermission = entry.key;
        expect(await subject.checkPermission(), entry.value,
            reason: 'wire value ${entry.key}');
      }
    });

    test('a fix map decodes into a platform-free LocationFix', () async {
      final subject = provider();
      final received = <LocationFix>[];
      final subscription = subject.fixes.listen(received.add);
      await pumpEventQueue();

      fixesHandler.sink!.success(<String, Object?>{
        'latitude': 51.3330,
        'longitude': 6.5600,
        'timestampMs': 1764500000000,
        'accuracyMeters': 7.5,
        'altitudeMeters': 41.0,
        'speedMetersPerSecond': 4.2,
        'headingDegrees': 128.0,
        'isMocked': true,
      });
      await pumpEventQueue();

      final fix = received.single;
      expect(fix.latitude, 51.3330);
      expect(fix.longitude, 6.5600);
      expect(fix.accuracyMeters, 7.5);
      expect(fix.altitudeMeters, 41.0);
      expect(fix.speedMetersPerSecond, 4.2);
      expect(fix.headingDegrees, 128.0);
      expect(fix.isMocked, isTrue);
      expect(fix.timestamp.millisecondsSinceEpoch, 1764500000000);

      await subscription.cancel();
    });

    test('a fix map without the optional fields still decodes', () async {
      final subject = provider();
      final received = <LocationFix>[];
      final subscription = subject.fixes.listen(received.add);
      await pumpEventQueue();

      fixesHandler.sink!.success(<String, Object?>{
        'latitude': 51.33,
        'longitude': 6.56,
        'timestampMs': 1764500000000,
        'accuracyMeters': 12.0,
      });
      await pumpEventQueue();

      final fix = received.single;
      expect(fix.altitudeMeters, isNull);
      expect(fix.speedMetersPerSecond, isNull);
      expect(fix.headingDegrees, isNull);
      expect(fix.isMocked, isFalse);

      await subscription.cancel();
    });

    test('session state replays the current state to a late listener', () async {
      final subject = provider();
      final states = <BackgroundSessionState>[];
      final subscription = subject.sessionState.listen(states.add);
      await pumpEventQueue();

      // Replayed as inactive before any native event arrives.
      expect(states.last, BackgroundSessionState.inactive);

      sessionHandler.sink!.success(<String, Object?>{'sessionState': 'active'});
      await pumpEventQueue();
      expect(states.last, BackgroundSessionState.active);

      sessionHandler.sink!.success(
          <String, Object?>{'sessionState': 'suspended'});
      await pumpEventQueue();
      expect(states.last, BackgroundSessionState.suspended);

      await subscription.cancel();
    });

    test('diagnostics decode without exposing any coordinate', () async {
      nativeDiagnostics = <String, Object?>{
        'sessionActive': true,
        'sessionState': 'active',
        'permission': 'always',
        'serviceEnabled': true,
        'fixCount': 17,
        'approximateOnly': true,
        'lastFixAtMs': 1764500000000,
        'lastError': 'Location temporarily unavailable (GPS signal lost).',
      };

      final subject = provider();
      final diagnostics = await subject.diagnostics();

      expect(diagnostics.provider, 'native');
      expect(diagnostics.sessionActive, isTrue);
      expect(diagnostics.sessionState, BackgroundSessionState.active);
      expect(diagnostics.permission, LocationPermissionState.always);
      expect(diagnostics.serviceEnabled, isTrue);
      expect(diagnostics.fixCount, 17);
      expect(diagnostics.approximateOnly, isTrue);
      expect(diagnostics.lastError, contains('GPS signal lost'));
      // The timestamp is the only time information; no latitude/longitude exist.
      expect(
        diagnostics.lastFixAt!.millisecondsSinceEpoch,
        1764500000000,
      );
    });
  });

  group('NativeLocationProvider — missing native bridge', () {
    test('raises an actionable error instead of failing silently', () async {
      const MethodChannel missing = MethodChannel('test/rider_guard/absent');
      final subject = NativeLocationProvider(
        methodChannel: missing,
        fixesChannel: fixesChannel,
        sessionChannel: sessionChannel,
      );

      await expectLater(
        subject.isServiceEnabled(),
        throwsA(isA<LocationProviderException>()),
      );
    });
  });
}
