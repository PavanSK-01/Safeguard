import '../domain/geometry_role.dart';
import 'access_state.dart';
import 'weekly_interval.dart';

/// Rule review status (PRD §10.1, §15.3).
///
/// Only [verified] rules may produce a definitive legal decision. [unverified]
/// rules are recorded but never drive an alert, and [revoked] rules are
/// ignored entirely.
enum RuleStatus {
  verified,
  unverified,
  revoked;

  String get wireName => name;

  static RuleStatus? fromWire(Object? value) {
    if (value is! String) return null;
    for (final status in RuleStatus.values) {
      if (status.name == value) return status;
    }
    return null;
  }
}

/// A data-driven access rule (PRD §10.1, §15.3).
///
/// Rules carry their own IDs, jurisdiction, effect, timezone, weekly intervals,
/// effective dates, priority and review status, so Krefeld's hours are never
/// hardcoded in a widget or a single weekday `if` statement.
class AccessRule {
  AccessRule({
    required this.ruleId,
    required this.accessEffect,
    required this.weeklyIntervals,
    this.jurisdictionId,
    this.appliesToFeatureIds = const <String>[],
    this.appliesToFeatureClasses = const <FeatureClass>[],
    this.vehicleMode = 'bicycle',
    this.timezoneId = 'UTC',
    this.effectiveFrom,
    this.effectiveTo,
    this.priority = 0,
    this.legalSourceIds = const <String>[],
    this.reviewedAt,
    this.status = RuleStatus.unverified,
  }) {
    if (weeklyIntervals.isEmpty) {
      throw ArgumentError.value(
          weeklyIntervals, 'weeklyIntervals', 'must not be empty');
    }
  }

  final String ruleId;
  final String? jurisdictionId;

  /// Feature IDs this rule applies to. Empty means "not selected by ID".
  final List<String> appliesToFeatureIds;

  /// Feature classes this rule applies to. Empty means "not selected by class".
  final List<FeatureClass> appliesToFeatureClasses;

  /// Vehicle mode. Only `bicycle` is meaningful for the MVP.
  final String vehicleMode;

  final AccessEffect accessEffect;

  /// IANA timezone the [weeklyIntervals] are expressed in (PRD §4.4).
  final String timezoneId;

  final List<WeeklyInterval> weeklyIntervals;

  /// Inclusive UTC lower bound of the rule's validity, or null for open-ended.
  final DateTime? effectiveFrom;

  /// Exclusive UTC upper bound of the rule's validity, or null for open-ended.
  final DateTime? effectiveTo;

  /// Higher priority wins when two rules fire (PRD §10.3).
  final int priority;

  final List<String> legalSourceIds;
  final DateTime? reviewedAt;
  final RuleStatus status;

  bool get isVerified => status == RuleStatus.verified;
  bool get isRevoked => status == RuleStatus.revoked;

  /// Whether this rule selects the given feature, by ID or by class.
  bool appliesTo({String? featureId, FeatureClass? featureClass}) {
    if (featureId != null && appliesToFeatureIds.contains(featureId)) return true;
    if (featureClass != null && appliesToFeatureClasses.contains(featureClass)) {
      return true;
    }
    return false;
  }

  /// Whether the rule is in force at [instantUtc] given its effective dates.
  bool isEffectiveAt(DateTime instantUtc) {
    final instant = instantUtc.toUtc();
    if (effectiveFrom != null && instant.isBefore(effectiveFrom!.toUtc())) {
      return false;
    }
    if (effectiveTo != null && !instant.isBefore(effectiveTo!.toUtc())) {
      return false;
    }
    return true;
  }

  /// Whether the rule's effect is in force at the given local civil time.
  bool firesAt(int localWeekday, int localMinute) {
    for (final interval in weeklyIntervals) {
      if (interval.covers(localWeekday, localMinute)) return true;
    }
    return false;
  }

  factory AccessRule.fromJson(Map<String, dynamic> json) {
    final effect = AccessEffect.fromWire(json['access_effect']);
    if (effect == null) {
      throw FormatException('Unknown access_effect "${json['access_effect']}"');
    }
    final status = RuleStatus.fromWire(json['status']) ?? RuleStatus.unverified;
    final intervals = (json['weekly_intervals'] as List? ?? const [])
        .map((e) => WeeklyInterval.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    final classes = (json['applies_to_feature_classes'] as List? ?? const [])
        .map((e) => FeatureClass.fromWire(e?.toString()))
        .whereType<FeatureClass>()
        .toList();
    return AccessRule(
      ruleId: '${json['rule_id']}',
      jurisdictionId: json['jurisdiction_id']?.toString(),
      appliesToFeatureIds:
          (json['applies_to_feature_ids'] as List? ?? const []).map((e) => e.toString()).toList(),
      appliesToFeatureClasses: classes,
      vehicleMode: json['vehicle_mode']?.toString() ?? 'bicycle',
      accessEffect: effect,
      timezoneId: json['timezone']?.toString() ?? 'UTC',
      weeklyIntervals: intervals,
      effectiveFrom: _parseUtc(json['effective_from']),
      effectiveTo: _parseUtc(json['effective_to']),
      priority: (json['priority'] as num?)?.toInt() ?? 0,
      legalSourceIds:
          (json['legal_source_ids'] as List? ?? const []).map((e) => e.toString()).toList(),
      reviewedAt: _parseUtc(json['reviewed_at']),
      status: status,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'rule_id': ruleId,
        'jurisdiction_id': jurisdictionId,
        'applies_to_feature_ids': appliesToFeatureIds,
        'applies_to_feature_classes':
            appliesToFeatureClasses.map((c) => c.wireName).toList(),
        'vehicle_mode': vehicleMode,
        'access_effect': accessEffect.wireName,
        'timezone': timezoneId,
        'weekly_intervals': weeklyIntervals.map((i) => i.toJson()).toList(),
        'effective_from': effectiveFrom?.toUtc().toIso8601String(),
        'effective_to': effectiveTo?.toUtc().toIso8601String(),
        'priority': priority,
        'legal_source_ids': legalSourceIds,
        'reviewed_at': reviewedAt?.toUtc().toIso8601String(),
        'status': status.wireName,
      };

  static DateTime? _parseUtc(Object? value) {
    if (value is! String || value.isEmpty) return null;
    return DateTime.parse(value).toUtc();
  }
}
