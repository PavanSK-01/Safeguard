import 'package:flutter_test/flutter_test.dart';
import 'package:krefeld_rider_guard/domain/geodesy.dart';

/// Known-point fixtures. All expectations derive from the WGS 84 mean sphere
/// (R = 6371008.8 m); none is labelled as a Krefeld measurement.
void main() {
  group('Geodesy.haversineMeters', () {
    test('identical points are zero metres apart', () {
      expect(Geodesy.haversineMeters(51.33, 6.56, 51.33, 6.56), 0);
    });

    test('0.001 deg of latitude is about 111.2 m', () {
      final d = Geodesy.haversineMeters(51.330, 6.56, 51.331, 6.56);
      expect(d, closeTo(111.2, 1.0));
    });

    test('0.001 deg of longitude at 51.33 deg is about 69.6 m', () {
      final d = Geodesy.haversineMeters(51.33, 6.560, 51.33, 6.561);
      expect(d, closeTo(69.6, 1.0));
    });

    test('is symmetric', () {
      final a = Geodesy.haversineMeters(51.33, 6.56, 51.34, 6.58);
      final b = Geodesy.haversineMeters(51.34, 6.58, 51.33, 6.56);
      expect(a, closeTo(b, 1e-9));
    });
  });

  group('Geodesy.pointToSegmentMeters', () {
    // An east-west segment at latitude 51.33 from lon 6.560 to 6.570.
    const lat1 = 51.33, lon1 = 6.560, lat2 = 51.33, lon2 = 6.570;

    test('a point on the segment is zero metres away', () {
      expect(
        Geodesy.pointToSegmentMeters(51.33, 6.565, lat1, lon1, lat2, lon2),
        lessThan(1e-6),
      );
    });

    test('a point beside the segment measures to the nearest segment point',
        () {
      // 0.001 deg north of the segment midpoint.
      final toSegment =
          Geodesy.pointToSegmentMeters(51.331, 6.565, lat1, lon1, lat2, lon2);
      expect(toSegment, closeTo(111.2, 1.0));

      // The nearest-vertex distance would be far larger, proving the engine
      // measures to the segment and not to a vertex (PRD §5.7).
      final toVertex =
          Geodesy.haversineMeters(51.331, 6.565, lat1, lon1);
      expect(toVertex, greaterThan(300));
      expect(toSegment, lessThan(toVertex / 2));
    });

    test('a point beyond an endpoint clamps to that endpoint', () {
      // 0.005 deg east of the segment end; collinear with the infinite line, so
      // an unclamped projection would wrongly report ~0 m.
      final d =
          Geodesy.pointToSegmentMeters(51.33, 6.575, lat1, lon1, lat2, lon2);
      final toEndpoint = Geodesy.haversineMeters(51.33, 6.575, lat2, lon2);
      expect(d, closeTo(toEndpoint, 1e-6));
      expect(d, greaterThan(300));
    });

    test('a zero-length segment behaves as a point', () {
      final d = Geodesy.pointToSegmentMeters(51.331, 6.565, 51.33, 6.565, 51.33, 6.565);
      expect(d, closeTo(Geodesy.haversineMeters(51.331, 6.565, 51.33, 6.565), 1e-6));
    });
  });

  group('Geodesy project/unproject', () {
    test('round-trips within floating-point tolerance', () {
      const originLat = 51.33, originLon = 6.56;
      const lat = 51.34, lon = 6.58;
      final (east, north) = Geodesy.projectMeters(lat, lon, originLat, originLon);
      final (lat2, lon2) = Geodesy.unprojectMeters(east, north, originLat, originLon);
      expect(lat2, closeTo(lat, 1e-9));
      expect(lon2, closeTo(lon, 1e-9));
    });

    test('the origin projects to the origin', () {
      final (east, north) = Geodesy.projectMeters(51.33, 6.56, 51.33, 6.56);
      expect(east, closeTo(0, 1e-9));
      expect(north, closeTo(0, 1e-9));
    });

    test('north is positive to the north and east to the east', () {
      final (east, north) = Geodesy.projectMeters(51.34, 6.57, 51.33, 6.56);
      expect(north, greaterThan(0));
      expect(east, greaterThan(0));
    });
  });

  group('MeasurementMethod', () {
    test('has stable wire labels', () {
      expect(
        MeasurementMethod.geodesicHaversine.label,
        'geodesic_haversine',
      );
      expect(
        MeasurementMethod.projectedLocalTangentPlane.label,
        'projected_local_tangent_plane',
      );
    });
  });
}
