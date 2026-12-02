import 'coordinates.dart';
import 'geodesy.dart';

/// A metre distance from a fix to a feature, with the method used.
///
/// [distanceMeters] is zero when [inside] is true. The caller must surface
/// [method] so a proximity is never presented as a route distance.
class ProximityResult {
  const ProximityResult({
    required this.distanceMeters,
    required this.inside,
    required this.method,
  });

  final double distanceMeters;
  final bool inside;
  final MeasurementMethod method;
}

/// A hybrid geometry: points, lines, polygons and their multi-part forms.
///
/// Implements the RFC 7946 geometry types the PRD requires (PRD §5.4):
/// `Point`, `LineString`, `MultiLineString`, `Polygon` (with holes) and
/// `MultiPolygon`. `GeometryCollection` is deliberately absent — the codec
/// rejects it until it is explicitly implemented and tested.
sealed class Geometry {
  const Geometry();

  /// GeoJSON `type` name.
  String get typeName;

  /// Tight bounding box of every coordinate in the geometry.
  BoundingBox get bounds;

  /// Proximity of a fix to this feature.
  ///
  /// For areas, [ProximityResult.inside] is true and the distance is zero when
  /// the fix is inside the exterior ring and outside every hole. Otherwise the
  /// distance is the shortest distance to the feature boundary, measured to the
  /// nearest segment (never the nearest vertex).
  ProximityResult proximity(GeoPosition point);

  /// Whether the fix lies inside this feature. Only areas can contain a point.
  bool contains(GeoPosition point) => proximity(point).inside;

  /// Distance in metres to the feature (zero when inside).
  double distanceToPointMeters(GeoPosition point) => proximity(point).distanceMeters;
}

/// A single surveyed anchor, entrance or reference point.
class GeoPoint extends Geometry {
  const GeoPoint(this.position);

  final GeoPosition position;

  @override
  String get typeName => 'Point';

  @override
  BoundingBox get bounds => BoundingBox(
        minLongitude: position.longitude,
        minLatitude: position.latitude,
        maxLongitude: position.longitude,
        maxLatitude: position.latitude,
      );

  @override
  ProximityResult proximity(GeoPosition point) => ProximityResult(
        distanceMeters: Geodesy.haversineMeters(
          point.latitude,
          point.longitude,
          position.latitude,
          position.longitude,
        ),
        inside: false,
        method: MeasurementMethod.geodesicHaversine,
      );
}

/// An ordered sequence of at least two positions.
class LineString extends Geometry {
  const LineString(this.points);

  final List<GeoPosition> points;

  @override
  String get typeName => 'LineString';

  @override
  BoundingBox get bounds => BoundingBox.of(points);

  @override
  ProximityResult proximity(GeoPosition point) {
    final d = _distanceToPathMeters(point, points);
    return ProximityResult(
      distanceMeters: d,
      // A centreline has no interior: a fix on it is not "inside" a zone.
      inside: false,
      method: MeasurementMethod.projectedLocalTangentPlane,
    );
  }
}

/// One or more disconnected line parts.
class MultiLineString extends Geometry {
  const MultiLineString(this.parts);

  final List<LineString> parts;

  @override
  String get typeName => 'MultiLineString';

  @override
  BoundingBox get bounds => _unionBounds(parts.map((p) => p.bounds));

  @override
  ProximityResult proximity(GeoPosition point) {
    var best = double.infinity;
    for (final part in parts) {
      final d = _distanceToPathMeters(point, part.points);
      if (d < best) best = d;
    }
    return ProximityResult(
      distanceMeters: best,
      inside: false,
      method: MeasurementMethod.projectedLocalTangentPlane,
    );
  }
}

/// A polygon with an exterior ring and zero or more interior holes.
///
/// Rings follow RFC 7946: the first ring is the exterior, later rings are
/// holes, and every ring is closed (first position equals last). Containment
/// correctly excludes points that fall inside a hole (PRD §5.7).
class Polygon extends Geometry {
  const Polygon(this.rings);

  /// `rings[0]` is the exterior; `rings[1..]` are holes.
  final List<List<GeoPosition>> rings;

  List<GeoPosition> get exterior => rings.first;
  List<List<GeoPosition>> get holes => rings.length <= 1 ? const [] : rings.sublist(1);

  @override
  String get typeName => 'Polygon';

  @override
  BoundingBox get bounds => BoundingBox.of(rings.expand((r) => r));

  @override
  ProximityResult proximity(GeoPosition point) {
    final inside = _containsPoint(point);
    if (inside) {
      return const ProximityResult(
        distanceMeters: 0,
        inside: true,
        method: MeasurementMethod.projectedLocalTangentPlane,
      );
    }
    var best = double.infinity;
    for (final ring in rings) {
      final d = _distanceToPathMeters(point, ring);
      if (d < best) best = d;
    }
    return ProximityResult(
      distanceMeters: best,
      inside: false,
      method: MeasurementMethod.projectedLocalTangentPlane,
    );
  }

  bool _containsPoint(GeoPosition point) {
    // For a restricted footprint the fix is inside the exterior area and
    // outside every hole. Holes are subtracted, per the PRD requirement.
    if (!_pointInRing(point, exterior)) return false;
    for (final hole in holes) {
      if (_pointInRing(point, hole)) return false;
    }
    return true;
  }
}

/// One or more disconnected polygons, each with its own exterior and holes.
class MultiPolygon extends Geometry {
  const MultiPolygon(this.polygons);

  final List<Polygon> polygons;

  @override
  String get typeName => 'MultiPolygon';

  @override
  BoundingBox get bounds => _unionBounds(polygons.map((p) => p.bounds));

  @override
  ProximityResult proximity(GeoPosition point) {
    var inside = false;
    var best = double.infinity;
    for (final polygon in polygons) {
      final r = polygon.proximity(point);
      if (r.inside) inside = true;
      if (r.distanceMeters < best) best = r.distanceMeters;
    }
    return ProximityResult(
      distanceMeters: inside ? 0 : best,
      inside: inside,
      method: MeasurementMethod.projectedLocalTangentPlane,
    );
  }
}

// --- shared geometry maths -------------------------------------------------

/// Shortest distance from [point] to a polyline, measured segment by segment.
double _distanceToPathMeters(GeoPosition point, List<GeoPosition> path) {
  if (path.isEmpty) return double.infinity;
  if (path.length == 1) {
    return Geodesy.haversineMeters(
      point.latitude,
      point.longitude,
      path.first.latitude,
      path.first.longitude,
    );
  }
  var best = double.infinity;
  for (var i = 0; i < path.length - 1; i++) {
    final d = Geodesy.pointToSegmentMeters(
      point.latitude,
      point.longitude,
      path[i].latitude,
      path[i].longitude,
      path[i + 1].latitude,
      path[i + 1].longitude,
    );
    if (d < best) best = d;
  }
  return best;
}

/// Even-odd (ray casting) point-in-ring test in longitude/latitude space.
bool _pointInRing(GeoPosition point, List<GeoPosition> ring) {
  var inside = false;
  final x = point.longitude;
  final y = point.latitude;
  for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    final xi = ring[i].longitude, yi = ring[i].latitude;
    final xj = ring[j].longitude, yj = ring[j].latitude;
    // The vertical-span test guarantees yj != yi here, so the division is safe.
    final crosses = ((yi > y) != (yj > y)) &&
        (x < (xj - xi) * (y - yi) / (yj - yi) + xi);
    if (crosses) inside = !inside;
  }
  return inside;
}

BoundingBox _unionBounds(Iterable<BoundingBox> boxes) {
  final list = boxes.toList();
  if (list.isEmpty) {
    throw ArgumentError('A multi-part geometry must have at least one part.');
  }
  var result = list.first;
  for (final box in list.skip(1)) {
    result = result.union(box);
  }
  return result;
}
