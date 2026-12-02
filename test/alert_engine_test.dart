import 'package:flutter_test/flutter_test.dart';
import 'package:krefeld_rider_guard/alert/alert_engine.dart';
import 'package:krefeld_rider_guard/alert/alert_event.dart';
import 'package:krefeld_rider_guard/alert/alert_messages.dart';
import 'package:krefeld_rider_guard/alert/alert_stage.dart';
import 'package:krefeld_rider_guard/models/zone.dart';
import 'package:krefeld_rider_guard/simulation.dart';

/// A north-south centreline feature near longitude 6.5635.
Zone lineZone({String id = 'z', String name = 'Z', double lon = 6.5635}) =>
    Zone.fromFeature({
      'properties': {
        'id': id,
        'name': name,
        'type': 'restricted',
        'geometry_role': 'legal_corridor',
      },
      'geometry': {
        'type': 'LineString',
        'coordinates': [
          [lon, 51.3324],
          [lon, 51.3336],
        ],
      },
    });

/// A small square feature whose west edge lies at longitude 6.5630.
Zone squareZone() => Zone.fromFeature({
      'properties': {
        'id': 'sq',
        'name': 'Square',
        'type': 'restricted',
        'geometry_role': 'legal_area',
      },
      'geometry': {
        'type': 'Polygon',
        'coordinates': [
          [
            [6.5630, 51.3328],
            [6.5640, 51.3328],
            [6.5640, 51.3332],
            [6.5630, 51.3332],
            [6.5630, 51.3328],
          ],
        ],
      },
    });

AlertFix fix(
  double lat,
  double lon,
  DateTime time, {
  FixQuality quality = FixQuality.good,
  bool directionTrusted = false,
}) =>
    AlertFix(
      latitude: lat,
      longitude: lon,
      time: time,
      quality: quality,
      directionTrusted: directionTrusted,
    );

/// [count] parallel north-south corridor features spaced 0.01° in longitude,
/// used to exercise the spatial prefilter without a real regional pack.
List<Zone> manyZones(int count, {double startLon = 6.40}) =>
    List<Zone>.generate(
      count,
      (i) => Zone.fromFeature({
        'properties': {
          'id': 'z$i',
          'name': 'Zone $i',
          'type': 'restricted',
          'geometry_role': 'legal_corridor',
        },
        'geometry': {
          'type': 'LineString',
          'coordinates': [
            [startLon + i * 0.01, 51.3324],
            [startLon + i * 0.01, 51.3336],
          ],
        },
      }),
    );

void main() {
  // 2026-11-30 is a Monday. Krefeld's window runs 19:00–09:00 (Europe/Berlin),
  // so a UTC noon fix is prohibited and a UTC 21:00 fix (22:00 CET) is allowed.
  final restricted = DateTime.utc(2026, 11, 30, 11); // Mon 12:00 CET
  final permitted = DateTime.utc(2026, 11, 30, 21); // Mon 22:00 CET

  group('AlertBand — warning thresholds', () {
    test('presets are 500 m, 200 m and 50 m', () {
      expect(AlertBand.presets, <double>[500, 200, 50]);
    });

    test('band boundaries are inclusive at 50 m and 200 m', () {
      expect(AlertBand.forDistance(49), AlertBand.immediate);
      expect(AlertBand.forDistance(50), AlertBand.immediate);
      expect(AlertBand.forDistance(51), AlertBand.approach);
      expect(AlertBand.forDistance(200), AlertBand.approach);
      expect(AlertBand.forDistance(201), AlertBand.early);
      expect(AlertBand.forDistance(500), AlertBand.early);
    });

    test('labels never depend on colour', () {
      expect(AlertBand.label(AlertBand.immediate), 'IMMEDIATE WARNING');
      expect(AlertBand.label(AlertBand.approach), 'APPROACH WARNING');
      expect(AlertBand.label(AlertBand.early), 'EARLY WARNING');
    });

    test('preset labels render metres', () {
      expect(AlertBand.presetLabel(50), '50 m');
      expect(AlertBand.presetLabel(200), '200 m');
      expect(AlertBand.presetLabel(500), '500 m');
    });
  });

  group('AlertStage — lifecycle and severity', () {
    test('severity escalates toward the feature', () {
      expect(AlertStage.clear.severity, 0);
      expect(
        AlertStage.earlyNoticeSent.severity,
        lessThan(AlertStage.approachWarningSent.severity),
      );
      expect(
        AlertStage.approachWarningSent.severity,
        lessThan(AlertStage.immediateWarningSent.severity),
      );
      expect(
        AlertStage.immediateWarningSent.severity,
        lessThan(AlertStage.possibleEntry.severity),
      );
    });

    test('wire names round-trip', () {
      for (final stage in AlertStage.values) {
        expect(AlertStage.fromWire(stage.wireName), stage);
      }
      expect(AlertStage.fromWire(null), isNull);
      expect(AlertStage.fromWire('NOT_A_STAGE'), isNull);
    });
  });

  group('FixQuality — uncertainty categories', () {
    test('only stale and unavailable forbid all warnings', () {
      expect(FixQuality.good.allowsWarning, isTrue);
      expect(FixQuality.degraded.allowsWarning, isTrue);
      expect(FixQuality.unreliable.allowsWarning, isTrue);
      expect(FixQuality.stale.allowsWarning, isFalse);
      expect(FixQuality.unavailable.allowsWarning, isFalse);
    });

    test('only a good fix allows a metre-level distance', () {
      expect(FixQuality.good.allowsPreciseDistance, isTrue);
      expect(FixQuality.degraded.allowsPreciseDistance, isFalse);
    });

    test('wire names round-trip', () {
      for (final quality in FixQuality.values) {
        expect(FixQuality.fromWire(quality.wireName), quality);
      }
      expect(FixQuality.fromWire('BOGUS'), isNull);
    });
  });

  group('Message wording (PRD §8.5, §11.2)', () {
    ZoneAlertMessage nearby({double distance = 243, bool precise = true}) =>
        buildZoneAlertMessage(
          zoneName: 'Pedestrian street',
          distanceMeters: distance,
          bandMeters: AlertBand.approach,
          directionTrusted: false,
          locationUncertain: false,
          precise: precise,
        );

    test('without a trusted direction the wording is boundary-based', () {
      final message = nearby();
      expect(message.title, 'RESTRICTED ZONE NEARBY');
      expect(message.body, contains('from the mapped boundary'));
      expect(message.body.toLowerCase(), isNot(contains('along your matched route')));
      expect(message.body.toLowerCase(), isNot(contains('ahead')));
      expect(message.bandLabel, 'APPROACH WARNING');
    });

    test('a trusted direction allows "ahead" route-distance wording', () {
      final message = buildZoneAlertMessage(
        zoneName: 'Pedestrian street',
        distanceMeters: 243,
        bandMeters: AlertBand.early,
        directionTrusted: true,
        locationUncertain: false,
        precise: true,
      );
      expect(message.title, 'PEDESTRIAN ZONE AHEAD');
      expect(message.body, contains('along your matched route'));
    });

    test('an uncertain fix states no distance and no feature name', () {
      final message = buildZoneAlertMessage(
        zoneName: 'Pedestrian street',
        distanceMeters: 30,
        bandMeters: AlertBand.immediate,
        directionTrusted: true,
        locationUncertain: true,
        precise: false,
      );
      expect(message.title, 'LOCATION UNCERTAIN');
      expect(message.body, isNot(contains('Pedestrian street')));
      expect(message.body, isNot(contains(RegExp(r'\d+ m'))));
      expect(message.body, isNot(contains('ahead')));
    });

    test('a coarse fix rounds to 50 m, a precise fix to 10 m', () {
      expect(nearby(precise: true).body, contains('240 m'));
      expect(nearby(precise: false).body, contains('250 m'));
    });

    test('the wording never claims the rider is safe', () {
      for (final message in <ZoneAlertMessage>[
        nearby(),
        nearby(precise: false),
        limitedDataMessage(),
      ]) {
        expect(message.body.toLowerCase(), isNot(contains('safe')));
        expect(message.spoken.toLowerCase(), isNot(contains('safe')));
        expect(message.spoken, isNotEmpty);
      }
    });

    test('the limited-data wording warns against relying on the app', () {
      final message = limitedDataMessage();
      expect(message.title, 'REGIONAL DATA LIMITED');
      expect(message.body, contains('review'));
      expect(message.body, contains('complete restriction list'));
    });
  });

  group('AlertEngine — access-window gating', () {
    test('no warning while cycling is permitted', () {
      final engine = AlertEngine(<Zone>[lineZone()]);
      expect(engine.evaluate(fix(51.3330, 6.5635, permitted)), isNull);
    });

    test('a prohibited instant warns at the correct band', () {
      final engine = AlertEngine(<Zone>[squareZone()]);
      expect(engine.evaluate(fix(51.3330, 6.5600, restricted))?.band, 500);
    });

    test('no warning beyond the configured horizon', () {
      final engine = AlertEngine(<Zone>[lineZone()]);
      expect(engine.evaluate(fix(51.3330, 6.5400, restricted)), isNull);
    });

    test('a feature just past the horizon does not warn', () {
      final engine = AlertEngine(<Zone>[lineZone()]);
      // ~590 m away: inside the re-arm buffer but outside the 500 m horizon.
      expect(engine.evaluate(fix(51.3330, 6.5550, restricted)), isNull);
    });

    test('always_allowed features are ignored', () {
      final allowed = Zone.fromFeature({
        'properties': {
          'id': 'a',
          'name': 'A',
          'type': 'always_allowed',
          'geometry_role': 'legal_area',
        },
        'geometry': {
          'type': 'LineString',
          'coordinates': [
            [6.5635, 51.3324],
            [6.5635, 51.3336],
          ],
        },
      });
      final engine = AlertEngine(<Zone>[allowed]);
      expect(engine.evaluate(fix(51.3330, 6.5635, restricted)), isNull);
    });

    test('a narrower horizon suppresses further-away warnings', () {
      final engine = AlertEngine(<Zone>[lineZone()], horizonM: 200);
      expect(engine.evaluate(fix(51.3330, 6.5600, restricted)), isNull); // ~243 m
      expect(engine.evaluate(fix(51.3330, 6.5610, restricted)), isNotNull);
    });
  });

  group('AlertEngine — location-quality gating', () {
    test('stale and unavailable fixes never warn', () {
      final engine = AlertEngine(<Zone>[lineZone()]);
      expect(
        engine.evaluate(fix(51.3330, 6.5630, restricted, quality: FixQuality.stale)),
        isNull,
      );
      expect(
        engine.evaluate(
          fix(51.3330, 6.5630, restricted, quality: FixQuality.unavailable),
        ),
        isNull,
      );
    });

    test('a degraded fix still warns', () {
      final engine = AlertEngine(<Zone>[lineZone()]);
      expect(
        engine.evaluate(
          fix(51.3330, 6.5630, restricted, quality: FixQuality.degraded),
        ),
        isNotNull,
      );
    });

    test('an unreliable fix warns only when the feature is very close', () {
      final engine = AlertEngine(<Zone>[lineZone()]);
      expect(
        engine.evaluate(fix(51.3330, 6.5600, restricted, quality: FixQuality.unreliable)),
        isNull, // ~243 m: too vague
      );
      final event = engine.evaluate(
        fix(51.3330, 6.5630, restricted, quality: FixQuality.unreliable),
      );
      expect(event?.stage, AlertStage.uncertain);
      expect(event?.message.title, 'LOCATION UNCERTAIN');
    });
  });

  group('AlertEngine — state machine', () {
    test('escalates through the stages as the rider approaches', () {
      final engine = AlertEngine(<Zone>[squareZone()]);
      expect(
        engine.evaluate(fix(51.3330, 6.5600, restricted))?.stage,
        AlertStage.earlyNoticeSent, // ~243 m
      );
      expect(
        engine.evaluate(fix(51.3330, 6.5615, restricted))?.stage,
        AlertStage.approachWarningSent, // ~139 m
      );
      expect(
        engine.evaluate(fix(51.3330, 6.5628, restricted))?.stage,
        AlertStage.immediateWarningSent, // ~14 m
      );
      expect(
        engine.evaluate(fix(51.3330, 6.5635, restricted))?.stage,
        AlertStage.possibleEntry, // inside the polygon
      );
    });

    test('a repeated same-stage fix is suppressed (no duplicates)', () {
      final engine = AlertEngine(<Zone>[squareZone()]);
      var count = 0;
      for (var i = 0; i < 8; i++) {
        final event = engine.evaluate(
          fix(51.3330, 6.5600, restricted.add(Duration(seconds: i))),
        );
        if (event != null) count++;
      }
      expect(count, 1);
    });

    test('moving away and returning re-arms the feature', () {
      final engine = AlertEngine(<Zone>[squareZone()]);
      expect(engine.evaluate(fix(51.3330, 6.5600, restricted)), isNotNull);
      // ~1.6 km away: clears the feature.
      expect(engine.evaluate(fix(51.3330, 6.5400, restricted)), isNull);
      expect(engine.evaluate(fix(51.3330, 6.5600, restricted)), isNotNull);
    });

    test('the same stage repeats only after the cooldown has elapsed', () {
      final engine = AlertEngine(<Zone>[squareZone()]);
      expect(engine.evaluate(fix(51.3330, 6.5600, restricted)), isNotNull);
      expect(
        engine.evaluate(
          fix(51.3330, 6.5600, restricted.add(const Duration(minutes: 1))),
        ),
        isNull,
      );
      expect(
        engine.evaluate(
          fix(51.3330, 6.5600, restricted.add(const Duration(minutes: 6))),
        ),
        isNotNull,
      );
    });

    test('reset clears history so the next fix warns again', () {
      final engine = AlertEngine(<Zone>[squareZone()]);
      expect(engine.evaluate(fix(51.3330, 6.5600, restricted)), isNotNull);
      expect(engine.evaluate(fix(51.3330, 6.5600, restricted)), isNull);
      engine.reset();
      expect(engine.evaluate(fix(51.3330, 6.5600, restricted)), isNotNull);
    });

    test('stageFor reports the tracked stage per feature', () {
      final engine = AlertEngine(<Zone>[squareZone()]);
      engine.evaluate(fix(51.3330, 6.5600, restricted));
      expect(engine.stageFor('sq'), AlertStage.earlyNoticeSent);
      expect(engine.stageFor('missing'), AlertStage.clear);
      engine.resetFeature('sq');
      expect(engine.stageFor('sq'), AlertStage.clear);
    });

    test('the de-duplication key binds pack version, feature and stage', () {
      final engine = AlertEngine(
        <Zone>[lineZone()],
        packVersion: 'DE-NW-KR@1.0.0',
      );
      final event = engine.evaluate(fix(51.3330, 6.5600, restricted));
      expect(event?.dedupeKey, 'DE-NW-KR@1.0.0|z|EARLY_NOTICE_SENT');
    });

    test('adjacent features are tracked independently', () {
      final engine = AlertEngine(<Zone>[
        lineZone(id: 'a', name: 'A', lon: 6.5635),
        lineZone(id: 'b', name: 'B', lon: 6.5700),
      ]);
      expect(engine.evaluate(fix(51.3330, 6.5630, restricted))?.featureId, 'a');
      expect(engine.evaluate(fix(51.3330, 6.5695, restricted))?.featureId, 'b');
    });

    test('a disabled stage never fires, closer stages still do', () {
      final engine = AlertEngine(
        <Zone>[lineZone()],
        enabledBands: <double>{AlertBand.immediate},
      );
      expect(engine.evaluate(fix(51.3330, 6.5600, restricted)), isNull); // 500 m off
      expect(engine.evaluate(fix(51.3330, 6.5610, restricted)), isNull); // 200 m off
      expect(engine.evaluate(fix(51.3330, 6.5630, restricted))?.band, 50);
    });

    test('no enabled stages means no alerts at all', () {
      final engine = AlertEngine(<Zone>[lineZone()], enabledBands: <double>{});
      expect(engine.evaluate(fix(51.3330, 6.5630, restricted)), isNull);
    });

    test('the MVP default wording never says "ahead"', () {
      final engine = AlertEngine(<Zone>[lineZone()], packVersion: 'v');
      final event = engine.evaluate(fix(51.3330, 6.5600, restricted));
      expect(event?.message.title, 'RESTRICTED ZONE NEARBY');
      expect(event?.message.body.toLowerCase(), isNot(contains('ahead')));
    });
  });

  group('Simulation scenario — end to end', () {
    test('the simulated ride alerts both demo zones across all three bands', () {
      final engine = AlertEngine(demoZones());
      final events = <AlertEvent>[];
      for (final point in buildSimRoute()) {
        final event = engine.evaluate(
          fix(point[0], point[1], restricted),
        );
        if (event != null) events.add(event);
      }
      expect(events, isNotEmpty);
      expect(
        events.map((event) => event.featureId).toSet(),
        containsAll(<String>{'sim-line', 'sim-plaza'}),
      );
      expect(
        events.map((event) => event.band).toSet(),
        containsAll(<double>{500.0, 200.0, 50.0}),
      );
      for (final event in events) {
        expect(event.distanceM, lessThanOrEqualTo(500));
      }
    });

    test('the simulated ride never repeats a de-duplication key', () {
      final engine = AlertEngine(demoZones());
      final keys = <String>[];
      for (final point in buildSimRoute()) {
        final event = engine.evaluate(fix(point[0], point[1], restricted));
        if (event != null) keys.add(event.dedupeKey);
      }
      expect(keys.toSet().length, keys.length);
    });

    test('the same ride produces zero alerts when cycling is permitted', () {
      final engine = AlertEngine(demoZones());
      var count = 0;
      for (final point in buildSimRoute()) {
        if (engine.evaluate(fix(point[0], point[1], permitted)) != null) count++;
      }
      expect(count, 0);
    });
  });

  group('AlertEngine — geometry-role eligibility (PRD §5.5)', () {
    Zone restrictedWithRole(String? role) => Zone.fromFeature({
          'properties': {
            'id': 'r',
            'name': 'R',
            'type': 'restricted',
            if (role != null) 'geometry_role': role,
          },
          'geometry': {
            'type': 'LineString',
            'coordinates': [
              [6.5635, 51.3324],
              [6.5635, 51.3336],
            ],
          },
        });

    test('a feature with no declared role is never alert-eligible', () {
      expect(AlertEngine.isAlertEligible(restrictedWithRole(null)), isFalse);
      final engine = AlertEngine(<Zone>[restrictedWithRole(null)]);
      expect(engine.evaluate(fix(51.3330, 6.5630, restricted)), isNull);
    });

    test('a reference centreline is not alert-eligible', () {
      final zone = restrictedWithRole('reference_centerline');
      expect(AlertEngine.isAlertEligible(zone), isFalse);
      final engine = AlertEngine(<Zone>[zone]);
      expect(engine.evaluate(fix(51.3330, 6.5630, restricted)), isNull);
    });

    test('legal corridors and legal areas are alert-eligible', () {
      expect(
        AlertEngine.isAlertEligible(restrictedWithRole('legal_corridor')),
        isTrue,
      );
      expect(
        AlertEngine.isAlertEligible(restrictedWithRole('legal_area')),
        isTrue,
      );
      final engine = AlertEngine(<Zone>[restrictedWithRole('legal_corridor')]);
      expect(engine.evaluate(fix(51.3330, 6.5630, restricted)), isNotNull);
    });

    test('an always-permitted area is never alert-eligible', () {
      final allowed = Zone.fromFeature({
        'properties': {
          'id': 'a',
          'name': 'A',
          'type': 'always_allowed',
          'geometry_role': 'legal_area',
        },
        'geometry': {
          'type': 'LineString',
          'coordinates': [
            [6.5635, 51.3324],
            [6.5635, 51.3336],
          ],
        },
      });
      expect(AlertEngine.isAlertEligible(allowed), isFalse);
    });
  });

  group('AlertEngine — direction wording gate (PRD §8.5)', () {
    test('the MVP never claims a direction, even when a caller asserts one', () {
      final engine = AlertEngine(<Zone>[lineZone()]);
      final event = engine.evaluate(
        fix(51.3330, 6.5600, restricted, directionTrusted: true),
      );
      expect(event?.directionTrusted, isFalse);
      expect(event?.message.title, 'RESTRICTED ZONE NEARBY');
      expect(event?.message.body.toLowerCase(), isNot(contains('ahead')));
    });

    test('a validated road match is the only way to reach "ahead" wording', () {
      final engine = AlertEngine(
        <Zone>[lineZone()],
        routeMatchingAvailable: true,
      );
      final event = engine.evaluate(
        fix(51.3330, 6.5600, restricted, directionTrusted: true),
      );
      expect(event?.directionTrusted, isTrue);
      expect(event?.message.title, 'PEDESTRIAN ZONE AHEAD');
    });
  });

  group('AlertEngine — spatial prefilter (PRD §5.8, §18)', () {
    test('the prefilter never changes a decision or a de-duplication key', () {
      final zones = manyZones(60);
      final indexed = AlertEngine(zones);
      final brute = AlertEngine(zones, prefilter: false);

      var events = 0;
      for (var i = 0; i <= 240; i++) {
        final lon = 6.40 + (i / 240) * 0.20;
        final a = indexed.evaluate(fix(51.3330, lon, restricted));
        final b = brute.evaluate(fix(51.3330, lon, restricted));
        expect(a?.dedupeKey, b?.dedupeKey);
        expect(a?.stage, b?.stage);
        expect(a?.distanceM, b?.distanceM);
        if (a != null) events++;
      }
      expect(events, greaterThan(0));
      expect(indexed.stageFor('z20'), brute.stageFor('z20'));
    });

    test('the prefilter evaluates far fewer features for a distant fix', () {
      final zones = manyZones(200);
      final indexed = AlertEngine(zones);
      final brute = AlertEngine(zones, prefilter: false);

      // ~18 km north of every corridor: nothing is in range. The features
      // span longitude 6.40–8.39, so the fix must be displaced in latitude,
      // not longitude, to be outside every bounding box.
      expect(indexed.evaluate(fix(51.50, 6.50, restricted)), isNull);
      expect(brute.evaluate(fix(51.50, 6.50, restricted)), isNull);

      expect(brute.evaluations, 200);
      expect(indexed.evaluations, lessThan(brute.evaluations));
    });
  });
}
