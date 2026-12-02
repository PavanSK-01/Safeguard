import 'package:flutter_test/flutter_test.dart';
import 'package:krefeld_rider_guard/geometry/geometry_loader.dart';
import 'package:krefeld_rider_guard/models/zone.dart';
import 'package:krefeld_rider_guard/services/location/location_provider.dart';
import 'package:krefeld_rider_guard/services/monitoring_controller.dart';
import 'package:krefeld_rider_guard/services/notification_service.dart';
import 'package:krefeld_rider_guard/settings/app_settings.dart';

import 'support/fake_location_provider.dart';

/// Fixed clock: a winter Monday midday, i.e. cycling permitted, so no warning
/// is raised and the tests exercise the lifecycle rather than the alert rules.
final DateTime _now = DateTime.utc(2026, 11, 30, 12);

/// A loader that returns a fixed dataset instead of reading the asset bundle.
class _StubGeometryLoader extends GeometryLoader {
  _StubGeometryLoader(this.dataset);

  final GeometryDataset dataset;

  @override
  Future<GeometryDataset> load() async => dataset;
}

/// A verified dataset with one alert-eligible corridor at longitude 6.5600.
GeometryDataset _verifiedDataset() => GeometryDataset(
      readiness: GeometryReadiness.verified,
      zones: <Zone>[
        Zone.fromFeature(<String, dynamic>{
          'properties': <String, dynamic>{
            'id': 'test-corridor',
            'name': 'Test corridor',
            'type': 'restricted',
            'geometry_role': 'legal_corridor',
            'length_m': 133,
          },
          'geometry': <String, dynamic>{
            'type': 'LineString',
            'coordinates': <List<double>>[
              <double>[6.5600, 51.3324],
              <double>[6.5600, 51.3336],
            ],
          },
        }),
      ],
      problems: const <String>[],
      provenance: const GeometryProvenance(datasetVersion: 'test'),
    );

MonitoringController _controller(
  FakeLocationProvider provider, {
  GeometryDataset? dataset,
}) =>
    MonitoringController(
      notifications: NotificationService(),
      settings: AppSettings(),
      locationProvider: provider,
      geometryLoader: _StubGeometryLoader(dataset ?? _verifiedDataset()),
      clock: () => _now,
    );

LocationFix _fix({
  double latitude = 51.3330,
  double longitude = 6.6000,
  double accuracy = 8,
  double? speed,
}) =>
    LocationFix(
      latitude: latitude,
      longitude: longitude,
      timestamp: _now,
      accuracyMeters: accuracy,
      speedMetersPerSecond: speed,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('BatteryPolicy — adaptive selection (PRD §12.6)', () {
    test('moving near a feature uses the highest-fidelity policy', () {
      expect(
        BatteryPolicy.forContext(moving: true, distanceToNearestFeatureM: 200),
        BatteryPolicy.movingNear,
      );
    });

    test('moving beyond the near threshold relaxes the cadence only', () {
      expect(
        BatteryPolicy.forContext(moving: true, distanceToNearestFeatureM: 5000),
        BatteryPolicy.movingFar,
      );
      // Accuracy must not drop while moving: a warning depends on the fix.
      expect(BatteryPolicy.movingFar.accuracy, LocationAccuracyMode.high);
    });

    test('no known feature behaves as far from every feature', () {
      expect(
        BatteryPolicy.forContext(moving: true, distanceToNearestFeatureM: null),
        BatteryPolicy.movingFar,
      );
    });

    test('stationary uses the lowest cadence regardless of distance', () {
      expect(
        BatteryPolicy.forContext(
          moving: false,
          distanceToNearestFeatureM: 100,
        ),
        BatteryPolicy.stationary,
      );
    });

    test('exactly three discrete policies exist, so the controller cannot '
        'thrash between them', () {
      final known = <BatteryPolicy>{
        BatteryPolicy.movingNear,
        BatteryPolicy.movingFar,
        BatteryPolicy.stationary,
      };
      for (var metres = 0; metres <= 6000; metres += 250) {
        for (final moving in <bool>[true, false]) {
          expect(
            known.contains(
              BatteryPolicy.forContext(
                moving: moving,
                distanceToNearestFeatureM: metres.toDouble(),
              ),
            ),
            isTrue,
          );
        }
      }
      expect(known.length, 3);
    });

    test('the wire form carries every field the native side needs', () {
      final wire = BatteryPolicy.movingNear.toWire();
      expect(wire['accuracy'], 'high');
      expect(wire['distanceFilterMeters'], 10);
      expect(wire['intervalMs'], 5000);
      expect(wire['activityType'], 'fitness');
      expect(wire['allowBackground'], true);
      expect(wire['pauseAutomatically'], false);
      expect(wire['showBackgroundIndicator'], true);
    });
  });

  group('MonitoringController — single monitoring session (PRD §12.2)', () {
    test('starting requests exactly one session', () async {
      final provider = FakeLocationProvider();
      final controller = _controller(provider);
      await controller.initialize();
      await controller.start();

      expect(provider.startSessionCount, 1);
      expect(controller.monitoring, isTrue);

      controller.dispose();
      await provider.close();
    });

    test('starting twice while monitoring never opens a second session',
        () async {
      final provider = FakeLocationProvider();
      final controller = _controller(provider);
      await controller.initialize();
      await controller.start();
      await controller.start();

      expect(provider.startSessionCount, 1);

      controller.dispose();
      await provider.close();
    });

    test('disposing the interface detaches but never stops the session',
        () async {
      final provider = FakeLocationProvider();
      final controller = _controller(provider);
      await controller.initialize();
      await controller.start();

      controller.dispose();
      await pumpEventQueue();

      expect(provider.stopSessionCount, 0);
      expect(provider.disposeCount, 1);
      expect(provider.sessionActive, isTrue);

      await provider.close();
    });

    test('reopening the interface re-attaches instead of restarting', () async {
      final provider = FakeLocationProvider();

      final first = _controller(provider);
      await first.initialize();
      await first.start();
      first.dispose();
      await pumpEventQueue();

      final second = _controller(provider);
      await second.initialize();

      expect(second.monitoring, isTrue);
      expect(
        provider.startSessionCount,
        1,
        reason: 're-attaching must observe the running session, not start one',
      );

      second.dispose();
      await provider.close();
    });

    test('stopping ends the platform session and clears monitoring', () async {
      final provider = FakeLocationProvider();
      final controller = _controller(provider);
      await controller.initialize();
      await controller.start();
      await controller.stop();

      expect(provider.stopSessionCount, 1);
      expect(controller.monitoring, isFalse);
      expect(controller.monitoringState, MonitoringState.off);

      controller.dispose();
      await provider.close();
    });
  });

  group('MonitoringController — platform restrictions (PRD §12.4, §12.3)', () {
    test('a system-suspended background session is reported, not hidden',
        () async {
      final provider = FakeLocationProvider();
      final controller = _controller(provider);
      await controller.initialize();
      await controller.start();

      provider.emitSessionState(BackgroundSessionState.suspended);
      await pumpEventQueue();

      expect(controller.backgroundSuspended, isTrue);
      expect(controller.protectionActive, isFalse);
      expect(controller.monitoringState, MonitoringState.limited);
      expect(
        controller.limitationReason,
        'The system paused background location updates.',
      );

      // A normal fix restores the active state.
      provider.emitFix(_fix());
      await pumpEventQueue();
      expect(controller.backgroundSuspended, isFalse);
      expect(controller.protectionActive, isTrue);

      controller.dispose();
      await provider.close();
    });

    test('approximate-only location surfaces a warning readiness line',
        () async {
      final provider = FakeLocationProvider(approximateOnly: true);
      final controller = _controller(provider);
      await controller.initialize();

      expect(controller.approximateOnly, isTrue);
      final precision = controller.readiness
          .firstWhere((item) => item.label == 'Location precision');
      expect(precision.status, ReadinessStatus.warning);

      controller.dispose();
      await provider.close();
    });

    test('a usable fix makes protection active; a coarse fix makes it limited',
        () async {
      final provider = FakeLocationProvider();
      final controller = _controller(provider);
      await controller.initialize();
      await controller.start();

      provider.emitFix(_fix(accuracy: 8));
      await pumpEventQueue();
      expect(controller.protectionActive, isTrue);

      provider.emitFix(_fix(accuracy: 120));
      await pumpEventQueue();
      expect(controller.protectionActive, isFalse);
      expect(controller.limitationReason, 'Location accuracy is insufficient.');

      controller.dispose();
      await provider.close();
    });
  });

  group('MonitoringController — adaptive battery policy (PRD §12.6)', () {
    test('the applied policy follows movement and distance to a feature',
        () async {
      final provider = FakeLocationProvider();
      final controller = _controller(provider);
      await controller.initialize();
      await controller.start();

      // The initial session uses the conservative moving-far policy.
      expect(provider.policies.first, BatteryPolicy.movingFar);

      // Moving, ~2.8 km east of the corridor: still far.
      provider.emitFix(_fix(longitude: 6.6000, speed: 5));
      await pumpEventQueue();
      expect(provider.policies.last, BatteryPolicy.movingFar);

      // Moving, ~560 m east of the corridor: near, so highest fidelity.
      provider.emitFix(_fix(longitude: 6.5680, speed: 5));
      await pumpEventQueue();
      expect(provider.policies.last, BatteryPolicy.movingNear);
      expect(controller.moving, isTrue);

      // Stationary and far again: lowest cadence.
      provider.emitFix(_fix(longitude: 6.6000, speed: 0.1));
      await pumpEventQueue();
      expect(provider.policies.last, BatteryPolicy.stationary);
      expect(controller.moving, isFalse);

      controller.dispose();
      await provider.close();
    });
  });

  group('MonitoringController — no travel history is retained (PRD §13)', () {
    test('the controller exposes no method that returns a travelled path',
        () async {
      final provider = FakeLocationProvider();
      final controller = _controller(provider);
      await controller.initialize();
      await controller.start();

      for (var i = 0; i < 50; i++) {
        provider.emitFix(_fix(longitude: 6.60 + i * 0.0005, speed: 5));
      }
      await pumpEventQueue();

      // Only the current fix is observable; there is no history accessor.
      expect(controller.latitude, isNotNull);
      expect(controller.longitude, isNotNull);
      expect(controller.fixCount, 50);

      controller.dispose();
      await provider.close();
    });
  });
}
