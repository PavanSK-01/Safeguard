import '../domain/geometry_role.dart';
import '../domain/region.dart';
import 'access_rule.dart';
import 'access_state.dart';
import 'rule_engine.dart';
import 'rule_set.dart';
import 'weekly_interval.dart';

/// The Krefeld region and its access rules, expressed as data (PRD §4, §6).
///
/// The schedule itself comes from the published cycling-permission ordinance as
/// captured in RG-PRD-001 §4.4: cycling is permitted in the listed pedestrian
/// areas from 19:00 to 09:00 the following morning, except on Thursdays, when
/// the window opens at 21:00. Each evening's permission is a single interval
/// that crosses midnight; it is deliberately **not** modelled as independent
/// daily booleans (PRD §15.3).
///
/// This class is the single source of truth for the Krefeld schedule. A later
/// phase emits the identical data as `rules.json` inside the regional package;
/// [RuleSet.toJson] already produces that representation.
class KrefeldRules {
  const KrefeldRules._();

  static const String regionId = 'DE-NW-KR';
  static const String jurisdictionId = 'DE-NW-KR-CITY';
  static const String timezone = 'Europe/Berlin';
  static const String schemaVersion = '1.0.0';

  static const int _ordinaryOpenMinute = 19 * 60; // 19:00
  static const int _thursdayOpenMinute = 21 * 60; // 21:00
  static const int _closeMinute = 9 * 60; // 09:00 next morning

  /// The rule ID for the pedestrian-area cycling window.
  static const String pedestrianWindowRuleId =
      'de-nw-kr-bicycle-permitted-window';

  /// Every evening's permission window, as a single cross-midnight interval.
  static List<WeeklyInterval> get permittedWindows => <WeeklyInterval>[
        for (final weekday in <int>[
          DateTime.monday,
          DateTime.tuesday,
          DateTime.wednesday,
          DateTime.friday,
          DateTime.saturday,
          DateTime.sunday,
        ])
          WeeklyInterval(
            startWeekday: weekday,
            startMinute: _ordinaryOpenMinute,
            endMinute: _closeMinute,
          ),
        WeeklyInterval(
          startWeekday: DateTime.thursday,
          startMinute: _thursdayOpenMinute,
          endMinute: _closeMinute,
        ),
      ];

  /// The Krefeld pedestrian-area cycling rule.
  ///
  /// The rule grants `permitted` during the evening/overnight window. Outside
  /// that window the feature's own class default applies, which for a
  /// restricted pedestrian area is `prohibited`.
  static AccessRule get pedestrianWindowRule => AccessRule(
        ruleId: pedestrianWindowRuleId,
        jurisdictionId: jurisdictionId,
        appliesToFeatureClasses: const <FeatureClass>[
          FeatureClass.restrictedArea,
          FeatureClass.restrictedCorridor,
        ],
        vehicleMode: 'bicycle',
        accessEffect: AccessEffect.permitted,
        timezoneId: timezone,
        weeklyIntervals: permittedWindows,
        priority: 100,
        legalSourceIds: const <String>['rg-prd-001-4-4'],
        status: RuleStatus.verified,
      );

  static RuleSet get ruleSet => RuleSet(
        regionId: regionId,
        timezone: timezone,
        schemaVersion: schemaVersion,
        rules: <AccessRule>[pedestrianWindowRule],
      );

  /// The single shared engine for the Krefeld rules.
  static final RuleEngine engine = ruleSet.buildEngine();

  /// The Krefeld region record.
  ///
  /// The status is `pending_review`: the time rule is verified against the
  /// ordinance schedule, but the geographic features are not, so live Krefeld
  /// zone alerts remain disabled (PRD Gate 3).
  static final Region region = Region(
    regionId: regionId,
    countryCode: 'DE',
    displayName: 'Krefeld',
    timezone: timezone,
    packageVersion: '0.1.0',
    schemaVersion: schemaVersion,
    status: RegionStatus.pendingReview,
    sourceIds: const <String>['rg-prd-001-4-4'],
  );
}
