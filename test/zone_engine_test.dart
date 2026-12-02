import 'package:flutter_test/flutter_test.dart';
import 'package:krefeld_rider_guard/domain/geometry.dart';
import 'package:krefeld_rider_guard/models/zone.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

/// A UTC instant for the given Europe/Berlin civil wall clock, so the tests
/// assert the real region timezone rather than the runner's local timezone.
DateTime berlin(int year, int month, int day, [int hour = 0, int minute = 0]) =>
    tz.TZDateTime(tz.getLocation('Europe/Berlin'), year, month, day, hour, minute)
        .toUtc();

void main() {
  setUpAll(tz_data.initializeTimeZones);

  group('Zone.fromFeature — GeoJSON parsing', () {
    test('LineString produces one line of two points', () {
      final z = Zone.fromFeature({
        'properties': {'id': 'a', 'name': 'A', 'type': 'restricted'},
        'geometry': {
          'type': 'LineString',
          'coordinates': [
            [6.56, 51.33],
            [6.57, 51.34],
          ],
        },
      });
      expect(z.id, 'a');
      expect(z.type, 'restricted');
      expect(z.geometryType, 'LineString');
      final line = z.geometry as LineString;
      expect(line.points.length, 2);
      expect(line.points[0].longitude, 6.56); // longitude first
      expect(line.points[0].latitude, 51.33); // latitude second
    });

    test('MultiLineString keeps every part', () {
      final z = Zone.fromFeature({
        'properties': {'id': 'b'},
        'geometry': {
          'type': 'MultiLineString',
          'coordinates': [
            [
              [6.56, 51.33],
              [6.57, 51.33],
            ],
            [
              [6.58, 51.33],
              [6.59, 51.33],
            ],
          ],
        },
      });
      expect((z.geometry as MultiLineString).parts.length, 2);
    });

    test('Polygon keeps the exterior ring and is closed', () {
      final z = Zone.fromFeature({
        'properties': {'id': 'c'},
        'geometry': {
          'type': 'Polygon',
          'coordinates': [
            [
              [6.56, 51.33],
              [6.57, 51.33],
              [6.57, 51.34],
              [6.56, 51.33],
            ],
          ],
        },
      });
      expect(z.geometryType, 'Polygon');
      final poly = z.geometry as Polygon;
      expect(poly.rings.length, 1);
      expect(poly.exterior.length, 4);
    });

    test('MultiPolygon keeps every polygon', () {
      final z = Zone.fromFeature({
        'properties': {'id': 'd'},
        'geometry': {
          'type': 'MultiPolygon',
          'coordinates': [
            [
              [
                [6.56, 51.33],
                [6.57, 51.33],
                [6.57, 51.34],
                [6.56, 51.33],
              ],
            ],
            [
              [
                [6.58, 51.33],
                [6.59, 51.33],
                [6.59, 51.34],
                [6.58, 51.33],
              ],
            ],
          ],
        },
      });
      expect((z.geometry as MultiPolygon).polygons.length, 2);
    });

    test('missing type defaults to restricted, missing name is labelled', () {
      final z = Zone.fromFeature({
        'properties': {},
        'geometry': {
          'type': 'LineString',
          'coordinates': [
            [6.56, 51.33],
            [6.57, 51.33],
          ],
        },
      });
      expect(z.type, 'restricted');
      expect(z.name, 'Unnamed zone');
    });
  });

  group('ZoneEngine.distanceToZoneMeters — geofence math', () {
    Zone line(String id) => Zone.fromFeature({
      'properties': {'id': id, 'name': id, 'type': 'restricted'},
      'geometry': {
        'type': 'LineString',
        'coordinates': [
          [6.56, 51.33],
          [6.57, 51.33],
        ],
      },
    });

    Zone polygon(String id) => Zone.fromFeature({
      'properties': {'id': id, 'name': id, 'type': 'restricted'},
      'geometry': {
        'type': 'Polygon',
        'coordinates': [
          [
            [6.56, 51.33],
            [6.57, 51.33],
            [6.57, 51.34],
            [6.56, 51.34],
            [6.56, 51.33],
          ],
        ],
      },
    });

    test('point on the line is zero metres away', () {
      expect(ZoneEngine.distanceToZoneMeters(51.33, 6.565, line('l')), lessThan(0.5));
    });

    test('point ~0.001 deg north is ~111 m away', () {
      final d = ZoneEngine.distanceToZoneMeters(51.331, 6.565, line('l'));
      expect(d, greaterThan(105));
      expect(d, lessThan(118));
    });

    test('point inside a polygon is zero metres away', () {
      expect(ZoneEngine.distanceToZoneMeters(51.335, 6.565, polygon('p')), 0);
    });

    test('point outside a polygon measures to the nearest edge', () {
      final d = ZoneEngine.distanceToZoneMeters(51.329, 6.565, polygon('p'));
      expect(d, greaterThan(100));
      expect(d, lessThan(120));
    });
  });

  group('ZoneEngine.cyclingPermitted — Krefeld time windows', () {
    // 2026-11-30 is a Monday, 2026-12-03 is a Thursday.
    test('reference weekdays are correct', () {
      expect(DateTime(2026, 11, 30).weekday, DateTime.monday);
      expect(DateTime(2026, 12, 3).weekday, DateTime.thursday);
    });

    test('ordinary day: permitted before 09:00', () {
      expect(ZoneEngine.cyclingPermitted(berlin(2026, 11, 30, 8, 59)), isTrue);
    });

    test('ordinary day: restricted from 09:00', () {
      expect(ZoneEngine.cyclingPermitted(berlin(2026, 11, 30, 9)), isFalse);
    });

    test('ordinary day: restricted up to 18:59', () {
      expect(ZoneEngine.cyclingPermitted(berlin(2026, 11, 30, 18, 59)), isFalse);
    });

    test('ordinary day: permitted from 19:00', () {
      expect(ZoneEngine.cyclingPermitted(berlin(2026, 11, 30, 19)), isTrue);
    });

    test('Thursday: permitted after midnight (previous evening opening)', () {
      expect(ZoneEngine.cyclingPermitted(berlin(2026, 12, 3, 8)), isTrue);
    });

    test('Thursday: restricted between 09:00 and 21:00', () {
      expect(ZoneEngine.cyclingPermitted(berlin(2026, 12, 3, 20)), isFalse);
    });

    test('Thursday: permitted from 21:00', () {
      expect(ZoneEngine.cyclingPermitted(berlin(2026, 12, 3, 21)), isTrue);
    });

    test('Friday before 09:00 is still permitted (Thursday window carries over)', () {
      expect(ZoneEngine.cyclingPermitted(berlin(2026, 12, 4, 8)), isTrue);
    });

    test('nextOpening reflects the weekday rule', () {
      expect(ZoneEngine.nextOpening(berlin(2026, 11, 30, 12)), '19:00');
      expect(ZoneEngine.nextOpening(berlin(2026, 12, 3, 12)), '21:00');
    });
  });

  group('ZoneEngine.cyclingPermitted — every weekday of the schedule', () {
    // Week beginning Monday 2026-11-30 through Sunday 2026-12-06.
    final weekdayDates = <int, DateTime>{
      DateTime.monday: DateTime(2026, 11, 30),
      DateTime.tuesday: DateTime(2026, 12, 1),
      DateTime.wednesday: DateTime(2026, 12, 2),
      DateTime.thursday: DateTime(2026, 12, 3),
      DateTime.friday: DateTime(2026, 12, 4),
      DateTime.saturday: DateTime(2026, 12, 5),
      DateTime.sunday: DateTime(2026, 12, 6),
    };

    test('every weekday is permitted from midnight until 09:00', () {
      for (final entry in weekdayDates.entries) {
        final day = entry.value;
        expect(
          ZoneEngine.cyclingPermitted(berlin(day.year, day.month, day.day)),
          isTrue,
          reason: 'weekday ${entry.key} should be permitted at midnight',
        );
        expect(
          ZoneEngine.cyclingPermitted(berlin(day.year, day.month, day.day, 8, 59)),
          isTrue,
          reason: 'weekday ${entry.key} should be permitted at 08:59',
        );
      }
    });

    test('ordinary days open at 19:00 and are restricted 09:00–18:59', () {
      for (final entry in weekdayDates.entries) {
        if (entry.key == DateTime.thursday) continue;
        final day = entry.value;
        expect(
          ZoneEngine.cyclingPermitted(berlin(day.year, day.month, day.day, 9)),
          isFalse,
          reason: 'weekday ${entry.key} should be restricted from 09:00',
        );
        expect(
          ZoneEngine.cyclingPermitted(berlin(day.year, day.month, day.day, 18, 59)),
          isFalse,
          reason: 'weekday ${entry.key} should still be restricted at 18:59',
        );
        expect(
          ZoneEngine.cyclingPermitted(berlin(day.year, day.month, day.day, 19)),
          isTrue,
          reason: 'weekday ${entry.key} should be permitted from 19:00',
        );
      }
    });

    test('Thursday is the exception: restricted until 21:00', () {
      final thursday = weekdayDates[DateTime.thursday]!;
      expect(
        ZoneEngine.cyclingPermitted(
            berlin(thursday.year, thursday.month, thursday.day, 20, 59)),
        isFalse,
      );
      expect(
        ZoneEngine.cyclingPermitted(
            berlin(thursday.year, thursday.month, thursday.day, 21)),
        isTrue,
      );
    });
  });

  group('ZoneEngine.haversineMeters — geodesic distance', () {
    test('identical points are zero metres apart', () {
      expect(ZoneEngine.haversineMeters(51.33, 6.56, 51.33, 6.56), 0);
    });

    test('one thousandth of a degree of latitude is about 111 m', () {
      final d = ZoneEngine.haversineMeters(51.330, 6.56, 51.331, 6.56);
      expect(d, greaterThan(110));
      expect(d, lessThan(112));
    });

    test('one thousandth of a degree of longitude near Krefeld is ~70 m', () {
      final d = ZoneEngine.haversineMeters(51.33, 6.560, 51.33, 6.561);
      expect(d, greaterThan(65));
      expect(d, lessThan(75));
    });
  });
}
