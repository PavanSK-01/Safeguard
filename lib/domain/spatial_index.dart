import 'coordinates.dart';

/// A uniform-grid spatial prefilter over features, keyed by bounding box.
///
/// This is a performance filter only (ADR-002, PRD §5.8). It returns a
/// superset of the features that could be within a query envelope; the caller
/// must still compute the exact distance against the original full-precision
/// geometry. It never drops a true candidate: because two overlapping boxes
/// always share a grid cell, a feature whose box intersects the query envelope
/// is always visited.
class SpatialIndex<T> {
  SpatialIndex({
    required List<T> items,
    required BoundingBox Function(T) boundsOf,
    this.cellSizeDegrees = 0.005,
  })  : _items = items,
        _boundsOf = boundsOf {
    for (var i = 0; i < _items.length; i++) {
      final b = _boundsOf(_items[i]);
      for (var col = _column(b.minLongitude);
          col <= _column(b.maxLongitude);
          col++) {
        for (var row = _row(b.minLatitude); row <= _row(b.maxLatitude); row++) {
          (_cells[(col, row)] ??= <int>[]).add(i);
        }
      }
    }
  }

  final List<T> _items;
  final BoundingBox Function(T) _boundsOf;

  /// Cell edge length in degrees. Smaller cells mean fewer false candidates per
  /// query but a larger bucket map; the result is always exact after filtering.
  final double cellSizeDegrees;

  final Map<(int, int), List<int>> _cells = <(int, int), List<int>>{};

  int get itemCount => _items.length;
  int get cellCount => _cells.length;

  int _column(double longitude) => (longitude / cellSizeDegrees).floor();
  int _row(double latitude) => (latitude / cellSizeDegrees).floor();

  /// Candidate features whose bounding box may intersect [envelope].
  ///
  /// Order follows insertion order and contains no duplicates.
  List<T> query(BoundingBox envelope) {
    final seen = <int>{};
    final result = <T>[];
    for (var col = _column(envelope.minLongitude);
        col <= _column(envelope.maxLongitude);
        col++) {
      for (var row = _row(envelope.minLatitude);
          row <= _row(envelope.maxLatitude);
          row++) {
        final bucket = _cells[(col, row)];
        if (bucket == null) continue;
        for (final index in bucket) {
          if (seen.add(index)) result.add(_items[index]);
        }
      }
    }
    return result;
  }

  /// Candidate features within [radiusMeters] of a fix, using a bounding-box
  /// envelope grown by the radius. A superset of the true result.
  List<T> queryRadiusMeters(double lat, double lon, double radiusMeters) {
    final envelope = BoundingBox(
      minLongitude: lon,
      minLatitude: lat,
      maxLongitude: lon,
      maxLatitude: lat,
    ).expandedMeters(radiusMeters);
    return query(envelope);
  }
}
