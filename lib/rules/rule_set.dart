import 'access_rule.dart';
import 'rule_engine.dart';

/// A set of rules for one region, as carried in a regional package's
/// `rules.json` (PRD §6.3, §10.1).
///
/// Rules are data: this class is the in-memory representation of that data and
/// is JSON-serialisable, so the same rules can be authored in the pack, parsed,
/// validated and evaluated without recompiling the app.
class RuleSet {
  RuleSet({
    required this.regionId,
    required this.timezone,
    required this.rules,
    this.schemaVersion,
  });

  final String regionId;

  /// IANA timezone all schedules are expressed in (PRD §4.4).
  final String timezone;

  final String? schemaVersion;
  final List<AccessRule> rules;

  RuleEngine buildEngine() =>
      RuleEngine(rules: rules, regionTimezone: timezone);

  factory RuleSet.fromJson(Map<String, dynamic> json) {
    final regionId = json['region_id']?.toString();
    final timezone = json['timezone']?.toString();
    if (regionId == null || regionId.isEmpty) {
      throw const FormatException('rules.json is missing region_id');
    }
    if (timezone == null || timezone.isEmpty) {
      throw const FormatException('rules.json is missing timezone');
    }
    final rawRules = json['rules'];
    if (rawRules is! List) {
      throw const FormatException('rules.json is missing the rules array');
    }
    return RuleSet(
      regionId: regionId,
      timezone: timezone,
      schemaVersion: json['schema_version']?.toString(),
      rules: rawRules
          .map((e) => AccessRule.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'schema_version': schemaVersion,
        'region_id': regionId,
        'timezone': timezone,
        'rules': rules.map((r) => r.toJson()).toList(),
      };
}
