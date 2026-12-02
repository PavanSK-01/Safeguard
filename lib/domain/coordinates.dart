import 'dart:math' as math;

import 'geodesy.dart';

/// A WGS 84 geographic position.
///
/// Field order follows RFC 7946 mentally: [longitude] is the first axis and
/// [latitude] the second. The named constructor and the named fields exist so
/// that a swapped pair is a compile-time distinction, not a silent bug
/// (PRD §5.2, §17.2).
class GeoPosition {
  const GeoPosition(this.longitude, this.latitude);

  final double longitude;
  final double latitude;

  /// True when both axes are finite and inside the WGS 84 ranges.
  bool get isValid =>
      longitude.isFinite &&
      latitude.isFinite &&
      longitude >= -180 &&
      longitude <= 180 &&
      latitude >= -90 &&
      latitude <= 90;

  @override
  bool operator ==(Object other) =>
      other is GeoPosition &&
      other.longitude == longitude &&
      other.latitude == latitude;

  @override
  int get hashCode => Object.hash(longitude, latitude);

  @override
  String toString() =>
      'GeoPosition(${longitude.toStringAsFixed(6)}, ${latitude.toStringAsFixed(6)})';
}

/// An axis-aligned longitude/latitude bounding box.
class BoundingBox {
  const BoundingBox({
    required this.minLongitude,
    required this.minLatitude,
    required this.maxLongitude,
    required this.maxLatitude,
  });

  final double minLongitude;
  final double minLatitude;
  final double maxLongitude;
  final double maxLatitude;

  /// Smallest box that contains every supplied position.
  ///
  /// Throws [ArgumentError] for an empty input: an empty box has no meaning and
  /// must not be treated as "everywhere".
  factory BoundingBox.of(Iterable<GeoPosition> positions) {
    var minLon = double.infinity;
    var minLat = double.infinity;
    var maxLon = double.negativeInfinity;
    var maxLat = double.negativeInfinity;
    var any = false;
    for (final p in positions) {
      any = true;
      if (p.longitude < minLon) minLon = p.longitude;
      if (p.longitude > maxLon) maxLon = p.longitude;
      if (p.latitude < minLat) minLat = p.latitude;
      if (p.latitude > maxLat) maxLat = p.latitude;
    }
    if (!any) {
      throw ArgumentError('BoundingBox.of requires at least one position.');
    }
    return BoundingBox(
      minLongitude: minLon,
      minLatitude: minLat,
      maxLongitude: maxLon,
      maxLatitude: maxLat,
    );
  }

  bool containsPosition(GeoPosition p) =>
      p.longitude >= minLongitude &&
      p.longitude <= maxLongitude &&
      p.latitude >= minLatitude &&
      p.latitude <= maxLatitude;

  /// True when the two boxes share at least one point.
  bool intersects(BoundingBox other) =>
      !(other.minLongitude > maxLongitude ||
          other.maxLongitude < minLongitude ||
          other.minLatitude > maxLatitude ||
          other.maxLatitude < minLatitude);

  bool containsBox(BoundingBox other) =>
      other.minLongitude >= minLongitude &&
      other.maxLongitude <= maxLongitude &&
      other.minLatitude >= minLatitude &&
      other.maxLatitude <= maxLatitude;

  /// The smallest box covering both inputs.
  BoundingBox union(BoundingBox other) => BoundingBox(
        minLongitude: math.min(minLongitude, other.minLongitude),
        minLatitude: math.min(minLatitude, other.minLatitude),
        maxLongitude: math.max(maxLongitude, other.maxLongitude),
        maxLatitude: math.max(maxLatitude, other.maxLatitude),
      );

  /// Box grown by [meters] on every side.
  ///
  /// Uses a local metres-per-degree approximation about the box centre, which
  /// is exact enough for index prefilters (never for feature distances).
  BoundingBox expandedMeters(double meters) {
    final latDelta = meters / Geodesy.metresPerDegreeLatitude;
    final midLat = (minLatitude + maxLatitude) / 2;
    final cosLat = math.cos(midLat * math.pi / 180).abs();
    final lonDelta = cosLat < 1e-9
        ? 180.0
        : meters / (Geodesy.metresPerDegreeLatitude * cosLat);
    return BoundingBox(
      minLongitude: minLongitude - lonDelta,
      minLatitude: minLatitude - latDelta,
      maxLongitude: maxLongitude + lonDelta,
      maxLatitude: maxLatitude + latDelta,
    );
  }

  @override
  String toString() => 'BoundingBox(lon $minLongitude..$maxLongitude, '
      'lat $minLatitude..$maxLatitude)';
}
