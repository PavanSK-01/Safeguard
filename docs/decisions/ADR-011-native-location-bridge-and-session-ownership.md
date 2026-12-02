# ADR-011 — Native location bridge protocol and session ownership

- **Status:** Accepted
- **Date:** 2026-12-02
- **PRD:** §12.1, §12.2, §12.3, §12.4, §12.6
- **Supersedes (in part):** ADR-003 baseline choice of a plugin-only acquisition path
- **Related:** ADR-004 (Dart evaluator stays authoritative), RG-DOC-BG-001

## Context

Phase 4 required a native Android and iOS acquisition layer that keeps
monitoring alive while the Flutter interface is closed or the screen is locked,
without duplicating the geospatial, rules or alert logic that already exists in
pure Dart. ADR-003 selected the `geolocator` plugin as the baseline; the Phase 4
requirements, and the measured need to own the foreground-service lifecycle and
the permission/refusal behaviour exactly, make that baseline insufficient on its
own. A single, explicit Flutter↔native contract is now needed so both platforms
behave identically and the platform-independent Dart layers do not change.

The relevant requirements are:

- A platform-independent `LocationProvider` abstraction (PRD §12.2).
- An Android location-typed foreground service with a truthful persistent
  notification and honest refusal when the OS forbids a background start
  (PRD §12.3).
- An iOS Core Location session that requests When In Use first, Always only for
  background, and reports suspension instead of hiding it (PRD §12.4).
- Exactly one monitoring session, never a duplicate when the Flutter interface
  is opened or closed (Phase 4 §C).
- No travel history stored or transmitted (PRD §13).

## Options

1. **Plugin-only acquisition** (ADR-003 baseline) — `geolocator` with
   foreground/background configuration.
2. **One native bridge per platform** implementing a shared channel contract.
3. **Two divergent native implementations** with platform-specific semantics.

## Decision

Adopt **option 2**: one thin channel contract, implemented once in Kotlin and
once in Swift, and consumed by a single Dart class.

**The contract** (asserted by `test/native_location_provider_test.dart`):

- `MethodChannel "de.krefeld.rider_guard/location"` —
  `isServiceEnabled`, `checkPermission`, `requestPermission`, `openLocationSettings`,
  `sessionActive`, `startSession`, `applyPolicy`, `stopSession`, `diagnostics`.
- `EventChannel "de.krefeld.rider_guard/location_fixes"` — one map per fix,
  timestamped with the sensor sample time, never the delivery time.
- `EventChannel "de.krefeld.rider_guard/location_session"` — the current session
  state, replayed to a listener that attaches late.
- Permission strings: `always`, `whileInUse`, `deniedForever`, `notDetermined`;
  any other value is treated as `denied`.

**Session ownership is on the platform, not in the widget tree.**

- `startSession` is idempotent. On Android the process-scoped `LocationEngine`
  holds the state and `startForegroundService` reaches the same service
  instance; on iOS a single `CLLocationManager` delegate owns the session.
- `LocationProvider.dispose()` detaches listeners and **never** calls
  `stopSession()`.
- On start-up the controller reconciles with `diagnostics()`: if the session is
  already active it re-attaches instead of starting a second one. Only the
  explicit, user-visible **Stop monitoring** action ends a session.

**The Dart evaluator remains authoritative (preserves ADR-004).** The native
layer acquires fixes and reports lifecycle and permission state; it evaluates no
geometry, no rule and no alert. `lib/domain/`, `lib/rules/` and `lib/alert/`
carry no platform imports.

**The native layer holds no coordinates.** Android keeps a single
`lastFixAtMs` timestamp, a fix counter and the session state. iOS keeps the same
in-memory counters. Neither writes a file, database or analytics event, and the
diagnostics map contains no coordinate.

**Battery and quality policy is decided in Dart** (PRD §12.6) and pushed only
when its identity changes, so the native cadence cannot thrash. Three discrete
policies exist (moving near, moving far, stationary).

## Consequences

- Both native bridges must be kept in sync whenever the contract changes; the
  Dart contract test fails if they drift.
- The `geolocator`-based `PluginLocationProvider` is retained as the desktop and
  widget-test implementation and as the behavioural reference the native bridge
  must match, so the app still runs where the native bridge is absent.
- The foreground-service refusal path is explicit: if the OS forbids a
  background foreground-start, the Android service stops and reports the reason
  rather than running dishonestly and being killed silently.
- iOS suspension is surfaced as `suspended`, never as success. No uninterrupted
  operation is promised.

## Verification

- `test/native_location_provider_test.dart` — 14 tests asserting the exact
  method-channel surface, wire decoding, late-listener replay, coordinate-free
  diagnostics and actionable errors when the bridge is missing.
- `test/location_provider_test.dart` — single-session, adaptive-policy and
  no-history guarantees against a fake provider.
- `flutter build apk --debug` compiles the Kotlin bridge.
- **Not yet verified:** the Swift bridge has not been compiled or run in this
  environment (no macOS/Xcode), and neither bridge has been exercised on a
  physical device. See `docs/audit/PHASE_4_NATIVE_MONITORING.md` §10 and
  `docs/qa/BACKGROUND_LOCATION_DEVICE_REPORT.md`.
