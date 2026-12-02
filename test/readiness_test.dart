import 'package:flutter_test/flutter_test.dart';
import 'package:krefeld_rider_guard/geometry/geometry_loader.dart';
import 'package:krefeld_rider_guard/services/location/location_provider.dart';
import 'package:krefeld_rider_guard/services/monitoring_controller.dart';

void main() {
  group('MonitoringController — permission transition mapping', () {
    test('no permission is blocked', () {
      final item = MonitoringController.locationPermissionItem(
        LocationPermissionState.denied,
      );
      expect(item.status, ReadinessStatus.blocked);
    });

    test('permanently denied is blocked', () {
      final item = MonitoringController.locationPermissionItem(
        LocationPermissionState.deniedForever,
      );
      expect(item.status, ReadinessStatus.blocked);
    });

    test('while-in-use is ready for location but warns about background', () {
      final foreground = MonitoringController.locationPermissionItem(
        LocationPermissionState.whileInUse,
      );
      final background = MonitoringController.backgroundPermissionItem(
        LocationPermissionState.whileInUse,
      );
      expect(foreground.status, ReadinessStatus.ready);
      expect(background.status, ReadinessStatus.warning);
    });

    test('always grants both location and background', () {
      expect(
        MonitoringController.locationPermissionItem(
          LocationPermissionState.always,
        ).status,
        ReadinessStatus.ready,
      );
      expect(
        MonitoringController.backgroundPermissionItem(
          LocationPermissionState.always,
        ).status,
        ReadinessStatus.ready,
      );
    });

    test('approximate-only location warns, precise does not (PRD §12.3)', () {
      expect(
        MonitoringController.precisionItem(true).status,
        ReadinessStatus.warning,
      );
      expect(
        MonitoringController.precisionItem(false).status,
        ReadinessStatus.ready,
      );
    });
  });

  group('MonitoringController — other readiness mappings', () {
    test('GPS service on/off maps to ready/blocked', () {
      expect(MonitoringController.gpsItem(true).status, ReadinessStatus.ready);
      expect(MonitoringController.gpsItem(false).status, ReadinessStatus.blocked);
    });

    test('notifications on/off maps to ready/warning', () {
      expect(
        MonitoringController.notificationItem(true).status,
        ReadinessStatus.ready,
      );
      expect(
        MonitoringController.notificationItem(false).status,
        ReadinessStatus.warning,
      );
    });

    test('unverified geometry always blocks alerts', () {
      expect(
        MonitoringController.geometryItem(GeometryDataset.empty).status,
        ReadinessStatus.blocked,
      );
    });

    test('monitoring staleness maps to warning', () {
      expect(
        MonitoringController.monitoringItem(stale: false).status,
        ReadinessStatus.ready,
      );
      expect(
        MonitoringController.monitoringItem(stale: true).status,
        ReadinessStatus.warning,
      );
    });
  });
}
