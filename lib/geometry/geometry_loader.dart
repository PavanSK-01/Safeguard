import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import '../domain/coordinates.dart';
import '../domain/geometry.dart';
import '../domain/geometry_codec.dart';
import '../domain/geometry_role.dart';
import '../models/zone.dart';

/// How trustworthy the installed zone geometry is.
enum GeometryReadiness {
  /// No dataset installed, or the dataset contains no features.
  missing,

  /// The dataset exists but is malformed (bad JSON, bad geometry, bad props).
  invalid,

  /// Geometries are present but lack the provenance required to drive alerts.
  unverified,

  /// Every feature carries verified provenance and a plausible Krefeld position.
  verified,
}

extension GeometryReadinessX on GeometryReadiness {
  String get label => switch (this) {
        GeometryReadiness.missing => 'Not installed',
        GeometryReadiness.invalid => 'Invalid dataset',
        GeometryReadiness.unverified => 'Unverified',
        GeometryReadiness.verified => 'Verified and loaded',
      };

  /// Only verified geometry may ever trigger a live safety warning.
  bool get enablesAlerts => this == GeometryReadiness.verified;
}

/// Provenance metadata for the loaded dataset.
class GeometryProvenance {
  const GeometryProvenance({
    this.datasetVersion,
    this.crs,
    this.verifiedOn,
    this.sources = const <String>[],
  });

  final String? datasetVersion;
  final String? crs;
  final String? verifiedOn;
  final List<String> sources;

  static GeometryProvenance fromMap(Map<String, dynamic>? map) {
    if (map == null) return const GeometryProvenance();
    return GeometryProvenance(
      datasetVersion: map['dataset_version']?.toString(),
      crs: map['crs']?.toString(),
      verifiedOn: map['verified_on']?.toString(),
      sources: (map['sources'] as List?)
              ?.map((s) => s is Map ? '${s['title'] ?? s['publisher'] ?? s}' : s.toString())
              .toList() ??
          const <String>[],
    );
  }
}

/// The result of loading and validating the zone dataset.
class GeometryDataset {
  const GeometryDataset({
    required this.readiness,
    required this.zones,
    required this.problems,
    required this.provenance,
  });

  final GeometryReadiness readiness;
  final List<Zone> zones;
  final List<String> problems;
  final GeometryProvenance provenance;

  static const GeometryDataset empty = GeometryDataset(
    readiness: GeometryReadiness.missing,
    zones: <Zone>[],
    problems: <String>['No zone geometry is installed.'],
    provenance: GeometryProvenance(),
  );

  int get restrictedCount => zones.where((z) => z.isRestricted).length;
  int get alwaysAllowedCount => zones.where((z) => z.isAlwaysAllowed).length;

  bool get enablesAlerts => readiness.enablesAlerts;

  /// A one-line status suitable for the readiness indicator.
  String get summary => switch (readiness) {
        GeometryReadiness.missing =>
          'No verified zone geometry installed — warnings are disabled.',
        GeometryReadiness.invalid =>
          'Zone geometry failed validation — warnings are disabled.',
        GeometryReadiness.unverified =>
          'Zone geometry is present but unverified — warnings are disabled.',
        GeometryReadiness.verified =>
          'Zone geometry verified — $restrictedCount restricted areas loaded.',
      };
}

/// Validates raw GeoJSON before it is allowed to influence safety decisions.
class GeometryValidator {
  const GeometryValidator._();

  static const Set<String> allowedTypes = <String>{'restricted', 'always_allowed'};

  /// Conservative WGS84 bounding box around Krefeld. Coordinates outside this
  /// box cannot describe the streets this application protects.
  static const double minLat = 51.10;
  static const double maxLat = 51.55;
  static const double minLon = 6.25;
  static const double maxLon = 6.90;

  /// Returns a list of blocking problems. Empty means structurally valid.
  static List<String> validate(Map<String, dynamic> geojson) {
    final problems = <String>[];
    if (geojson['type'] != 'FeatureCollection') {
      problems.add('Root object must be a GeoJSON FeatureCollection.');
      return problems;
    }
    final features = geojson['features'];
    if (features is! List || features.isEmpty) {
      problems.add('Dataset contains no features.');
      return problems;
    }

    final seenIds = <String>{};
    for (var i = 0; i < features.length; i++) {
      final feature = features[i];
      final label = 'Feature ${i + 1}';
      if (feature is! Map) {
        problems.add('$label is not a GeoJSON Feature object.');
        continue;
      }
      final map = Map<String, dynamic>.from(feature);
      final props = map['properties'] is Map
          ? Map<String, dynamic>.from(map['properties'] as Map)
          : <String, dynamic>{};
      final id = props['id']?.toString();
      final name = props['name']?.toString();
      final type = props['type']?.toString();

      if (id == null || id.isEmpty) problems.add('$label is missing properties.id.');
      if (name == null || name.isEmpty) problems.add('$label is missing properties.name.');
      if (type == null || !allowedTypes.contains(type)) {
        problems.add('$label has invalid properties.type "$type".');
      }
      if (id != null && !seenIds.add(id)) {
        problems.add('$label reuses duplicate id "$id".');
      }

      final roleRaw = props['geometry_role']?.toString();
      if (roleRaw != null && GeometryRole.fromWire(roleRaw) == null) {
        problems.add('$label has unknown properties.geometry_role "$roleRaw".');
      }

      final geometry = map['geometry'];
      if (geometry is! Map) {
        problems.add('$label has no geometry object.');
        continue;
      }
      problems.addAll(_validateGeometry(
        Map<String, dynamic>.from(geometry),
        label,
      ));
    }
    return problems;
  }

  /// Structural validation is delegated to [GeometryCodec] (RFC 7946), then
  /// every coordinate must fall inside the Krefeld envelope.
  static List<String> _validateGeometry(
    Map<String, dynamic> geometry,
    String label,
  ) {
    final Geometry decoded;
    try {
      decoded = GeometryCodec.decode(geometry);
    } on GeometryDecodeException catch (error) {
      return <String>['$label ${error.message}'];
    }
    return _validateBounds(decoded.bounds, label);
  }

  static List<String> _validateBounds(BoundingBox bounds, String label) {
    final outside = bounds.minLatitude < minLat ||
        bounds.maxLatitude > maxLat ||
        bounds.minLongitude < minLon ||
        bounds.maxLongitude > maxLon;
    if (!outside) return const <String>[];
    return <String>[
      '$label bounds '
          '[lon ${bounds.minLongitude}..${bounds.maxLongitude}, '
          'lat ${bounds.minLatitude}..${bounds.maxLatitude}] fall outside the '
          'Krefeld area. Coordinates must be [longitude, latitude].',
    ];
  }
}

/// Loads the zone dataset from the bundled asset and classifies its readiness.
class GeometryLoader {
  const GeometryLoader({this.assetPath = 'assets/krefeld_zones.geojson'});

  final String assetPath;

  Future<GeometryDataset> load() async {
    try {
      final raw = await rootBundle.loadString(assetPath);
      return parse(raw);
    } catch (error) {
      return GeometryDataset(
        readiness: GeometryReadiness.missing,
        zones: const <Zone>[],
        problems: <String>['Zone dataset could not be read: $error'],
        provenance: const GeometryProvenance(),
      );
    }
  }

  /// Pure parsing + validation entry point (used directly by unit tests).
  static GeometryDataset parse(String raw) {
    final Map<String, dynamic> root;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return _result(GeometryReadiness.invalid,
            const <String>['GeoJSON root is not an object.']);
      }
      root = Map<String, dynamic>.from(decoded);
    } catch (error) {
      return _result(GeometryReadiness.invalid,
          <String>['GeoJSON is not valid JSON: $error']);
    }

    final provenance = GeometryProvenance.fromMap(
      root['provenance'] is Map
          ? Map<String, dynamic>.from(root['provenance'] as Map)
          : null,
    );

    final features = root['features'];
    if (features is! List || features.isEmpty) {
      return GeometryDataset(
        readiness: GeometryReadiness.missing,
        zones: const <Zone>[],
        problems: const <String>[
          'No changes: the dataset contains zero features, so no area can be '
              'treated as safe or restricted.',
        ],
        provenance: provenance,
      );
    }

    final problems = GeometryValidator.validate(root);
    if (problems.isNotEmpty) {
      return GeometryDataset(
        readiness: GeometryReadiness.invalid,
        zones: const <Zone>[],
        problems: problems,
        provenance: provenance,
      );
    }

    final zones = features
        .map((f) => Zone.fromFeature(Map<String, dynamic>.from(f as Map)))
        .toList();

    final missingProvenance = <String>[];
    for (final zone in zones) {
      if (!zone.verified) {
        missingProvenance.add('${zone.name}: not marked verified.');
      } else if (zone.source == null || zone.source!.isEmpty) {
        missingProvenance.add('${zone.name}: missing source.');
      } else if (zone.verifiedOn == null || zone.verifiedOn!.isEmpty) {
        missingProvenance.add('${zone.name}: missing verification date.');
      }
    }

    if (missingProvenance.isEmpty) {
      return GeometryDataset(
        readiness: GeometryReadiness.verified,
        zones: zones,
        problems: const <String>[],
        provenance: provenance,
      );
    }
    return GeometryDataset(
      readiness: GeometryReadiness.unverified,
      zones: zones,
      problems: missingProvenance,
      provenance: provenance,
    );
  }

  static GeometryDataset _result(GeometryReadiness readiness, List<String> problems) =>
      GeometryDataset(
        readiness: readiness,
        zones: const <Zone>[],
        problems: problems,
        provenance: const GeometryProvenance(),
      );
}
