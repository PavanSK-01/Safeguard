import 'package:flutter_test/flutter_test.dart';
import 'package:krefeld_rider_guard/domain/coordinates.dart';
import 'package:krefeld_rider_guard/domain/geodesy.dart';
import 'package:krefeld_rider_guard/domain/geometry.dart';

/// Synthetic fixtures with hand-checked distances. None is a Krefeld
/// measurement (PRD §17.2).
Polygon _square() => const Polygon(<List<GeoPosition>>[
      <GeoPosition>[
        GeoPosition(6.56, 51.33),
        GeoPosition(6.58, 51.33),
        GeoPosition(6.58, 51.35),
        GeoPosition(6.56, 51.35),
        GeoPosition(6.56, 51.33),
      ],
    ]);

/// The same square with a square hole in the middle.
Polygon _squareWithHole() => const Polygon(<List<GeoPosition>>[
      <GeoPosition>[
        GeoPosition(6.56, 51.33),
        GeoPosition(6.58, 51.33),
        GeoPosition(6.58, 51.35),
        GeoPosition(6.56, 51.35),
        GeoPosition(6.56, 51.33),
      ],
      <GeoPosition>[
        GeoPosition(6.565, 51.335),
        GeoPosition(6.575, 51.335),
        GeoPosition(6.575, 51.345),
        GeoPosition(6.565, 51.345),
        GeoPosition(6.565, 51.335),
      ],
    ]);

void main() {
  group('Polygon containment', () {
    test('a point inside the exterior is contained', () {
      final p = _square();
      expect(p.contains(const GeoPosition(6.57, 51.34)), isTrue);
      expect(p.proximity(const GeoPosition(6.57, 51.34)).distanceMeters, 0);
    });

    test('a point outside the exterior is not contained', () {
      final p = _square();
      expect(p.contains(const GeoPosition(6.60, 51.34)), isFalse);
    });

    test('a point just outside the edge is not contained but is close', () {
      final p = _square();
      final r = p.proximity(const GeoPosition(6.5801, 51.34));
      expect(r.inside, isFalse);
      expect(r.distanceMeters, lessThan(15)); // ~7 m east of the edge
      expect(r.distanceMeters, greaterThan(0));
    });

    test('a point on the edge has zero distance', () {
      final p = _square();
      expect(p.distanceToPointMeters(const GeoPosition(6.58, 51.34)),
          closeTo(0, 1e-6));
    });

    test('a point inside a hole is not contained and measures to the hole', () {
      final p = _squareWithHole();
      final inside = const GeoPosition(6.570, 51.340);
      expect(p.contains(inside), isFalse, reason: 'the hole is subtracted');
      final d = p.distanceToPointMeters(inside);
      expect(d, greaterThan(300));
      expect(d, lessThan(400));
    });

    test('a point in the ring between exterior and hole is contained', () {
      final p = _squareWithHole();
      expect(p.contains(const GeoPosition(6.562, 51.332)), isTrue);
    });

    test('a point on a hole boundary has zero distance', () {
      final p = _squareWithHole();
      expect(p.distanceToPointMeters(const GeoPosition(6.565, 51.340)), 0);
    });
  });

  group('MultiPolygon', () {
    test('contains a point in either part', () {
      final mp = MultiPolygon(<Polygon>[
        _square(),
        const Polygon(<List<GeoPosition>>[
          <GeoPosition>[
            GeoPosition(6.60, 51.30),
            GeoPosition(6.62, 51.30),
            GeoPosition(6.62, 51.32),
            GeoPosition(6.60, 51.32),
            GeoPosition(6.60, 51.30),
          ],
        ]),
      ]);
      expect(mp.contains(const GeoPosition(6.57, 51.34)), isTrue);
      expect(mp.contains(const GeoPosition(6.61, 51.31)), isTrue);
      expect(mp.contains(const GeoPosition(6.59, 51.34)), isFalse);
    });

    test('bounds span every part', () {
      final mp = MultiPolygon(<Polygon>[
        _square(),
        const Polygon(<List<GeoPosition>>[
          <GeoPosition>[
            GeoPosition(6.60, 51.30),
            GeoPosition(6.62, 51.30),
            GeoPosition(6.62, 51.32),
            GeoPosition(6.60, 51.32),
            GeoPosition(6.60, 51.30),
          ],
        ]),
      ]);
      expect(mp.bounds.minLongitude, 6.56);
      expect(mp.bounds.maxLongitude, 6.62);
      expect(mp.bounds.minLatitude, 51.30);
      expect(mp.bounds.maxLatitude, 51.35);
    });

    test('measures to the nearest part', () {
      final mp = MultiPolygon(<Polygon>[
        _square(),
        const Polygon(<List<GeoPosition>>[
          <GeoPosition>[
            GeoPosition(6.60, 51.30),
            GeoPosition(6.62, 51.30),
            GeoPosition(6.62, 51.32),
            GeoPosition(6.60, 51.32),
            GeoPosition(6.60, 51.30),
          ],
        ]),
      ]);
      final d = mp.distanceToPointMeters(const GeoPosition(6.605, 51.31));
      expect(d, 0, reason: 'inside the second part');
      final outside = mp.distanceToPointMeters(const GeoPosition(6.585, 51.31));
      expect(outside, greaterThan(0));
    });
  });

  group('LineString / MultiLineString', () {
    test('nearest segment beats nearest vertex', () {
      const line = LineString(<GeoPosition>[
        GeoPosition(6.560, 51.33),
        GeoPosition(6.570, 51.33),
      ]);
      final d = line.distanceToPointMeters(const GeoPosition(6.565, 51.331));
      expect(d, closeTo(111.2, 1.5));
    });

    test('a point on the line is zero metres away', () {
      const line = LineString(<GeoPosition>[
        GeoPosition(6.560, 51.33),
        GeoPosition(6.570, 51.33),
      ]);
      expect(line.distanceToPointMeters(const GeoPosition(6.565, 51.33)), lessThan(1e-6));
    });

    test('lines never contain a point', () {
      const line = LineString(<GeoPosition>[
        GeoPosition(6.560, 51.33),
        GeoPosition(6.570, 51.33),
      ]);
      expect(line.contains(const GeoPosition(6.565, 51.33)), isFalse);
    });

    test('MultiLineString measures to the closest part', () {
      const multi = MultiLineString(<LineString>[
        LineString(<GeoPosition>[
          GeoPosition(6.560, 51.33),
          GeoPosition(6.570, 51.33),
        ]),
        LineString(<GeoPosition>[
          GeoPosition(6.600, 51.33),
          GeoPosition(6.610, 51.33),
        ]),
      ]);
      final d = multi.distanceToPointMeters(const GeoPosition(6.605, 51.331));
      expect(d, closeTo(111.2, 1.5));
    });
  });

  group('GeoPoint', () {
    test('reports the geodesic distance and never contains', () {
      const p = GeoPoint(GeoPosition(6.56, 51.33));
      final r = p.proximity(const GeoPosition(6.561, 51.33));
      expect(r.inside, isFalse);
      expect(r.method, MeasurementMethod.geodesicHaversine);
      expect(r.distanceMeters, closeTo(69.6, 1.0));
    });
  });

  group('Geometry metadata', () {
    test('type names match GeoJSON', () {
      expect(const GeoPoint(GeoPosition(6.56, 51.33)).typeName, 'Point');
      expect(_square().typeName, 'Polygon');
    });

    test('holes are exposed separately from the exterior', () {
      final p = _squareWithHole();
      expect(p.exterior.length, 5);
      expect(p.holes.length, 1);
    });

    test('proximity carries the measurement method', () {
      expect(_square().proximity(const GeoPosition(6.57, 51.34)).method,
          MeasurementMethod.projectedLocalTangentPlane);
    });
  });

  group('BoundingBox', () {
    test('union and expansion grow the box', () {
      final a = BoundingBox.of(const [GeoPosition(6.56, 51.33)]);
      final b = BoundingBox.of(const [GeoPosition(6.58, 51.35)]);
      final u = a.union(b);
      expect(u.minLongitude, 6.56);
      expect(u.maxLatitude, 51.35);
      final expanded = u.expandedMeters(100);
      expect(expanded.minLongitude, lessThan(u.minLongitude));
      expect(expanded.maxLatitude, greaterThan(u.maxLatitude));
    });

    test('intersects detects overlap', () {
      const a = BoundingBox(
        minLongitude: 6.56,
        minLatitude: 51.33,
        maxLongitude: 6.58,
        maxLatitude: 51.35,
      );
      const b = BoundingBox(
        minLongitude: 6.57,
        minLatitude: 51.34,
        maxLongitude: 6.60,
        maxLatitude: 51.36,
      );
      const c = BoundingBox(
        minLongitude: 7.00,
        minLatitude: 52.00,
        maxLongitude: 7.10,
        maxLatitude: 52.10,
      );
      expect(a.intersects(b), isTrue);
      expect(a.intersects(c), isFalse);
    });

    test('an empty input is rejected', () {
      expect(() => BoundingBox.of(const <GeoPosition>[]), throwsArgumentError);
    });
  });
}
