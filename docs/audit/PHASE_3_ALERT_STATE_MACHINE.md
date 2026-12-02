# Phase 3 — Alert state machine, wording, uncertainty and privacy

**Document:** RG-AUDIT-004
**Date:** 2026-11-30
**Scope:** The per-feature alert state machine, the rider-facing warning
wording, the location-quality (uncertainty) model, the notification
de-duplication contract, and their tests.
**PRD reference:** RG-PRD-001 v1.0, §8.2–8.6, §11.1–11.5, §13.1–13.5,
§17.5–17.7.

This document records what was actually built and measured. Every claim is
traceable to a file in this repository and to a command that was run.

## 1. What Phase 3 requires

| Requirement (PRD) | Status |
| --- | --- |
| An explicit per-feature alert lifecycle with de-duplication (§11.3) | ✅ `AlertStage` + `AlertEngine` state machine |
| Escalation as the rider approaches; suppression of repeats | ✅ severity ordering, cooldown, hysteresis |
| Re-arming after the rider moves away and returns (§11.3) | ✅ re-arm margin clears the feature state |
| Wording never says "ahead" without a validated match (§8.5, §11.2) | ✅ `buildZoneAlertMessage` branches on `directionTrusted` |
| Wording never claims the rider is safe | ✅ asserted by test |
| A location-uncertainty model (§8.3) | ✅ `FixQuality` + `LocationFilter.classify` |
| Deterministic, non-colliding notification ids (§11.3) | ✅ `NotificationService.notificationIdFor` |
| No central record of travel; no coordinates in logs/analytics (§13) | ✅ see §5 |

## 2. The alert module (`lib/alert/`)

| File | Responsibility |
| --- | --- |
| `alert_band.dart` | `AlertBand` — the 50 / 200 / 500 m warning distances, band lookup and non-colour labels. Extracted from the engine so the band definition is stable. |
| `alert_stage.dart` | `AlertStage` — the per-feature lifecycle (clear, early/approach/immediate-notice-sent, possible-entry, passed, uncertain, cooldown) with a severity ordering and wire names. `FixQuality` — app-level location quality (good / degraded / unreliable / stale / unavailable). |
| `alert_event.dart` | `AlertEvent` — the output of the engine: feature identity, stage, distance, band, fix quality, direction trust, the rider-facing message and the de-duplication key. No platform types. |
| `alert_messages.dart` | `buildZoneAlertMessage` — pure wording builder; `limitedDataMessage`. |
| `alert_engine.dart` | `AlertFix` (input) and `AlertEngine` — the pure decision kernel. Re-exports `alert_band.dart` for existing importers. |

`AlertEngine` holds no clock, opens no I/O and knows nothing about GPS or
notifications, so the desk simulator and the live pipeline both drive the same
kernel.

## 3. State-machine semantics (§11.3)

For each restricted feature the engine tracks one `AlertStage`.

- **Bands are independent.** A warning fires only if its band is enabled in
  settings; turning off the 500 m stage never disables the 200 m or 50 m stage.
  Entry into a feature is always reported, regardless of band settings.
- **Horizon.** A feature beyond the trigger range never warns. Once the rider is
  beyond the trigger range plus the re-arm margin, the feature's state is
  forgotten so a later approach can warn again.
- **Escalation.** A new notification is emitted only when the stage severity
  increases (clear → early → approach → immediate → possible-entry).
- **De-duplication.** A repeated fix at the same stage does not notify again
  until the cooldown has elapsed; the de-duplication key is
  `packVersion|featureId|stage`, which is also the deterministic notification id.
- **Hysteresis.** Because state is per feature and only escalations notify, a
  continuous approach produces one notification per stage, not one per fix.
- **Quality gating.** `stale` and `unavailable` fixes never warn. An
  `unreliable` fix only warns when the feature is within
  `immediate + locationMargin`, and its wording is the location-uncertain one.
- **Access-window gating.** The engine never warns while cycling is permitted
  at that instant (the Phase 2 rules engine decides this).

A defect was found and fixed while testing: a feature between the trigger range
and the re-arm margin was still selected as the nearest feature and could warn
*beyond* the configured horizon (it warned at ~590 m with a 500 m horizon). The
loop now skips any feature beyond the trigger range and only clears state beyond
the re-arm margin. `test/alert_engine_test.dart` covers it ("a feature just past
the horizon does not warn").

## 4. Uncertainty and wording (§8.3, §8.5, §11.2)

`LocationFilter.classify` maps a platform accuracy and fix age to a
`FixQuality` (engineering thresholds, not statistical guarantees):
≤ 25 m `good`, ≤ 50 m `degraded`, ≤ 80 m `unreliable`, older than 30 s `stale`,
non-positive `unavailable`. Only `good` allows a metre-level (10 m step)
distance; coarser qualities round to 50 m.

`buildZoneAlertMessage` has exactly three wordings, chosen by what the app knows:

| Situation | Title | Treatment |
| --- | --- | --- |
| No validated road match (MVP default) | `RESTRICTED ZONE NEARBY` | "… m from the mapped boundary. Direction is uncertain." |
| Trusted direction | `PEDESTRIAN ZONE AHEAD` | "… m along your matched route." |
| Uncertain position | `LOCATION UNCERTAIN` | no distance, no feature name |

`directionTrusted` is `false` in the MVP because there is no road graph
(ADR-008), so the app never says "ahead". No wording asserts safety.

## 5. Privacy (§13)

- The engine keeps only a stage enum and a last-notified instant per feature, in
  RAM, for the life of the engine instance; `reset()` clears it.
- The monitoring controller keeps the most recent fix in memory for the status
  display only. No location history is written to disk.
- Notification bodies carry a feature name and a rounded distance; they contain
  no coordinates.
- The debug-only diagnostics panel prints the last position for the
  background-location spike; it is behind `kDebugMode`, never shipped, never
  logged and never persisted.
- There is no analytics, crash-coordinate upload, account or central record of
  travel.

## 6. Refactors

| File | Change |
| --- | --- |
| `lib/services/location_filter.dart` | Added `classify()` returning `FixQuality`; `check()` unchanged. |
| `lib/services/notification_service.dart` | `showZoneAlert` now takes an `AlertEvent`; added the pure `notificationIdFor()` and `clearZoneAlert()`; the fixed early/approach/immediate ids are gone. |
| `lib/services/monitoring_controller.dart` | `_evaluate` builds an `AlertFix` with the classified quality; the last alert key is remembered and its notification cleared on `stop()`. |
| `lib/screens/simulation_screen.dart` | Drives the engine with `AlertFix` and logs the stage; the "clocked time" modes are UTC instants so they stay valid across daylight saving. |

`AlertBand` moved to its own file but is re-exported by `alert_engine.dart`, so
`AppSettings` and the settings sheet keep working unchanged.

## 7. Tests

| File | Tests | Coverage |
| --- | --- | --- |
| `test/alert_engine_test.dart` | rewritten | Band thresholds and labels; stage severity and wire round-trips; `FixQuality` gating; the three wordings (no "ahead" without direction, no distance/name when uncertain, 10 m vs 50 m rounding, never "safe"); access-window gating; horizon and a regression for the just-past-horizon case; stale/unavailable/unreliable gating; escalation, de-duplication, re-arm, cooldown repeat, per-feature reset, per-feature tracking of adjacent zones, disabled stages and no-enabled-stages; the de-duplication key; and an end-to-end simulation run asserting both demo zones, all three bands, bound distances and no repeated key. |
| `test/location_filter_test.dart` | +3 | `classify()` mapping for unavailable, stale and the good / degraded / unreliable accuracy boundaries. |
| `test/notification_service_test.dart` | new | `notificationIdFor` is deterministic, collision-free across distinct keys and a non-negative 31-bit integer. |

## 8. Build and test baseline (measured)

Environment: Flutter 3.35.3 stable, Dart 3.9.2, Windows.

| Command | Result |
| --- | --- |
| `flutter analyze` | **No issues found.** |
| `flutter test` | **193 / 193 pass** (was 165 before Phase 3; +28). |

## 9. Blockers and remaining work

- **The data gate remains open.** `assets/krefeld_zones.geojson` is empty by
  design, so live Krefeld alerts stay disabled (Gate 3).
- **`directionTrusted` is always false** until map matching exists (ADR-008);
  the "ahead" wording is therefore unreachable in the MVP by design.
- **The trigger margins are zero by default.** `locationMarginM` and
  `geometryMarginM` exist so speed- and accuracy-derived margins can be added
  (§8.4) but are not yet calibrated from measured data.
- **The `SpatialIndex` is still not wired into the alert hot path**; the engine
  compares against every feature. Correctness is unaffected at the current count.
- **`AlertStage.passed` and `cooldown` are not yet used as states** — leaving a
  feature re-arms it by clearing state rather than transitioning to `passed`.
  The enum reserves them for the UI/diagnostics work (Phase 5).
- **The `RuleDecision` detail** (explanation code, deciding rule, next
  transition) is still not surfaced in the warning; only the permitted/prohibited
  boolean is consumed.

## 10. Verdict

The alert state machine, wording, uncertainty model and privacy constraints are
implemented and tested; the build is green at 193 tests. This completes the
Phase 3 engineering work. Gate 3 (the regional data gate) remains open and is
unaffected by Phase 3.
