import 'dart:math' as math;

/// How a metre measurement was produced.
///
/// The alert engine must never label a straight-line proximity as a route
/// distance (ADR-001, PRD §5.7). Carrying the method with every result is what
/// makes that mistake detectable in tests and in the UI.
enum MeasurementMethod {
  /// Great-circle distance on the WGS 84 mean sphere (point to point).
  geodesicHaversine,

  /// Local tangent-plane (equirectangular) projection about the fix latitude,
  /// used for point-to-segment distance. Accurate to well under 1 m at
  /// Krefeld-scale distances.
  projectedLocalTangentPlane,
}

extension MeasurementMethodLabel on MeasurementMethod {
  String get label => switch (this) {
        MeasurementMethod.geodesicHaversine => 'geodesic_haversine',
        MeasurementMethod.projectedLocalTangentPlane =>
          'projected_local_tangent_plane',
      };
}

/// Deterministic WGS 84 metric maths.
///
/// Pure Dart, no platform imports, so it runs headlessly in the test VM
/// (PRD §8.1). Implements the ADR-001 option: geodesic haversine for
/// point-to-point plus a local equirectangular projection for
/// point-to-segment distance. No projection library is required.
class Geodesy {
  const Geodesy._();

  /// IUGG mean Earth radius, metres.
  static const double earthMeanRadiusMeters = 6371008.8;

  /// Metres per degree of latitude (mean sphere). Used for bounding-box
  /// expansion only; never for feature distances.
  static const double metresPerDegreeLatitude = 111320.0;

  /// Great-circle distance between two WGS 84 points, in metres.
  static double haversineMeters(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    const r = earthMeanRadiusMeters;
    final dLat = (lat2 - lat1) * math.pi / 180;
    final dLon = (lon2 - lon1) * math.pi / 180;
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1 * math.pi / 180) *
            math.cos(lat2 * math.pi / 180) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);
    return 2 * r * math.asin(math.min(1, math.sqrt(a)));
  }

  /// Shortest distance from a fix to the segment (lat1,lon1)→(lat2,lon2), in
  /// metres, clamped to the endpoints.
  ///
  /// Projects the fix and both endpoints into a local tangent plane about the
  /// fix latitude, so a point beyond an endpoint measures to that endpoint and
  /// never to the infinite line (PRD §5.7: nearest segment, not nearest line).
  static double pointToSegmentMeters(
    double lat,
    double lon,
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    const r = earthMeanRadiusMeters;
    final cosLat = math.cos(lat * math.pi / 180);
    double x(double lo) => (lo - lon) * math.pi / 180 * r * cosLat;
    double y(double la) => (la - lat) * math.pi / 180 * r;
    final ax = x(lon1), ay = y(lat1);
    final bx = x(lon2), by = y(lat2);
    final dx = bx - ax, dy = by - ay;
    final denom = dx * dx + dy * dy;
    final t = denom == 0 ? 0.0 : -(ax * dx + ay * dy) / denom;
    final u = t.clamp(0.0, 1.0);
    final px = ax + u * dx, py = ay + u * dy;
    return math.sqrt(px * px + py * py);
  }

  /// Projects a point into a local east/north plane (metres) about an origin.
  static (double east, double north) projectMeters(
    double lat,
    double lon,
    double originLat,
    double originLon,
  ) {
    const r = earthMeanRadiusMeters;
    final east = (lon - originLon) *
        math.pi /
        180 *
        r *
        math.cos(originLat * math.pi / 180);
    final north = (lat - originLat) * math.pi / 180 * r;
    return (east, north);
  }

  /// Inverse of [projectMeters]. Round-trips within floating-point tolerance
  /// for Krefeld-scale offsets (ADR-001 verification).
  static (double lat, double lon) unprojectMeters(
    double east,
    double north,
    double originLat,
    double originLon,
  ) {
    const r = earthMeanRadiusMeters;
    final lat = originLat + (north / r) * (180 / math.pi);
    final cosLat = math.cos(originLat * math.pi / 180);
    final lon = cosLat.abs() < 1e-12
        ? originLon
        : originLon + (east / (r * cosLat)) * (180 / math.pi);
    return (lat, lon);
  }
}
