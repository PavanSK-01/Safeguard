# ADR-010 — Per-feature alert state machine

- **Status:** Accepted (MVP scope)
- **Date:** 2026-11-30
- **PRD:** §11.1–11.5, §8.3, §8.5, Gate 5

## Context

The prototype evaluated each fix independently and emitted an alert whenever a
fix fell inside a distance band. It had a per-band cooldown but no concept of a
feature's alert *lifecycle*, no escalation, no re-arming, no quality gating and
no honest distinction between "ahead", "nearby" and "location uncertain". PRD
§11.3 requires an explicit state machine per feature, de-duplication by
`session + pack version + feature id + stage`, and re-arming only after the rider
has moved away.

## Options

1. **Stateless thresholds per fix**, with a global cooldown.
2. **Per-feature state machine**: one `AlertStage` per restricted feature, notify
   only on escalation or after the cooldown, re-arm once the rider is well clear.
3. **Notification-scheduler owned state** (let the platform deduplicate).

## Decision

Adopt **option 2**. The pure `AlertEngine` holds an in-memory
`Map<featureId, _FeatureAlertState>` and:

- separates the **band** (`AlertBand`, a distance) from the **stage**
  (`AlertStage`, a lifecycle position) from the **fix quality** (`FixQuality`,
  how trustworthy the position is);
- emits an `AlertEvent` only on an escalation in stage severity, or a repeat of
  the same stage once the cooldown has elapsed;
- clears a feature's state once the rider passes `trigger range + re-arm margin`,
  so a later approach warns again;
- gates warnings on fix quality (stale/unavailable never warn; unreliable warns
  only within the immediate band, with the location-uncertain wording);
- derives a deterministic de-duplication key `packVersion|featureId|stage`,
  which is also the notification id, so distinct feature/stage alerts never
  overwrite one another and a repeat never duplicates.

`AlertEvent` carries the rider-facing `ZoneAlertMessage`, so the state machine
owns both the decision and its wording inputs, and both are testable headlessly.

Option 1 cannot express escalation or re-arming and produces duplicate storms.
Option 3 puts the safety-critical decision behind an unobservable, untestable
platform API.

## Consequences

- The same kernel serves the live GPS pipeline and the desk simulator; both feed
  it an `AlertFix` and receive an `AlertEvent`.
- The engine keeps only a stage enum and a last-notified instant per feature, in
  RAM — no history, no coordinates (PRD §13).
- The notification layer becomes a thin, deterministic delivery layer
  (`notificationIdFor`, `clearZoneAlert`).
- The `passed` and `cooldown` stages are reserved for the UI/diagnostics work
  (Phase 5); leaving a feature currently re-arms it by clearing state.

## Verification

`test/alert_engine_test.dart` asserts escalation, de-duplication, hysteresis,
re-arming, cooldown repeat, per-feature tracking of adjacent zones, disabled
stages, quality gating, the three wordings and an end-to-end simulation run;
`test/location_filter_test.dart` covers `classify`; `test/notification_service_test.dart`
covers the deterministic id. Phase 3 is recorded in
`docs/audit/PHASE_3_ALERT_STATE_MACHINE.md`.
