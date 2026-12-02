import 'package:flutter_test/flutter_test.dart';
import 'package:krefeld_rider_guard/domain/coordinates.dart';
import 'package:krefeld_rider_guard/domain/geometry.dart';
import 'package:krefeld_rider_guard/domain/spatial_index.dart';

/// A named feature the index operates on.
class _Feature {
  _Feature(this.id, this.geometry);
  final String id;
  final Geometry geometry;
}

SpatialIndex<_Feature> _indexOf(List<_Feature> features) => SpatialIndex<_Feature>(
      items: features,
      boundsOf: (f) => f.geometry.bounds,
    );

/// Brute-force reference: every feature whose bounding box intersects the
/// query envelope. This is the necessary condition for a true match; the index
/// must never omit any of these (PRD §5.8, ADR-002).
List<_Feature> _bruteForce(List<_Feature> features, BoundingBox envelope) =>
    features.where((f) => f.geometry.bounds.intersects(envelope)).toList();

BoundingBox _envelope(double lat, double lon, double radiusMeters) =>
    BoundingBox(
      minLongitude: lon,
      minLatitude: lat,
      maxLongitude: lon,
      maxLatitude: lat,
    ).expandedMeters(radiusMeters);

void main() {
  // A 20 x 20 grid of point features around Krefeld's latitude.
  List<_Feature> grid() => <_Feature>[
        for (var i = 0; i < 20; i++)
          for (var j = 0; j < 20; j++)
            _Feature(
              'p_${i}_$j',
              GeoPoint(GeoPosition(6.50 + i * 0.004, 51.27 + j * 0.004)),
            ),
      ];

  group('SpatialIndex — brute-force equivalence', () {
    final features = grid();
    final index = _indexOf(features);

    test('the index has every feature', () {
      expect(index.itemCount, features.length);
      expect(index.cellCount, greaterThan(0));
    });

    test('never omits a feature inside the search envelope', () {
      const radii = <double>[50, 200, 500, 1000];
      for (var i = 0; i < 20; i++) {
        for (var j = 0; j < 20; j++) {
          final lat = 51.27 + i * 0.004;
          final lon = 6.50 + j * 0.004;
          for (final radius in radii) {
            final envelope = _envelope(lat, lon, radius);
            final expected = _bruteForce(features, envelope).map((f) => f.id).toSet();
            final actual =
                index.queryRadiusMeters(lat, lon, radius).map((f) => f.id).toSet();
            expect(
              actual.containsAll(expected),
              isTrue,
              reason: 'index dropped candidates at ($lat, $lon) r=$radius',
            );
          }
        }
      }
    });

    test('exact filtering after the index equals brute force', () {
      const lat = 51.31, lon = 6.54;
      const radius = 600.0;
      final envelope = _envelope(lat, lon, radius);
      final expected = _bruteForce(features, envelope).map((f) => f.id).toSet();
      final filtered = index
          .queryRadiusMeters(lat, lon, radius)
          .where((f) => f.geometry.bounds.intersects(envelope))
          .map((f) => f.id)
          .toSet();
      expect(filtered, expected);
    });

    test('returns candidates without duplicates and covering all true matches',
        () {
      final candidates = index.queryRadiusMeters(51.31, 6.54, 600);
      final ids = candidates.map((f) => f.id).toList();
      expect(ids.toSet().length, ids.length, reason: 'no duplicates');
      final envelope = _envelope(51.31, 6.54, 600);
      final expected = _bruteForce(features, envelope).map((f) => f.id).toSet();
      expect(ids.toSet().containsAll(expected), isTrue);
    });
  });

  group('SpatialIndex — tricky geometry', () {
    test('a feature crossing a cell boundary is found from either side', () {
      // Default cell size is 0.005 deg; this segment spans 6.5595 → 6.5605,
      // crossing the 6.56 cell edge.
      final feature = _Feature(
        'straddler',
        const LineString(<GeoPosition>[
          GeoPosition(6.5595, 51.33),
          GeoPosition(6.5605, 51.33),
        ]),
      );
      final index = _indexOf(<_Feature>[feature]);
      final west = index.query(BoundingBox.of(const [GeoPosition(6.5590, 51.33)]));
      final east = index.query(BoundingBox.of(const [GeoPosition(6.5610, 51.33)]));
      expect(west.map((f) => f.id), contains('straddler'));
      expect(east.map((f) => f.id), contains('straddler'));
    });

    test('a multipart feature is indexed across its whole extent', () {
      final feature = _Feature(
        'multipart',
        const MultiPolygon(<Polygon>[
          Polygon(<List<GeoPosition>>[
            <GeoPosition>[
              GeoPosition(6.50, 51.30),
              GeoPosition(6.51, 51.30),
              GeoPosition(6.51, 51.31),
              GeoPosition(6.50, 51.30),
            ],
          ]),
          Polygon(<List<GeoPosition>>[
            <GeoPosition>[
              GeoPosition(6.60, 51.40),
              GeoPosition(6.61, 51.40),
              GeoPosition(6.61, 51.41),
              GeoPosition(6.60, 51.40),
            ],
          ]),
        ]),
      );
      final index = _indexOf(<_Feature>[feature]);
      final nearFirst =
          index.queryRadiusMeters(51.305, 6.505, 100).map((f) => f.id);
      final nearSecond =
          index.queryRadiusMeters(51.405, 6.605, 100).map((f) => f.id);
      expect(nearFirst, contains('multipart'));
      expect(nearSecond, contains('multipart'));
    });

    test('an empty index returns nothing', () {
      final index = _indexOf(const <_Feature>[]);
      expect(index.queryRadiusMeters(51.33, 6.56, 500), isEmpty);
    });
  });
}
