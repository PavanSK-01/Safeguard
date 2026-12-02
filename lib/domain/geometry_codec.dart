import 'coordinates.dart';
import 'geometry.dart';

/// Raised when a GeoJSON geometry is not RFC 7946 compliant or uses an
/// unsupported type. Carries a human-readable reason for the QA report.
class GeometryDecodeException implements Exception {
  const GeometryDecodeException(this.message);

  final String message;

  @override
  String toString() => 'GeometryDecodeException: $message';
}

/// RFC 7946 GeoJSON geometry reader/writer for the [Geometry] model.
///
/// Enforces the coordinate contract the PRD requires (PRD §5.2, §16.1):
/// WGS 84 geographic coordinates in `[longitude, latitude]` order, finite and
/// in range, with closed polygon rings. `GeometryCollection` is rejected — it
/// is not implemented and must not be guessed at.
class GeometryCodec {
  const GeometryCodec._();

  static const Set<String> supportedTypes = <String>{
    'Point',
    'LineString',
    'MultiLineString',
    'Polygon',
    'MultiPolygon',
  };

  /// Rings smaller than this cannot enclose an area (RFC 7946: 4 positions
  /// including the repeated closing position).
  static const int minimumRingPositions = 4;

  /// Ring closure tolerance in degrees (≈ 0.1 mm). RFC 7946 requires identical
  /// first/last positions; a tiny tolerance absorbs decimal formatting.
  static const double ringClosureTolerance = 1e-9;

  /// Parses a GeoJSON geometry object.
  ///
  /// Throws [GeometryDecodeException] with a specific reason on any violation.
  static Geometry decode(Map<String, dynamic> geometry) {
    final type = geometry['type'];
    if (type is! String) {
      throw const GeometryDecodeException('geometry.type must be a string.');
    }
    if (type == 'GeometryCollection') {
      throw const GeometryDecodeException(
        'GeometryCollection is not supported and must not be used.',
      );
    }
    if (!supportedTypes.contains(type)) {
      throw GeometryDecodeException('Unsupported geometry type "$type".');
    }
    final coordinates = geometry['coordinates'];
    if (coordinates is! List || coordinates.isEmpty) {
      throw GeometryDecodeException('$type geometry has no coordinates.');
    }

    return switch (type) {
      'Point' => GeoPoint(_position(coordinates, 'Point')),
      'LineString' => LineString(_line(coordinates, 'LineString')),
      'MultiLineString' => MultiLineString(<LineString>[
          for (var i = 0; i < coordinates.length; i++)
            LineString(_line(
              _asList(coordinates[i], 'MultiLineString[$i]'),
              'MultiLineString[$i]',
            )),
        ]),
      'Polygon' => Polygon(_rings(coordinates, 'Polygon')),
      'MultiPolygon' => MultiPolygon(<Polygon>[
          for (var i = 0; i < coordinates.length; i++)
            Polygon(_rings(
              _asList(coordinates[i], 'MultiPolygon[$i]'),
              'MultiPolygon[$i]',
            )),
        ]),
      _ => throw GeometryDecodeException('Unsupported geometry type "$type".'),
    };
  }

  /// Serialises a geometry back to a GeoJSON object with `[lon, lat]` pairs.
  static Map<String, dynamic> encode(Geometry geometry) => <String, dynamic>{
        'type': geometry.typeName,
        'coordinates': _encodeCoordinates(geometry),
      };

  static Object _encodeCoordinates(Geometry geometry) => switch (geometry) {
        GeoPoint(:final position) => _positionToList(position),
        LineString(:final points) => _lineToList(points),
        MultiLineString(:final parts) =>
          [for (final part in parts) _lineToList(part.points)],
        Polygon(:final rings) => [for (final ring in rings) _lineToList(ring)],
        MultiPolygon(:final polygons) => [
            for (final polygon in polygons)
              [for (final ring in polygon.rings) _lineToList(ring)],
          ],
      };

  static List<double> _positionToList(GeoPosition p) => <double>[p.longitude, p.latitude];
  static List<List<double>> _lineToList(List<GeoPosition> points) =>
      [for (final p in points) _positionToList(p)];

  // --- parsing helpers ------------------------------------------------------

  static List<dynamic> _asList(Object? value, String label) {
    if (value is! List) {
      throw GeometryDecodeException('$label is not a coordinate array.');
    }
    return value;
  }

  static GeoPosition _position(List<dynamic> coords, String label) {
    if (coords.length < 2 || coords[0] is! num || coords[1] is! num) {
      throw GeometryDecodeException(
        '$label contains an invalid coordinate pair; '
        'expected [longitude, latitude].',
      );
    }
    final lon = (coords[0] as num).toDouble();
    final lat = (coords[1] as num).toDouble();
    final position = GeoPosition(lon, lat);
    if (!position.isValid) {
      throw GeometryDecodeException(
        '$label coordinate [$lon, $lat] is outside valid WGS 84 bounds.',
      );
    }
    return position;
  }

  static List<GeoPosition> _line(List<dynamic> coords, String label) {
    if (coords.length < 2) {
      throw GeometryDecodeException('$label needs at least 2 positions.');
    }
    return <GeoPosition>[
      for (var i = 0; i < coords.length; i++)
        _position(_asList(coords[i], '$label[$i]'), '$label[$i]'),
    ];
  }

  static List<List<GeoPosition>> _rings(List<dynamic> rawRings, String label) {
    if (rawRings.isEmpty) {
      throw GeometryDecodeException('$label has no rings.');
    }
    final rings = <List<GeoPosition>>[];
    for (var i = 0; i < rawRings.length; i++) {
      final ringLabel = '$label ring $i';
      final coords = _asList(rawRings[i], ringLabel);
      if (coords.length < minimumRingPositions) {
        throw GeometryDecodeException(
          '$ringLabel needs at least $minimumRingPositions positions '
          '(RFC 7946 requires a closed ring).',
        );
      }
      final ring = <GeoPosition>[
        for (var j = 0; j < coords.length; j++)
          _position(_asList(coords[j], '$ringLabel[$j]'), '$ringLabel[$j]'),
      ];
      final first = ring.first;
      final last = ring.last;
      if ((first.longitude - last.longitude).abs() > ringClosureTolerance ||
          (first.latitude - last.latitude).abs() > ringClosureTolerance) {
        throw GeometryDecodeException('$ringLabel is not closed.');
      }
      rings.add(ring);
    }
    return rings;
  }
}
