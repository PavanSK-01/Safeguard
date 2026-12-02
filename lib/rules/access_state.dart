/// Access effects and evaluated access states for the rules engine.
///
/// These mirror PRD §10.1 (the effect a rule *declares*) and §10.2 (the state
/// the engine *returns*). They are deliberately separate: a rule declares
/// `permitted` / `prohibited` / `conditional`, while an evaluation can also be
/// `unknown` when no verified rule covers the feature or when two rules
/// conflict.
library;

/// The effect an [AccessRule] declares (PRD §10.1 `accessEffect`).
enum AccessEffect {
  permitted,
  prohibited,
  conditional;

  String get wireName => name;

  static AccessEffect? fromWire(Object? value) {
    if (value is! String) return null;
    for (final effect in AccessEffect.values) {
      if (effect.name == value) return effect;
    }
    return null;
  }
}

/// The evaluated access state for a feature at an instant (PRD §10.2
/// `accessState`).
///
/// [unknown] is a first-class result: the engine never guesses a legal outcome
/// when the data does not support one (PRD §10.3).
enum AccessState {
  permitted,
  prohibited,
  conditional,
  unknown;

  String get wireName => name;

  /// Whether cycling is definitively permitted in the evaluated feature.
  bool get isPermitted => this == AccessState.permitted;
}
