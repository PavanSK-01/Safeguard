import 'access_state.dart';
import 'access_rule.dart';

/// Why the engine reached a decision (PRD §10.2 `explanation code`).
///
/// The code is stable and machine-readable; the UI may map it to localised
/// text. It always distinguishes a positive rule decision from a fallback.
enum ExplanationCode {
  /// The feature class default applies: restricted by default, no rule fired.
  baseRestriction,

  /// The feature class default applies: always permitted by default.
  basePermission,

  /// A verified rule with effect `permitted` fired.
  rulePermitted,

  /// A verified rule with effect `prohibited` fired.
  ruleProhibited,

  /// A verified rule with effect `conditional` fired.
  ruleConditional,

  /// No rule selects this feature and no default applies.
  noApplicableRule,

  /// Only unverified rules cover this feature, so no legal decision is made.
  ruleUnverified,

  /// Two rules of equal precedence conflict; the outcome is unresolved.
  conflictUnresolved;

  String get wireName => switch (this) {
        ExplanationCode.baseRestriction => 'base_restriction',
        ExplanationCode.basePermission => 'base_permission',
        ExplanationCode.rulePermitted => 'rule_permitted',
        ExplanationCode.ruleProhibited => 'rule_prohibited',
        ExplanationCode.ruleConditional => 'rule_conditional',
        ExplanationCode.noApplicableRule => 'no_applicable_rule',
        ExplanationCode.ruleUnverified => 'rule_unverified',
        ExplanationCode.conflictUnresolved => 'conflict_unresolved',
      };
}

/// The structured result of evaluating the rules for one feature at one instant
/// (PRD §10.2).
class RuleDecision {
  const RuleDecision({
    required this.accessState,
    required this.regionTimezone,
    required this.localEvaluationTime,
    required this.explanationCode,
    this.ruleId,
    this.featureId,
    this.nextTransitionTimeUtc,
    this.sourceStatus,
  });

  final AccessState accessState;

  /// The rule that determined the decision, or null when the base default did.
  final String? ruleId;

  final String? featureId;

  /// The region's IANA timezone used for the evaluation (PRD §4.4).
  final String regionTimezone;

  /// The evaluation instant as region-local civil time.
  final DateTime localEvaluationTime;

  /// The next instant at which this feature's access state changes, or null
  /// when no applicable rule has a future boundary.
  final DateTime? nextTransitionTimeUtc;

  /// Review status of the deciding rule, when a rule decided.
  final RuleStatus? sourceStatus;

  final ExplanationCode explanationCode;

  bool get cyclingPermitted => accessState.isPermitted;

  /// True when the decision rests on verified data rather than a default or an
  /// unresolved conflict.
  bool get isDefinitive =>
      explanationCode != ExplanationCode.conflictUnresolved &&
      explanationCode != ExplanationCode.ruleUnverified &&
      explanationCode != ExplanationCode.noApplicableRule;

  @override
  String toString() =>
      'RuleDecision(${accessState.wireName}, ${explanationCode.wireName}, '
      'rule: $ruleId)';
}
