import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import 'region.dart';

/// A regional package manifest (PRD §6.3, §6.4).
///
/// The manifest is the machine-readable contract for a `region-pack.zip`: it
/// carries the schema/data versions, region identity, timezone, issue and
/// review dates, feature counts, per-file SHA-256 hashes and signing key ID.
///
/// [validate] is the release gate. Placeholder timestamps, hashes, key IDs or
/// approval statuses must cause validation to fail (PRD §6.4).
class RegionManifest {
  RegionManifest({
    required this.region,
    required this.geometryCrs,
    required this.coordinateOrder,
    required this.fileHashes,
    this.jurisdictionId,
    this.effectiveFrom,
    this.restrictedFeatureCount,
    this.alwaysPermittedFeatureCount,
    this.signingKeyId,
  });

  final Region region;

  final String? jurisdictionId;

  /// SRS of the geometry, e.g. `OGC:CRS84`.
  final String geometryCrs;

  /// Declared axis order, e.g. `longitude,latitude`.
  final String coordinateOrder;

  /// Map of file name to lowercase SHA-256 hex digest.
  final Map<String, String> fileHashes;

  final DateTime? effectiveFrom;
  final int? restrictedFeatureCount;
  final int? alwaysPermittedFeatureCount;
  final String? signingKeyId;

  factory RegionManifest.fromJson(Map<String, dynamic> json) {
    final region = Region(
      regionId: json['region_id']?.toString() ?? '',
      countryCode: json['country_code']?.toString() ?? '',
      displayName: json['region_name']?.toString() ?? '',
      timezone: json['timezone']?.toString() ?? '',
      packageVersion: json['pack_version']?.toString(),
      schemaVersion: json['schema_version']?.toString(),
      status: RegionStatus.fromWire(json['status']) ?? RegionStatus.pendingReview,
      issuedAt: _parse(json['issued_at']),
      reviewedAt: _parse(json['reviewed_at']),
      reviewDueAt: _parse(json['review_due_at']),
    );

    final counts = json['feature_count'];
    final files = json['files'];
    return RegionManifest(
      region: region,
      jurisdictionId: json['jurisdiction_id']?.toString(),
      geometryCrs: json['geometry_crs']?.toString() ?? '',
      coordinateOrder: json['coordinate_order']?.toString() ?? '',
      restrictedFeatureCount:
          counts is Map ? (counts['restricted'] as num?)?.toInt() : null,
      alwaysPermittedFeatureCount:
          counts is Map ? (counts['always_permitted'] as num?)?.toInt() : null,
      fileHashes: files is Map
          ? files.map((key, value) => MapEntry(
                key.toString(),
                value is Map ? '${value['sha256'] ?? ''}' : '',
              ))
          : const <String, String>{},
      signingKeyId: json['signing_key_id']?.toString(),
      effectiveFrom: _parse(json['effective_from']),
    );
  }

  static DateTime? _parse(Object? value) {
    if (value is! String || value.isEmpty) return null;
    return DateTime.tryParse(value)?.toUtc();
  }

  /// Tokens that mark a value as an unfilled template placeholder.
  static const List<String> _placeholderTokens = <String>[
    'REQUIRED',
    'PLACEHOLDER',
    'TODO',
    'XXX',
    'FIXME',
    'YOUR_',
  ];

  static bool isPlaceholder(String? value) {
    if (value == null) return true;
    final upper = value.toUpperCase();
    return _placeholderTokens.any(upper.contains);
  }

  static final RegExp _semver =
      RegExp(r'^\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?$');
  static final RegExp _sha256 = RegExp(r'^[0-9a-f]{64}$');

  /// Files every package must supply (PRD §6.3).
  static const List<String> requiredFiles = <String>[
    'rules.json',
    'sources.json',
  ];

  /// Returns a list of blocking problems; empty means structurally valid.
  ///
  /// When [releaseCandidate] is true the checks are those required before a
  /// package may drive live alerts (PRD §16.1, Gate 3).
  List<String> validate({bool releaseCandidate = true}) {
    final problems = <String>[];
    _ensureTimeZones();

    _require(problems, region.regionId, 'region_id');
    _require(problems, region.countryCode, 'country_code');
    _require(problems, region.displayName, 'region_name');
    _require(problems, jurisdictionId, 'jurisdiction_id');
    _require(problems, geometryCrs, 'geometry_crs');
    _require(problems, signingKeyId, 'signing_key_id');

    if (region.schemaVersion == null ||
        !_semver.hasMatch(region.schemaVersion!)) {
      problems.add('schema_version "${region.schemaVersion}" is not semver.');
    }
    if (region.packageVersion == null ||
        !_semver.hasMatch(region.packageVersion!)) {
      problems.add('pack_version "${region.packageVersion}" is not semver.');
    }

    if (coordinateOrder != 'longitude,latitude') {
      problems.add(
          'coordinate_order "$coordinateOrder" must be "longitude,latitude".');
    }

    _requireTimestamp(problems, region.issuedAt, 'issued_at');
    _requireTimestamp(problems, effectiveFrom, 'effective_from');
    _requireTimestamp(problems, region.reviewedAt, 'reviewed_at');
    _requireTimestamp(problems, region.reviewDueAt, 'review_due_at');

    if (region.timezone.isEmpty) {
      problems.add('timezone is required.');
    } else if (!_isKnownTimeZone(region.timezone)) {
      problems.add('timezone "${region.timezone}" is not a known IANA zone.');
    }

    if (restrictedFeatureCount == null || alwaysPermittedFeatureCount == null) {
      problems.add('feature_count must declare restricted and always_permitted.');
    }

    for (final file in requiredFiles) {
      final hash = fileHashes[file];
      if (hash == null) {
        problems.add('files is missing an entry for $file.');
      } else if (!_sha256.hasMatch(hash)) {
        problems.add('files.$file.sha256 is not a 64-character hex digest.');
      }
    }

    // Placeholder detection across every string field.
    for (final entry in <String, String?>{
      'region_id': region.regionId,
      'country_code': region.countryCode,
      'region_name': region.displayName,
      'jurisdiction_id': jurisdictionId,
      'timezone': region.timezone,
      'signing_key_id': signingKeyId,
      'schema_version': region.schemaVersion,
      'pack_version': region.packageVersion,
    }.entries) {
      if (isPlaceholder(entry.value)) {
        problems.add('${entry.key} is a placeholder value "${entry.value}".');
      }
    }
    if (isPlaceholder(region.status.wireName)) {
      problems.add('status is a placeholder value.');
    }

    if (releaseCandidate) {
      if (!region.enablesLiveAlerts) {
        problems.add(
            'status "${region.status.wireName}" is not eligible for a release '
            'candidate; it must be "verified".');
      }
      if (region.reviewDueAt != null && region.reviewedAt != null) {
        if (region.reviewDueAt!.isBefore(region.reviewedAt!)) {
          problems.add('review_due_at is before reviewed_at.');
        }
      }
    }
    return problems;
  }

  static void _require(List<String> problems, String? value, String name) {
    if (value == null || value.isEmpty) {
      problems.add('$name is required.');
    }
  }

  static void _requireTimestamp(
      List<String> problems, DateTime? value, String name) {
    if (value == null) problems.add('$name is required and must be ISO-8601.');
  }

  static bool _timeZonesReady = false;
  static void _ensureTimeZones() {
    if (_timeZonesReady) return;
    tz_data.initializeTimeZones();
    _timeZonesReady = true;
  }

  static bool _isKnownTimeZone(String id) {
    try {
      tz.getLocation(id);
      return true;
    } catch (_) {
      return false;
    }
  }
}
