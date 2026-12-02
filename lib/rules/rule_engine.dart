import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../domain/geometry_role.dart';
import 'access_rule.dart';
import 'access_state.dart';
import 'rule_decision.dart';
import 'weekly_interval.dart';

/// Evaluates data-driven [AccessRule]s for a feature at an instant.
///
/// All schedule arithmetic is performed in the region's IANA timezone
/// (PRD §4.4) using the bundled timezone database, so daylight-saving changes
/// and the phone's own timezone cannot change the outcome. The engine is pure
/// and headless: it performs no I/O and holds no clock.
///
/// It never guesses a legal outcome. When no verified rule covers the feature,
/// or two verified rules of equal precedence disagree, it returns
/// [AccessState.unknown] and surfaces the reason (PRD §10.3).
class RuleEngine {
  RuleEngine({required List<AccessRule> rules, required this.regionTimezone})
      : rules = List<AccessRule>.unmodifiable(rules) {
    _initialiseTimeZones();
    try {
      _location = tz.getLocation(regionTimezone);
    } catch (error) {
      throw ArgumentError.value(regionTimezone, 'regionTimezone',
          'is not a known IANA timezone: $error');
    }
  }

  static bool _timeZonesReady = false;

  static void _initialiseTimeZones() {
    if (_timeZonesReady) return;
    tz_data.initializeTimeZones();
    _timeZonesReady = true;
  }

  final List<AccessRule> rules;
  final String regionTimezone;

  late final tz.Location _location;

  /// Only bicycle rules are considered in the MVP (PRD §15.3).
  static const String vehicleMode = 'bicycle';

  /// Evaluates the rules for a feature at a UTC instant.
  RuleDecision evaluate({
    String? featureId,
    FeatureClass? featureClass,
    required DateTime instantUtc,
  }) {
    final instant = instantUtc.toUtc();
    final civil = tz.TZDateTime.from(instant, _location);
    return _decide(
      featureId: featureId,
      featureClass: featureClass,
      instantUtc: instant,
      civil: civil,
    );
  }

  /// Evaluates the rules as if the region-local civil wall clock were
  /// [civilTime]. Intended for deterministic tests and for callers that have
  /// already converted an instant into region-local time.
  RuleDecision evaluateCivil({
    String? featureId,
    FeatureClass? featureClass,
    required DateTime civilTime,
  }) {
    final instant = tz.TZDateTime(
      _location,
      civilTime.year,
      civilTime.month,
      civilTime.day,
      civilTime.hour,
      civilTime.minute,
      civilTime.second,
    ).toUtc();
    return _decide(
      featureId: featureId,
      featureClass: featureClass,
      instantUtc: instant,
      civil: tz.TZDateTime.from(instant, _location),
    );
  }

  /// The next instant at which the access state could change, or null when no
  /// applicable verified rule has a future boundary (PRD §10.4).
  DateTime? nextTransitionUtc({
    String? featureId,
    FeatureClass? featureClass,
    required DateTime instantUtc,
  }) {
    final instant = instantUtc.toUtc();
    final civil = tz.TZDateTime.from(instant, _location);
    final applicable = _applicableVerified(featureId, featureClass, instant);
    return _nextBoundaryUtc(
      applicable.expand((r) => r.weeklyIntervals),
      civil,
      instant,
    );
  }

  /// The next instant at which a permitting window opens, or null. Used by the
  /// cycling-hours card to answer "permitted from when".
  DateTime? nextWindowOpeningUtc({
    String? featureId,
    FeatureClass? featureClass,
    required DateTime instantUtc,
  }) {
    final instant = instantUtc.toUtc();
    final civil = tz.TZDateTime.from(instant, _location);
    final openings = <WeeklyInterval>[
      for (final rule in _applicableVerified(featureId, featureClass, instant))
        if (rule.accessEffect == AccessEffect.permitted) ...rule.weeklyIntervals,
    ];
    return _nextBoundaryUtc(openings, civil, instant, startsOnly: true);
  }

  /// The region-local civil time of a UTC instant.
  DateTime civilTime(DateTime instantUtc) =>
      tz.TZDateTime.from(instantUtc.toUtc(), _location);

  // ---- internals -----------------------------------------------------------

  List<AccessRule> _applicableVerified(
    String? featureId,
    FeatureClass? featureClass,
    DateTime instantUtc,
  ) =>
      rules
          .where((r) =>
              r.vehicleMode == vehicleMode &&
              r.isVerified &&
              r.appliesTo(featureId: featureId, featureClass: featureClass) &&
              r.isEffectiveAt(instantUtc))
          .toList();

  RuleDecision _decide({
    required String? featureId,
    required FeatureClass? featureClass,
    required DateTime instantUtc,
    required tz.TZDateTime civil,
  }) {
    final localWeekday = civil.weekday;
    final localMinute = civil.hour * 60 + civil.minute;

    final selecting = rules
        .where((r) =>
            r.vehicleMode == vehicleMode &&
            !r.isRevoked &&
            r.appliesTo(featureId: featureId, featureClass: featureClass) &&
            r.isEffectiveAt(instantUtc))
        .toList();

    final firingVerified = <AccessRule>[];
    final firingUnverified = <AccessRule>[];
    for (final rule in selecting) {
      if (!rule.firesAt(localWeekday, localMinute)) continue;
      if (rule.isVerified) {
        firingVerified.add(rule);
      } else {
        firingUnverified.add(rule);
      }
    }

    if (firingVerified.isEmpty) {
      if (firingUnverified.isNotEmpty) {
        return RuleDecision(
          accessState: AccessState.unknown,
          regionTimezone: regionTimezone,
          localEvaluationTime: civil,
          explanationCode: ExplanationCode.ruleUnverified,
          featureId: featureId,
          sourceStatus: RuleStatus.unverified,
        );
      }
      return _baseDecision(
        featureId: featureId,
        featureClass: featureClass,
        instantUtc: instantUtc,
        civil: civil,
      );
    }

    final maxPriority =
        firingVerified.map((r) => r.priority).reduce((a, b) => a > b ? a : b);
    final top = firingVerified.where((r) => r.priority == maxPriority).toList();
    final effects = top.map((r) => r.accessEffect).toSet();

    if (effects.length > 1) {
      return RuleDecision(
        accessState: AccessState.unknown,
        regionTimezone: regionTimezone,
        localEvaluationTime: civil,
        explanationCode: ExplanationCode.conflictUnresolved,
        featureId: featureId,
        nextTransitionTimeUtc:
            _nextBoundaryUtc(top.expand((r) => r.weeklyIntervals), civil, instantUtc),
      );
    }

    top.sort((a, b) => a.ruleId.compareTo(b.ruleId));
    final rule = top.first;
    return RuleDecision(
      accessState: _stateForEffect(rule.accessEffect),
      ruleId: rule.ruleId,
      featureId: featureId,
      regionTimezone: regionTimezone,
      localEvaluationTime: civil,
      nextTransitionTimeUtc:
          _nextBoundaryUtc(top.expand((r) => r.weeklyIntervals), civil, instantUtc),
      sourceStatus: rule.status,
      explanationCode: _codeForEffect(rule.accessEffect),
    );
  }

  RuleDecision _baseDecision({
    required String? featureId,
    required FeatureClass? featureClass,
    required DateTime instantUtc,
    required tz.TZDateTime civil,
  }) {
    final (state, code) = switch (featureClass) {
      FeatureClass.restrictedArea ||
      FeatureClass.restrictedCorridor =>
        (AccessState.prohibited, ExplanationCode.baseRestriction),
      FeatureClass.alwaysPermittedArea =>
        (AccessState.permitted, ExplanationCode.basePermission),
      _ => (AccessState.unknown, ExplanationCode.noApplicableRule),
    };
    final applicable = _applicableVerified(featureId, featureClass, instantUtc);
    return RuleDecision(
      accessState: state,
      featureId: featureId,
      regionTimezone: regionTimezone,
      localEvaluationTime: civil,
      nextTransitionTimeUtc: state == AccessState.unknown
          ? null
          : _nextBoundaryUtc(
              applicable.expand((r) => r.weeklyIntervals), civil, instantUtc),
      explanationCode: code,
    );
  }

  static AccessState _stateForEffect(AccessEffect effect) => switch (effect) {
        AccessEffect.permitted => AccessState.permitted,
        AccessEffect.prohibited => AccessState.prohibited,
        AccessEffect.conditional => AccessState.conditional,
      };

  static ExplanationCode _codeForEffect(AccessEffect effect) => switch (effect) {
        AccessEffect.permitted => ExplanationCode.rulePermitted,
        AccessEffect.prohibited => ExplanationCode.ruleProhibited,
        AccessEffect.conditional => ExplanationCode.ruleConditional,
      };

  /// The earliest interval boundary strictly after the current instant, within
  /// the next eight days.
  ///
  /// A crossing-midnight interval ends on [WeeklyInterval.endWeekday]; a
  /// non-crossing interval starts and ends on the same weekday. Both the start
  /// and the end of each interval are boundaries; [startsOnly] limits the
  /// search to window openings.
  DateTime? _nextBoundaryUtc(
    Iterable<WeeklyInterval> intervals,
    DateTime civilNow,
    DateTime instantUtc, {
    bool startsOnly = false,
  }) {
    DateTime? best;
    for (final interval in intervals) {
      final boundaries = <({int weekday, int minute})>[
        (weekday: interval.startWeekday, minute: interval.startMinute),
        if (!startsOnly)
          (weekday: interval.endWeekday, minute: interval.endMinute),
      ];
      for (final boundary in boundaries) {
        for (var dayOffset = 0; dayOffset < 8; dayOffset++) {
          final candidate = tz.TZDateTime(
            _location,
            civilNow.year,
            civilNow.month,
            civilNow.day + dayOffset,
            boundary.minute ~/ 60,
            boundary.minute % 60,
          );
          if (candidate.weekday != boundary.weekday) continue;
          final candidateUtc = candidate.toUtc();
          if (!candidateUtc.isAfter(instantUtc)) continue;
          if (best == null || candidateUtc.isBefore(best)) best = candidateUtc;
        }
      }
    }
    return best;
  }
}
