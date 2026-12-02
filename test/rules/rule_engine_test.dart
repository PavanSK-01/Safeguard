import 'package:flutter_test/flutter_test.dart';
import 'package:krefeld_rider_guard/domain/geometry_role.dart';
import 'package:krefeld_rider_guard/rules/access_rule.dart';
import 'package:krefeld_rider_guard/rules/access_state.dart';
import 'package:krefeld_rider_guard/rules/krefeld_rules.dart';
import 'package:krefeld_rider_guard/rules/rule_decision.dart';
import 'package:krefeld_rider_guard/rules/rule_engine.dart';
import 'package:krefeld_rider_guard/rules/rule_set.dart';
import 'package:krefeld_rider_guard/rules/weekly_interval.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

/// A UTC instant for the given Europe/Berlin civil wall clock, so the tests
/// assert the real region timezone rather than the runner's local timezone.
DateTime berlin(int year, int month, int day, [int hour = 0, int minute = 0]) =>
    tz.TZDateTime(tz.getLocation('Europe/Berlin'), year, month, day, hour, minute)
        .toUtc();

/// A UTC instant for an explicit IANA zone, used to prove zone handling.
DateTime inZone(String zone, int y, int m, int d, [int h = 0, int min = 0]) =>
    tz.TZDateTime(tz.getLocation(zone), y, m, d, h, min).toUtc();

void main() {
  setUpAll(tz_data.initializeTimeZones);

  final engine = KrefeldRules.engine;
  bool permitted(DateTime instant) => engine
      .evaluate(featureClass: FeatureClass.restrictedArea, instantUtc: instant)
      .cyclingPermitted;

  group('WeeklyInterval — crossing-midnight semantics', () {
    test('an ordinary evening window covers the evening and the next morning',
        () {
      final window = WeeklyInterval(
          startWeekday: DateTime.monday, startMinute: 19 * 60, endMinute: 9 * 60);
      expect(window.crossesMidnight, isTrue);
      expect(window.endWeekday, DateTime.tuesday);
      expect(window.covers(DateTime.monday, 19 * 60), isTrue);
      expect(window.covers(DateTime.monday, 23 * 60), isTrue);
      expect(window.covers(DateTime.tuesday, 5 * 60), isTrue);
      expect(window.covers(DateTime.tuesday, 9 * 60 - 1), isTrue);
      // End is exclusive, start is inclusive.
      expect(window.covers(DateTime.tuesday, 9 * 60), isFalse);
      expect(window.covers(DateTime.monday, 19 * 60 - 1), isFalse);
    });

    test('a Sunday window wraps onto Monday', () {
      final window = WeeklyInterval(
          startWeekday: DateTime.sunday, startMinute: 19 * 60, endMinute: 9 * 60);
      expect(window.endWeekday, DateTime.monday);
      expect(window.covers(DateTime.monday, 5 * 60), isTrue);
    });

    test('equal start and end is rejected (all-day is two intervals)', () {
      expect(
        () => WeeklyInterval(
            startWeekday: DateTime.monday, startMinute: 0, endMinute: 0),
        throwsArgumentError,
      );
    });

    test('wire round-trip preserves the interval', () {
      final window = WeeklyInterval(
          startWeekday: DateTime.thursday, startMinute: 21 * 60, endMinute: 9 * 60);
      final restored = WeeklyInterval.fromJson(window.toJson());
      expect(restored.startWeekday, DateTime.thursday);
      expect(restored.startMinute, 21 * 60);
      expect(restored.endMinute, 9 * 60);
      expect(window.label, 'Thu 21:00–09:00');
    });
  });

  group('Krefeld time windows — every weekday (PRD §17.1)', () {
    // 2026-07-06 is a Monday; a full mid-summer week, free of DST transitions.
    test('ordinary days permit 19:00→09:00 and prohibit the rest', () {
      final days = <DateTime>[
        DateTime(2026, 7, 6), // Monday
        DateTime(2026, 7, 7), // Tuesday
        DateTime(2026, 7, 8), // Wednesday
        DateTime(2026, 7, 10), // Friday
        DateTime(2026, 7, 11), // Saturday
        DateTime(2026, 7, 12), // Sunday
      ];
      for (final day in days) {
        final d = day.day, m = day.month, y = day.year;
        expect(permitted(berlin(y, m, d, 18, 59)), isFalse,
            reason: 'one minute before opening on ${day.weekday}');
        expect(permitted(berlin(y, m, d, 19, 0)), isTrue,
            reason: 'exact opening on ${day.weekday}');
        expect(permitted(berlin(y, m, d, 19, 1)), isTrue,
            reason: 'one minute after opening on ${day.weekday}');
        // The morning after: the window closes at 09:00 the next day.
        final next = day.add(const Duration(days: 1));
        expect(permitted(berlin(next.year, next.month, next.day, 8, 59)), isTrue,
            reason: 'one minute before close after ${day.weekday}');
        expect(permitted(berlin(next.year, next.month, next.day, 9, 0)), isFalse,
            reason: 'exact close after ${day.weekday}');
        expect(permitted(berlin(next.year, next.month, next.day, 9, 1)), isFalse,
            reason: 'one minute after close after ${day.weekday}');
      }
    });

    test('Thursday opens at 21:00, not 19:00', () {
      // 2026-07-09 is a Thursday.
      expect(permitted(berlin(2026, 7, 9, 18, 59)), isFalse);
      expect(permitted(berlin(2026, 7, 9, 19, 0)), isFalse,
          reason: 'Thursday daytime is still prohibited');
      expect(permitted(berlin(2026, 7, 9, 20, 59)), isFalse);
      expect(permitted(berlin(2026, 7, 9, 21, 0)), isTrue);
      expect(permitted(berlin(2026, 7, 9, 21, 1)), isTrue);
      // Friday 00:30 is still inside Thursday's window.
      expect(permitted(berlin(2026, 7, 10, 0, 30)), isTrue);
      // Friday morning close after the Thursday opening.
      expect(permitted(berlin(2026, 7, 10, 8, 59)), isTrue);
      expect(permitted(berlin(2026, 7, 10, 9, 0)), isFalse);
    });

    test('Friday 19:00 window resumes the ordinary schedule', () {
      expect(permitted(berlin(2026, 7, 10, 19, 0)), isTrue);
      expect(permitted(berlin(2026, 7, 11, 0, 30)), isTrue);
    });

    test('the window is a property of the region, not the runner timezone', () {
      // The same civil wall clock produces the same result whether it enters as
      // a UTC instant or via the explicit civil-time entry point.
      final viaInstant = engine.evaluate(
        featureClass: FeatureClass.restrictedArea,
        instantUtc: berlin(2026, 7, 9, 21, 0),
      );
      final viaCivil = engine.evaluateCivil(
        featureClass: FeatureClass.restrictedArea,
        civilTime: DateTime(2026, 7, 9, 21, 0),
      );
      expect(viaInstant.accessState, AccessState.permitted);
      expect(viaCivil.accessState, AccessState.permitted);
      expect(viaInstant.localEvaluationTime.hour, 21);
      expect(viaCivil.localEvaluationTime.hour, 21);
    });
  });

  group('Daylight-saving handling through Europe/Berlin (PRD §4.4, §17.1)', () {
    test('19:00 local is 17:00Z in summer and 18:00Z in winter', () {
      // Summer (CEST, UTC+2): Monday 2026-07-06 19:00 local = 17:00Z.
      expect(berlin(2026, 7, 6, 19, 0).hour, 17);
      expect(permitted(berlin(2026, 7, 6, 19, 0)), isTrue);
      // Winter (CET, UTC+1): Monday 2026-01-05 19:00 local = 18:00Z.
      expect(berlin(2026, 1, 5, 19, 0).hour, 18);
      expect(permitted(berlin(2026, 1, 5, 19, 0)), isTrue);
    });

    test('a fixed UTC clock hour shifts in and out of the window across DST',
        () {
      // Monday 17:00Z is exactly 19:00 local in summer → permitted.
      expect(permitted(DateTime.utc(2026, 7, 6, 17, 0)), isTrue);
      // The same 17:00Z in winter is 18:00 local → still prohibited.
      expect(permitted(DateTime.utc(2026, 1, 5, 17, 0)), isFalse);
      // ...and a summer 12:00Z is 14:00 local → prohibited (mid-afternoon).
      expect(permitted(DateTime.utc(2026, 7, 6, 12, 0)), isFalse);
    });

    test('the morning close is 09:00 local on both sides of a transition', () {
      // Close after Sunday 2026-03-29, the spring-forward night.
      expect(permitted(berlin(2026, 3, 30, 8, 59)), isTrue);
      expect(permitted(berlin(2026, 3, 30, 9, 0)), isFalse);
      // Close after Sunday 2026-10-25, the autumn fall-back night.
      expect(permitted(berlin(2026, 10, 26, 8, 59)), isTrue);
      expect(permitted(berlin(2026, 10, 26, 9, 0)), isFalse);
    });

    test('the region timezone is Europe/Berlin, not a fixed offset', () {
      expect(KrefeldRules.timezone, 'Europe/Berlin');
      expect(engine.regionTimezone, 'Europe/Berlin');
      // 2026-07-06 17:00Z is 19:00 in Berlin but 01:00 the next day in Shanghai;
      // only a zone-aware engine yields the Berlin answer.
      expect(inZone('Asia/Shanghai', 2026, 7, 7, 1, 0),
          equals(DateTime.utc(2026, 7, 6, 17, 0)));
    });
  });

  group('rule and source status are evaluated, never assumed', () {
    AccessRule window({required RuleStatus status, int priority = 0, String id = 'r'}) =>
        AccessRule(
          ruleId: id,
          appliesToFeatureClasses: const <FeatureClass>[
            FeatureClass.restrictedArea,
          ],
          accessEffect: AccessEffect.permitted,
          timezoneId: 'Europe/Berlin',
          weeklyIntervals: <WeeklyInterval>[
            WeeklyInterval(
                startWeekday: DateTime.monday,
                startMinute: 19 * 60,
                endMinute: 9 * 60),
          ],
          priority: priority,
          status: status,
        );

    RuleEngine engineWith(List<AccessRule> rules) =>
        RuleEngine(rules: rules, regionTimezone: 'Europe/Berlin');

    test('a verified rule firing yields a permitted, definitive decision', () {
      final decision = engineWith(<AccessRule>[window(status: RuleStatus.verified)])
          .evaluate(
              featureClass: FeatureClass.restrictedArea,
              instantUtc: berlin(2026, 7, 6, 20, 0));
      expect(decision.accessState, AccessState.permitted);
      expect(decision.explanationCode, ExplanationCode.rulePermitted);
      expect(decision.sourceStatus, RuleStatus.verified);
      expect(decision.isDefinitive, isTrue);
      expect(decision.ruleId, 'r');
    });

    test('an unverified rule never produces a legal decision', () {
      final decision =
          engineWith(<AccessRule>[window(status: RuleStatus.unverified)]).evaluate(
              featureClass: FeatureClass.restrictedArea,
              instantUtc: berlin(2026, 7, 6, 20, 0));
      expect(decision.accessState, AccessState.unknown);
      expect(decision.explanationCode, ExplanationCode.ruleUnverified);
      expect(decision.isDefinitive, isFalse);
    });

    test('a revoked rule is ignored and the base restriction stands', () {
      final decision =
          engineWith(<AccessRule>[window(status: RuleStatus.revoked)]).evaluate(
              featureClass: FeatureClass.restrictedArea,
              instantUtc: berlin(2026, 7, 6, 20, 0));
      expect(decision.accessState, AccessState.prohibited);
      expect(decision.explanationCode, ExplanationCode.baseRestriction);
    });

    test('without any applicable rule the class default applies', () {
      final empty = RuleEngine(rules: const <AccessRule>[], regionTimezone: 'Europe/Berlin');
      final restricted = empty.evaluate(
          featureClass: FeatureClass.restrictedArea,
          instantUtc: berlin(2026, 7, 6, 20, 0));
      expect(restricted.accessState, AccessState.prohibited);
      expect(restricted.explanationCode, ExplanationCode.baseRestriction);

      final always = empty.evaluate(
          featureClass: FeatureClass.alwaysPermittedArea,
          instantUtc: berlin(2026, 7, 6, 12, 0));
      expect(always.accessState, AccessState.permitted);
      expect(always.explanationCode, ExplanationCode.basePermission);

      final boundary = empty.evaluate(
          featureClass: FeatureClass.entryBoundary,
          instantUtc: berlin(2026, 7, 6, 12, 0));
      expect(boundary.accessState, AccessState.unknown);
      expect(boundary.explanationCode, ExplanationCode.noApplicableRule);
    });

    test('a rule outside its effective dates does not fire', () {
      final dated = AccessRule(
        ruleId: 'dated',
        appliesToFeatureClasses: const <FeatureClass>[FeatureClass.restrictedArea],
        accessEffect: AccessEffect.permitted,
        timezoneId: 'Europe/Berlin',
        weeklyIntervals: <WeeklyInterval>[
          WeeklyInterval(
              startWeekday: DateTime.monday, startMinute: 19 * 60, endMinute: 9 * 60),
        ],
        effectiveFrom: DateTime.utc(2027, 1, 1),
        status: RuleStatus.verified,
      );
      final decision = engineWith(<AccessRule>[dated]).evaluate(
          featureClass: FeatureClass.restrictedArea,
          instantUtc: berlin(2026, 7, 6, 20, 0));
      expect(decision.accessState, AccessState.prohibited);
      expect(decision.explanationCode, ExplanationCode.baseRestriction);
    });
  });

  group('conflicts are surfaced, not guessed (PRD §10.3)', () {
    AccessRule rule(String id, AccessEffect effect, int priority) => AccessRule(
          ruleId: id,
          appliesToFeatureClasses: const <FeatureClass>[FeatureClass.restrictedArea],
          accessEffect: effect,
          timezoneId: 'Europe/Berlin',
          weeklyIntervals: <WeeklyInterval>[
            WeeklyInterval(
                startWeekday: DateTime.monday,
                startMinute: 19 * 60,
                endMinute: 9 * 60),
          ],
          priority: priority,
          status: RuleStatus.verified,
        );

    test('equal-priority permitted vs prohibited is unknown', () {
      final engine = RuleEngine(
        rules: <AccessRule>[
          rule('a', AccessEffect.permitted, 50),
          rule('b', AccessEffect.prohibited, 50),
        ],
        regionTimezone: 'Europe/Berlin',
      );
      final decision = engine.evaluate(
          featureClass: FeatureClass.restrictedArea,
          instantUtc: berlin(2026, 7, 6, 20, 0));
      expect(decision.accessState, AccessState.unknown);
      expect(decision.explanationCode, ExplanationCode.conflictUnresolved);
      expect(decision.ruleId, isNull);
    });

    test('higher priority breaks a conflict deterministically', () {
      final engine = RuleEngine(
        rules: <AccessRule>[
          rule('low', AccessEffect.prohibited, 10),
          rule('high', AccessEffect.permitted, 100),
        ],
        regionTimezone: 'Europe/Berlin',
      );
      final decision = engine.evaluate(
          featureClass: FeatureClass.restrictedArea,
          instantUtc: berlin(2026, 7, 6, 20, 0));
      expect(decision.accessState, AccessState.permitted);
      expect(decision.ruleId, 'high');
    });

    test('agreeing equal-priority rules are not a conflict', () {
      final engine = RuleEngine(
        rules: <AccessRule>[
          rule('a', AccessEffect.permitted, 50),
          rule('b', AccessEffect.permitted, 50),
        ],
        regionTimezone: 'Europe/Berlin',
      );
      final decision = engine.evaluate(
          featureClass: FeatureClass.restrictedArea,
          instantUtc: berlin(2026, 7, 6, 20, 0));
      expect(decision.accessState, AccessState.permitted);
      // Tie broken deterministically by rule ID.
      expect(decision.ruleId, 'a');
    });
  });

  group('next transition and next opening', () {
    test('next transition after opening is the 09:00 close', () {
      final next = engine.nextTransitionUtc(
        featureClass: FeatureClass.restrictedArea,
        instantUtc: berlin(2026, 7, 6, 20, 0),
      );
      expect(next, isNotNull);
      expect(next, equals(berlin(2026, 7, 7, 9, 0)));
    });

    test('next opening from midday is 19:00 that day', () {
      final opening = engine.nextWindowOpeningUtc(
        featureClass: FeatureClass.restrictedArea,
        instantUtc: berlin(2026, 7, 6, 12, 0),
      );
      expect(opening, equals(berlin(2026, 7, 6, 19, 0)));
    });

    test('next opening from an ordinary midday before Thursday is 19:00',
        () {
      // Wednesday 2026-07-08 midday → Wednesday 19:00.
      final opening = engine.nextWindowOpeningUtc(
        featureClass: FeatureClass.restrictedArea,
        instantUtc: berlin(2026, 7, 8, 12, 0),
      );
      expect(opening, equals(berlin(2026, 7, 8, 19, 0)));
    });

    test('next opening on Thursday midday is 21:00, not 19:00', () {
      final opening = engine.nextWindowOpeningUtc(
        featureClass: FeatureClass.restrictedArea,
        instantUtc: berlin(2026, 7, 9, 12, 0),
      );
      expect(opening, equals(berlin(2026, 7, 9, 21, 0)));
    });

    test('a non-crossing interval transitions at its end, not the next week',
        () {
      final daytime = AccessRule(
        ruleId: 'daytime',
        appliesToFeatureClasses: const <FeatureClass>[
          FeatureClass.restrictedCorridor,
        ],
        accessEffect: AccessEffect.permitted,
        timezoneId: 'Europe/Berlin',
        weeklyIntervals: <WeeklyInterval>[
          WeeklyInterval(
              startWeekday: DateTime.monday,
              startMinute: 7 * 60,
              endMinute: 10 * 60),
        ],
        priority: 100,
        status: RuleStatus.verified,
      );
      final decision = RuleEngine(
        rules: <AccessRule>[daytime],
        regionTimezone: 'Europe/Berlin',
      ).evaluate(
          featureClass: FeatureClass.restrictedCorridor,
          instantUtc: berlin(2026, 7, 6, 8, 0));
      expect(decision.accessState, AccessState.permitted);
      // The window ends the same day at 10:00, not the following Monday.
      expect(decision.nextTransitionTimeUtc, equals(berlin(2026, 7, 6, 10, 0)));
    });
  });

  group('RuleSet — rules.json serialisation', () {
    test('the Krefeld rule set round-trips through JSON', () {
      final json = KrefeldRules.ruleSet.toJson();
      final restored = RuleSet.fromJson(json);
      expect(restored.regionId, KrefeldRules.regionId);
      expect(restored.timezone, 'Europe/Berlin');
      expect(restored.rules.length, 1);
      expect(restored.rules.single.ruleId, KrefeldRules.pedestrianWindowRuleId);
      expect(restored.rules.single.weeklyIntervals.length, 7);
      expect(restored.rules.single.isVerified, isTrue);
    });

    test('a rule set missing region_id is rejected', () {
      expect(
        () => RuleSet.fromJson(<String, dynamic>{'timezone': 'Europe/Berlin', 'rules': []}),
        throwsFormatException,
      );
    });

    test('an access rule with no intervals is rejected', () {
      expect(
        () => AccessRule(
          ruleId: 'x',
          accessEffect: AccessEffect.permitted,
          weeklyIntervals: const <WeeklyInterval>[],
        ),
        throwsArgumentError,
      );
    });
  });
}
