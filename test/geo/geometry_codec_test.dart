import 'package:flutter_test/flutter_test.dart';
import 'package:krefeld_rider_guard/domain/geometry.dart';
import 'package:krefeld_rider_guard/domain/geometry_codec.dart';

void main() {
  group('GeometryCodec.decode — supported types', () {
    test('Point', () {
      final g = GeometryCodec.decode(const {
        'type': 'Point',
        'coordinates': [6.56, 51.33],
      });
      expect(g, isA<GeoPoint>());
      expect((g as GeoPoint).position.longitude, 6.56);
      expect(g.position.latitude, 51.33);
    });

    test('LineString', () {
      final g = GeometryCodec.decode(const {
        'type': 'LineString',
        'coordinates': [
          [6.56, 51.33],
          [6.57, 51.34],
        ],
      });
      expect((g as LineString).points.length, 2);
    });

    test('MultiLineString', () {
      final g = GeometryCodec.decode(const {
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
      });
      expect((g as MultiLineString).parts.length, 2);
    });

    test('Polygon with a hole keeps both rings', () {
      final g = GeometryCodec.decode(const {
        'type': 'Polygon',
        'coordinates': [
          [
            [6.56, 51.33],
            [6.58, 51.33],
            [6.58, 51.35],
            [6.56, 51.33],
          ],
          [
            [6.565, 51.335],
            [6.575, 51.335],
            [6.565, 51.345],
            [6.565, 51.335],
          ],
        ],
      });
      final poly = g as Polygon;
      expect(poly.rings.length, 2);
      expect(poly.holes.length, 1);
    });

    test('MultiPolygon', () {
      final g = GeometryCodec.decode(const {
        'type': 'MultiPolygon',
        'coordinates': [
          [
            [
              [6.56, 51.33],
              [6.58, 51.33],
              [6.58, 51.35],
              [6.56, 51.33],
            ],
          ],
        ],
      });
      expect((g as MultiPolygon).polygons.length, 1);
    });
  });

  group('GeometryCodec.decode — rejections', () {
    test('GeometryCollection is rejected', () {
      expect(
        () => GeometryCodec.decode(const {
          'type': 'GeometryCollection',
          'geometries': <Object>[],
        }),
        throwsA(isA<GeometryDecodeException>()),
      );
    });

    test('an unsupported type is rejected', () {
      expect(
        () => GeometryCodec.decode(const {
          'type': 'CircularString',
          'coordinates': [6.56, 51.33],
        }),
        throwsA(isA<GeometryDecodeException>()),
      );
    });

    test('an unclosed ring is rejected', () {
      expect(
        () => GeometryCodec.decode(const {
          'type': 'Polygon',
          'coordinates': [
            [
              [6.56, 51.33],
              [6.58, 51.33],
              [6.58, 51.35],
              [6.57, 51.34],
            ],
          ],
        }),
        throwsA(isA<GeometryDecodeException>()),
      );
    });

    test('a ring with fewer than four positions is rejected', () {
      expect(
        () => GeometryCodec.decode(const {
          'type': 'Polygon',
          'coordinates': [
            [
              [6.56, 51.33],
              [6.58, 51.33],
              [6.56, 51.33],
            ],
          ],
        }),
        throwsA(isA<GeometryDecodeException>()),
      );
    });

    test('out-of-range coordinates are rejected', () {
      expect(
        () => GeometryCodec.decode(const {
          'type': 'Point',
          'coordinates': [200.0, 51.33],
        }),
        throwsA(isA<GeometryDecodeException>()),
      );
    });

    test('a non-numeric coordinate is rejected', () {
      expect(
        () => GeometryCodec.decode(const {
          'type': 'Point',
          'coordinates': ['x', 51.33],
        }),
        throwsA(isA<GeometryDecodeException>()),
      );
    });

    test('a line with a single position is rejected', () {
      expect(
        () => GeometryCodec.decode(const {
          'type': 'LineString',
          'coordinates': [
            [6.56, 51.33],
          ],
        }),
        throwsA(isA<GeometryDecodeException>()),
      );
    });
  });

  group('GeometryCodec.encode — round trip', () {
    test('decode → encode → decode is stable', () {
      const source = {
        'type': 'MultiPolygon',
        'coordinates': [
          [
            [
              [6.56, 51.33],
              [6.58, 51.33],
              [6.58, 51.35],
              [6.56, 51.33],
            ],
          ],
        ],
      };
      final decoded = GeometryCodec.decode(source);
      final encoded = GeometryCodec.encode(decoded);
      final again = GeometryCodec.decode(encoded);
      expect(again.typeName, decoded.typeName);
      expect(again.bounds.minLongitude, decoded.bounds.minLongitude);
      expect(again.bounds.maxLatitude, decoded.bounds.maxLatitude);
    });
  });
}
