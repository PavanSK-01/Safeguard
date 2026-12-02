import 'package:flutter_test/flutter_test.dart';
import 'package:krefeld_rider_guard/geometry/geometry_loader.dart';

/// Three fully-provenanced features (two restricted, one always-allowed) with
/// coordinates inside the Krefeld validation box.
const String _verifiedDataset = '''
{
  "type": "FeatureCollection",
  "name": "test dataset",
  "features": [
    {
      "type": "Feature",
      "properties": {
        "id": "hochstrasse",
        "name": "Hochstraße",
        "type": "restricted",
        "verified": true,
        "source": "test fixture",
        "verified_on": "2026-01-01"
      },
      "geometry": {
        "type": "LineString",
        "coordinates": [[6.5635, 51.3324], [6.5635, 51.3336]]
      }
    },
    {
      "type": "Feature",
      "properties": {
        "id": "schwanenmarkt",
        "name": "Schwanenmarkt",
        "type": "restricted",
        "verified": true,
        "source": "test fixture",
        "verified_on": "2026-01-01"
      },
      "geometry": {
        "type": "Polygon",
        "coordinates": [[
          [6.5665, 51.3326],
          [6.5675, 51.3326],
          [6.5675, 51.3334],
          [6.5665, 51.3334],
          [6.5665, 51.3326]
        ]]
      }
    },
    {
      "type": "Feature",
      "properties": {
        "id": "neumarkt-access",
        "name": "Anne-Frank-Platz access road",
        "type": "always_allowed",
        "verified": true,
        "source": "test fixture",
        "verified_on": "2026-01-01"
      },
      "geometry": {
        "type": "LineString",
        "coordinates": [[6.5690, 51.3330], [6.5695, 51.3332]]
      }
    }
  ]
}
''';

void main() {
  group('GeometryLoader.parse — readiness classification', () {
    test('an empty FeatureCollection is treated as missing geometry', () {
      final dataset = GeometryLoader.parse(
        '{"type":"FeatureCollection","features":[]}',
      );
      expect(dataset.readiness, GeometryReadiness.missing);
      expect(dataset.enablesAlerts, isFalse);
      expect(dataset.zones, isEmpty);
      expect(dataset.problems, isNotEmpty);
    });

    test('malformed JSON is invalid and never enables alerts', () {
      final dataset = GeometryLoader.parse('{ this is not json');
      expect(dataset.readiness, GeometryReadiness.invalid);
      expect(dataset.enablesAlerts, isFalse);
    });

    test('a root that is not a FeatureCollection is invalid', () {
      final dataset = GeometryLoader.parse(
        '{"type":"Feature","features":[{"type":"Feature"}]}',
      );
      expect(dataset.readiness, GeometryReadiness.invalid);
      expect(dataset.enablesAlerts, isFalse);
    });

    test('features without provenance stay unverified and disable alerts', () {
      final dataset = GeometryLoader.parse('''
      {"type":"FeatureCollection","features":[
        {"type":"Feature",
         "properties":{"id":"a","name":"Hochstraße","type":"restricted"},
         "geometry":{"type":"LineString","coordinates":[[6.5635,51.3324],[6.5635,51.3336]]}}
      ]}''');
      expect(dataset.readiness, GeometryReadiness.unverified);
      expect(dataset.enablesAlerts, isFalse);
      expect(dataset.zones, hasLength(1));
      expect(dataset.problems, isNotEmpty);
    });

    test('a fully verified dataset is loaded and enables alerts', () {
      final dataset = GeometryLoader.parse(_verifiedDataset);
      expect(dataset.readiness, GeometryReadiness.verified);
      expect(dataset.enablesAlerts, isTrue);
      expect(dataset.zones, hasLength(3));
      expect(dataset.restrictedCount, 2);
      expect(dataset.alwaysAllowedCount, 1);
      expect(dataset.problems, isEmpty);
    });

    test('coordinates outside Krefeld are rejected as invalid', () {
      final dataset = GeometryLoader.parse('''
      {"type":"FeatureCollection","features":[
        {"type":"Feature",
         "properties":{"id":"a","name":"Paris","type":"restricted",
                       "verified":true,"source":"s","verified_on":"2026-01-01"},
         "geometry":{"type":"LineString","coordinates":[[2.3522,48.8566],[2.3532,48.8576]]}}
      ]}''');
      expect(dataset.readiness, GeometryReadiness.invalid);
      expect(dataset.enablesAlerts, isFalse);
    });

    test('an unsupported feature type is invalid', () {
      final dataset = GeometryLoader.parse('''
      {"type":"FeatureCollection","features":[
        {"type":"Feature",
         "properties":{"id":"a","name":"X","type":"maybe"},
         "geometry":{"type":"LineString","coordinates":[[6.5635,51.3324],[6.5635,51.3336]]}}
      ]}''');
      expect(dataset.readiness, GeometryReadiness.invalid);
      expect(dataset.enablesAlerts, isFalse);
    });

    test('duplicate feature ids are rejected', () {
      final dataset = GeometryLoader.parse('''
      {"type":"FeatureCollection","features":[
        {"type":"Feature","properties":{"id":"dup","name":"A","type":"restricted"},
         "geometry":{"type":"LineString","coordinates":[[6.5635,51.3324],[6.5635,51.3336]]}},
        {"type":"Feature","properties":{"id":"dup","name":"B","type":"restricted"},
         "geometry":{"type":"LineString","coordinates":[[6.5640,51.3324],[6.5640,51.3336]]}}
      ]}''');
      expect(dataset.readiness, GeometryReadiness.invalid);
      expect(dataset.enablesAlerts, isFalse);
    });

    test('a degenerate geometry with one point is invalid', () {
      final dataset = GeometryLoader.parse('''
      {"type":"FeatureCollection","features":[
        {"type":"Feature","properties":{"id":"a","name":"A","type":"restricted"},
         "geometry":{"type":"LineString","coordinates":[[6.5635,51.3324]]}}
      ]}''');
      expect(dataset.readiness, GeometryReadiness.invalid);
      expect(dataset.enablesAlerts, isFalse);
    });

    test('provenance metadata is parsed when present', () {
      final dataset = GeometryLoader.parse('''
      {"type":"FeatureCollection",
       "provenance":{"dataset_version":"2026.1","crs":"EPSG:4326","verified_on":"2026-01-01"},
       "features":[]}''');
      expect(dataset.provenance.datasetVersion, '2026.1');
      expect(dataset.provenance.crs, 'EPSG:4326');
    });
  });

  group('GeometryDataset.empty', () {
    test('is missing and disables alerts', () {
      expect(GeometryDataset.empty.readiness, GeometryReadiness.missing);
      expect(GeometryDataset.empty.enablesAlerts, isFalse);
    });
  });
}
