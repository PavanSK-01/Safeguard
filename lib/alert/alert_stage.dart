/// The explicit per-feature alert lifecycle (PRD §11.3).
///
/// The engine tracks one of these per restricted feature; a notification is
/// only emitted on an escalation or after the rider has moved away and
/// re-approached. The names carry the `…_SENT` suffix used by the PRD for the
/// "already notified" states.
enum AlertStage {
  /// No warning is due: the feature is far, or cycling is currently permitted.
  clear,

  /// The 500 m early-notice stage has been sent.
  earlyNoticeSent,

  /// The 200 m approach-warning stage has been sent.
  approachWarningSent,

  /// The 50 m immediate-proximity stage has been sent.
  immediateWarningSent,

  /// The rider is inside (or on) the restricted feature.
  possibleEntry,

  /// The rider has passed the feature and moved away.
  passed,

  /// The position is too uncertain to send a precise warning.
  uncertain,

  /// The same stage is being suppressed to avoid repeating notifications.
  cooldown;

  /// Stable wire name used in diagnostics and tests.
  String get wireName => switch (this) {
        AlertStage.clear => 'CLEAR',
        AlertStage.earlyNoticeSent => 'EARLY_NOTICE_SENT',
        AlertStage.approachWarningSent => 'APPROACH_WARNING_SENT',
        AlertStage.immediateWarningSent => 'IMMEDIATE_WARNING_SENT',
        AlertStage.possibleEntry => 'POSSIBLE_ENTRY',
        AlertStage.passed => 'PASSED',
        AlertStage.uncertain => 'UNCERTAIN',
        AlertStage.cooldown => 'COOLDOWN',
      };

  /// Monotonic severity used for escalation comparisons; higher is closer /
  /// more urgent. Non-warning states share a severity of zero.
  int get severity => switch (this) {
        AlertStage.clear => 0,
        AlertStage.passed => 0,
        AlertStage.cooldown => 0,
        AlertStage.earlyNoticeSent => 1,
        AlertStage.approachWarningSent => 2,
        AlertStage.immediateWarningSent => 3,
        AlertStage.uncertain => 3,
        AlertStage.possibleEntry => 4,
      };

  static AlertStage? fromWire(String? value) {
    if (value == null) return null;
    for (final stage in AlertStage.values) {
      if (stage.wireName == value) return stage;
    }
    return null;
  }
}

/// App-level location-quality categories (PRD §8.3).
///
/// These are engineering thresholds, not statistical guarantees: Android and
/// iOS report accuracy with different meanings, so the categories are assigned
/// by the platform adapter and kept conservative here.
enum FixQuality {
  /// Trustworthy for a precise, rounded distance.
  good,

  /// Coarse but usable; distances are stated as approximate.
  degraded,

  /// Too uncertain for a precise distance — only a cautious nearby warning.
  unreliable,

  /// The fix is too old to use.
  stale,

  /// No usable fix at all.
  unavailable;

  String get wireName => switch (this) {
        FixQuality.good => 'GOOD',
        FixQuality.degraded => 'DEGRADED',
        FixQuality.unreliable => 'UNRELIABLE',
        FixQuality.stale => 'STALE',
        FixQuality.unavailable => 'UNAVAILABLE',
      };

  /// Whether a metre-level distance may be shown for this quality (PRD §8.3).
  bool get allowsPreciseDistance => this == FixQuality.good;

  /// Whether any warning may be raised at all. Stale or missing fixes never
  /// raise a proximity warning.
  bool get allowsWarning =>
      this == FixQuality.good ||
      this == FixQuality.degraded ||
      this == FixQuality.unreliable;

  static FixQuality? fromWire(String? value) {
    if (value == null) return null;
    for (final quality in FixQuality.values) {
      if (quality.wireName == value) return quality;
    }
    return null;
  }
}
