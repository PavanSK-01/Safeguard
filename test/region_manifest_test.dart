import 'package:flutter_test/flutter_test.dart';
import 'package:krefeld_rider_guard/domain/region.dart';
import 'package:krefeld_rider_guard/domain/region_manifest.dart';

// Placeholder-free 64-char hex digest for tests.
final String _sha = 'a' * 64;

Map<String, dynamic> validManifest() => <String, dynamic>{
      'region_id': 'DE-NW-KR',
      'country_code': 'DE',
      'region_name': 'Krefeld',
      'jurisdiction_id': 'DE-NW-KR-CITY',
      'timezone': 'Europe/Berlin',
      'schema_version': '1.0.0',
      'pack_version': '1.0.0',
      'status': 'verified',
      'geometry_crs': 'OGC:CRS84',
      'coordinate_order': 'longitude,latitude',
      'issued_at': '2026-01-01T00:00:00Z',
      'effective_from': '2026-01-01T00:00:00Z',
      'reviewed_at': '2026-01-01T00:00:00Z',
      'review_due_at': '2027-01-01T00:00:00Z',
      'feature_count': <String, dynamic>{'restricted': 12, 'always_permitted': 6},
      'files': <String, dynamic>{
        'rules.json': <String, dynamic>{'sha256': _sha},
        'sources.json': <String, dynamic>{'sha256': _sha},
      },
      'signing_key_id': 'rg-key-2026',
    };

void main() {
  group('RegionManifest.validate — release gate', () {
    test('a complete, verified package passes a release-candidate check', () {
      final manifest = RegionManifest.fromJson(validManifest());
      expect(manifest.validate(), isEmpty);
      expect(manifest.region.regionId, 'DE-NW-KR');
      expect(manifest.restrictedFeatureCount, 12);
      expect(manifest.alwaysPermittedFeatureCount, 6);
    });

    test('a pending_review package passes structural checks but not release',
        () {
      final manifest = RegionManifest.fromJson(
        validManifest()..['status'] = 'pending_review',
      );
      expect(manifest.validate(releaseCandidate: false), isEmpty);
      expect(manifest.validate(), isNotEmpty);
      expect(manifest.region.enablesLiveAlerts, isFalse);
    });

    test('placeholder values are rejected', () {
      expect(RegionManifest.isPlaceholder('REQUIRED'), isTrue);
      expect(RegionManifest.isPlaceholder('your_key'), isTrue);
      expect(RegionManifest.isPlaceholder('rg-key-2026'), isFalse);
      expect(RegionManifest.isPlaceholder(null), isTrue);

      final manifest = RegionManifest.fromJson(
        validManifest()..['signing_key_id'] = 'REQUIRED',
      );
      expect(manifest.validate(), anyElement(contains('placeholder')));
    });

    test('a non-semver version is rejected', () {
      final manifest = RegionManifest.fromJson(
        validManifest()..['schema_version'] = 'v1',
      );
      expect(manifest.validate(), anyElement(contains('not semver')));
    });

    test('a wrong coordinate order is rejected', () {
      final manifest = RegionManifest.fromJson(
        validManifest()..['coordinate_order'] = 'latitude,longitude',
      );
      expect(manifest.validate(), anyElement(contains('longitude,latitude')));
    });

    test('a missing required file hash is rejected', () {
      final json = validManifest();
      (json['files'] as Map).remove('rules.json');
      expect(
        RegionManifest.fromJson(json).validate(),
        anyElement(contains('rules.json')),
      );
    });

    test('a malformed hash is rejected', () {
      final json = validManifest();
      (json['files'] as Map)['rules.json'] = <String, dynamic>{'sha256': 'deadbeef'};
      expect(
        RegionManifest.fromJson(json).validate(),
        anyElement(contains('64-character hex')),
      );
    });

    test('an unknown timezone is rejected', () {
      final manifest = RegionManifest.fromJson(
        validManifest()..['timezone'] = 'Mars/Olympus',
      );
      expect(manifest.validate(), anyElement(contains('IANA')));
    });

    test('a missing feature count is rejected', () {
      final json = validManifest()..remove('feature_count');
      expect(
        RegionManifest.fromJson(json).validate(),
        anyElement(contains('feature_count')),
      );
    });

    test('review_due_at before reviewed_at is rejected', () {
      final manifest = RegionManifest.fromJson(
        validManifest()..['review_due_at'] = '2025-01-01T00:00:00Z',
      );
      expect(manifest.validate(), anyElement(contains('review_due_at')));
    });
  });

  group('RegionStatus lifecycle', () {
    test('only verified enables live alerts', () {
      expect(RegionStatus.verified.enablesLiveAlerts, isTrue);
      for (final status in RegionStatus.values) {
        if (status == RegionStatus.verified) continue;
        expect(status.enablesLiveAlerts, isFalse, reason: status.wireName);
        expect(status.limitationReason, isNotNull);
      }
      expect(RegionStatus.verified.limitationReason, isNull);
    });

    test('wire names round-trip', () {
      for (final status in RegionStatus.values) {
        expect(RegionStatus.fromWire(status.wireName), status);
      }
      expect(RegionStatus.fromWire('nonsense'), isNull);
    });
  });
}
