import '../domain/coordinates.dart';
import '../domain/geodesy.dart';
import '../domain/geometry.dart';
import '../domain/geometry_codec.dart';
import '../domain/geometry_role.dart';
import '../rules/krefeld_rules.dart';

/// A named street segment or plaza loaded from the Krefeld zone dataset.
///
/// Geometry is decoded with [GeometryCodec] into the full domain model, so
/// polygons keep their holes and multi-part features keep every part. No
/// coordinate is ever invented by the application.
class Zone {
  Zone({
    required this.id,
    required this.name,
    required this.description,
    required this.type,
    required this.geometry,
    this.role,
    this.lengthM = 0,
    this.verified = false,
    this.source,
    this.verifiedOn,
    this.crs,
  });

  final String id;
  final String name;
  final String description;

  /// `restricted` or `always_allowed`.
  final String type;

  /// The decoded RFC 7946 geometry (Point/LineString/MultiLineString/Polygon/
  /// MultiPolygon, with polygon holes preserved).
  final Geometry geometry;

  /// Legal role of the geometry, when declared (PRD §5.5). Null means the
  /// dataset did not state a role; nothing may be treated as alert-eligible on
  /// that basis alone.
  final GeometryRole? role;

  final double lengthM;

  /// Provenance metadata required before the zone may drive live alerts.
  final bool verified;
  final String? source;
  final String? verifiedOn;
  final String? crs;

  bool get isRestricted => type == 'restricted';
  bool get isAlwaysAllowed => type == 'always_allowed';

  /// GeoJSON geometry type of the decoded geometry.
  String get geometryType => geometry.typeName;

  /// Shortest distance from a fix to the feature, in metres. Zero when the fix
  /// lies inside a polygon zone.
  double distanceToMeters(double lat, double lon) =>
      geometry.proximity(GeoPosition(lon, lat)).distanceMeters;

  factory Zone.fromFeature(Map<String, dynamic> f) {
    final p = Map<String, dynamic>.from(f['properties'] ?? const {});
    final g = Map<String, dynamic>.from(f['geometry'] ?? const {});
    return Zone(
      id: '${p['id'] ?? f['id'] ?? ''}',
      name: '${p['name'] ?? 'Unnamed zone'}',
      description: '${p['description'] ?? ''}',
      type: '${p['type'] ?? 'restricted'}',
      geometry: GeometryCodec.decode(g),
      role: GeometryRole.fromWire(p['geometry_role']?.toString()),
      lengthM: (p['length_m'] as num?)?.toDouble() ?? 0,
      verified: p['verified'] == true,
      source: p['source'] is String ? p['source'] as String : null,
      verifiedOn: p['verified_on'] is String ? p['verified_on'] as String : null,
      crs: p['crs'] is String ? p['crs'] as String : null,
    );
  }
}

/// The safety kernel: pure time rules and geodesic geometry maths.
///
/// This class has zero platform dependencies so it can be unit tested headless.
class ZoneEngine {
  const ZoneEngine._();

  /// The twelve restricted Krefeld pedestrian-zone segments.
  static const List<String> restricted = <String>[
    'Hochstraße — St.-Anton-Straße to Mittelstraße',
    'Dionysiusplatz',
    'Rheinstraße — Dionysiusplatz to Königstraße',
    'Angerhausenstraße — Hochstraße to Mennoniten-Kirch-Straße',
    'Mennoniten-Kirch-Straße — Angerhausenstraße to Rheinstraße',
    'Mennoniten-Kirch-Straße — Marktstraße to Ev.-Kirch-Straße',
    'Marktstraße — Königstraße to Breite Straße',
    'Schwanenmarkt',
    'Evertsstraße — Wiedenhofstraße to Schwanenmarkt',
    'Neumarkt',
    'Neusser Straße — Hansastraße to Südwall',
    'Gladbacher Straße — Lewerentzstraße to Neusser Straße',
  ];

  /// The six areas where cycling is always permitted.
  static const List<String> alwaysAllowed = <String>[
    'Von-der-Leyen-Platz',
    'Luth.-Kirch-Straße — St.-Anton-Straße to Gartenstraße',
    'Carl-Wilhelm-Straße — Klosterstraße to Luth.-Kirch-Straße',
    'Hansastraße — Gladbacher Straße to Petersstraße',
    'Mühlenstraße — Stephanstraße to Dreikönigenstraße',
    'Anne-Frank-Platz access road',
  ];

  /// Whether cycling is permitted in a restricted pedestrian area at the given
  /// UTC instant.
  ///
  /// The decision is delegated to the data-driven rules engine and evaluated in
  /// the region's IANA timezone (`Europe/Berlin`), so daylight-saving changes
  /// and the phone's own timezone cannot change the outcome (PRD §4.4). The
  /// argument must be an instant, not a wall clock: pass `DateTime.now()` or a
  /// `...toUtc()` value; the region conversion happens inside.
  static bool cyclingPermitted(DateTime instantUtc) => KrefeldRules.engine
      .evaluate(
        featureClass: FeatureClass.restrictedArea,
        instantUtc: instantUtc,
      )
      .cyclingPermitted;

  /// Region-local `HH:mm` at which the current day's permitted window opens.
  static String nextOpening(DateTime instantUtc) {
    final opening = KrefeldRules.engine.nextWindowOpeningUtc(
      featureClass: FeatureClass.restrictedArea,
      instantUtc: instantUtc,
    );
    if (opening == null) return '19:00';
    final civil = KrefeldRules.engine.civilTime(opening);
    final hour = civil.hour.toString().padLeft(2, '0');
    final minute = civil.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  /// Geodesic distance from a fix to the nearest edge of [zone], in metres.
  /// Returns 0 when the fix lies inside a polygon zone.
  static double distanceToZoneMeters(double lat, double lon, Zone zone) =>
      zone.distanceToMeters(lat, lon);

  /// Great-circle distance between two WGS84 points in metres.
  static double haversineMeters(double lat1, double lon1, double lat2, double lon2) =>
      Geodesy.haversineMeters(lat1, lon1, lat2, lon2);
}
