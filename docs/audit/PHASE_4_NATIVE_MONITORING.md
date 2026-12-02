# Phase 4 — Native background monitoring

**Document:** RG-AUDIT-005
**Date:** 2026-12-02
**Scope:** The native Android (Kotlin) and iOS (Swift) location-acquisition
layer, the Flutter↔native bridge, the single-session lifecycle guarantee, the
Phase 1–3 outstanding items raised in Phase 4 §F, and their tests.
**PRD reference:** RG-PRD-001 v1.0 §12.1–12.6, §13, §17.7, §18, §19, Gate 4.

This document records what was actually built and measured. Every claim is
traceable to a file in this repository and to a command that was run. Nothing
here is marked production-ready: the physical-device tests (§D) and the
measured battery/latency figures (§E) were **not** executed and are recorded as
blockers in §10.

## 1. What Phase 4 requires

| Requirement (Phase 4 / PRD) | Status |
| --- | --- |
| A. Android native locations service + Fused Location Provider | ✅ code complete, compiles |
| A. Foreground service type, permissions, background permission | ✅ |
| A. Persistent low-distraction notification | ✅ |
| A. Configurable accuracy and interval; lifecycle + restart | ✅ |
| A. GPS loss and recovery | ✅ via `onLocationAvailability` |
| A. Battery optimisation / power-saving policy | ✅ three discrete policies |
| A. Screen-locked operation | ⚠️ by construction; **not device-verified** |
| B. iOS Swift Core Location integration | ✅ code complete; **not compiled here** |
| B. Always / When In Use, background capability | ✅ |
| B. Lifecycle, GPS loss/recovery, suspension honesty | ✅ |
| B. Local notification integration | ✅ via the Dart notification layer |
| C. Preserve pure Dart geospatial + alert modules | ✅ ADR-004 upheld |
| C. Seven-layer separation | ✅ §5 |
| C. No duplicate session on UI open/close | ✅ §6, asserted by test |
| C. No central transmission or permanent storage of history | ✅ §7 |
| D. Physical-device testing (Android + iPhone) | ❌ **not executed — blocker** |
| E. Measurement (intervals, accuracy, latency, battery) | ❌ **not measured — blocker** |
| F. Phase 1–3 outstanding items | ✅ §8 |

## 2. Android implementation

| File | Responsibility |
| --- | --- |
| `android/.../LocationEngine.kt` | Process-scoped session state shared by the bridge and the service. Holds no coordinates: one `lastFixAtMs` timestamp, a fix counter and the session state. |
| `android/.../LocationForegroundService.kt` | The acquisition session: a `foregroundServiceType="location"` service using the Fused Location Provider, `START_STICKY`, a truthful ongoing notification, and an honest refusal path when the OS forbids a background foreground-start. |
| `android/.../LocationPlugin.kt` | The Flutter bridge: implements the method-channel surface and the two event channels; starts/stops the service; reports permissions. |
| `android/.../MainActivity.kt` | Registers the plugin with the engine. |
| `android/app/src/main/AndroidManifest.xml` | Declares the service with `android:foregroundServiceType="location"`. |

Behaviour:

- **Foreground type and permissions.** The service is declared
  `android:foregroundServiceType="location"`; `ACCESS_FINE_LOCATION`,
  `ACCESS_COARSE_LOCATION`, `ACCESS_BACKGROUND_LOCATION`, `FOREGROUND_SERVICE`,
  `FOREGROUND_SERVICE_LOCATION`, `POST_NOTIFICATIONS` and `WAKE_LOCK` are
  declared. The manifest entry is the only change needed here; the permissions
  were already present.
- **Notification.** A low-importance, ongoing, non-dismissible notification
  ("Rider Guard is monitoring your route") with a tap target back into the app.
  It is truthful: it is shown only while the service runs.
- **Configurable accuracy and interval.** `LocationRequest` is built from the
  policy: priority from `accuracy` (`high|balanced|low|passive`), interval
  clamped to ≥ 1 s, `setMinUpdateDistanceMeters` from `distanceFilterMeters`.
- **Lifecycle and restart.** `START_STICKY`; a null-intent restart resumes with
  the last known policy. If the OS refuses a background foreground-start the
  service calls `stopSelf()` and returns `START_NOT_STICKY` rather than running
  dishonestly.
- **GPS loss and recovery.** `onLocationAvailability` reports unavailability to
  the bridge (surfaced as `lastError`); the session stays **active** because the
  OS has not stopped it. Staleness is decided in Dart from fix age, so a lost
  signal cannot silently look like a fresh fix.
- **Power saving.** Accuracy is never relaxed while moving; the controller
  selects one of three discrete policies and pushes a change only when the
  policy identity actually changes, so the native cadence cannot thrash.

## 3. iOS implementation

| File | Responsibility |
| --- | --- |
| `ios/Runner/LocationPlugin.swift` | The `CLLocationManager` session and the Flutter bridge; implements the identical channel surface. |
| `ios/Runner/AppDelegate.swift` | Registers `LocationPlugin` with a registrar. |
| `ios/Runner.xcodeproj/project.pbxproj` | Registers `LocationPlugin.swift` in the Runner target's sources. |
| `ios/Runner/Info.plist` | Usage descriptions and `UIBackgroundModes: [location]` (already present). |

Behaviour:

- **Permissions.** When In Use is requested first; Always only for a background
  session. `.denied`/`.restricted` map to `deniedForever`, because iOS cannot
  re-prompt after a denial.
- **Background capability.** `allowsBackgroundLocationUpdates = true` with the
  Location Updates background mode keeps the engine running while updates are
  active.
- **Lifecycle and suspension.** `locationManagerDidPauseLocationUpdates` is
  reported as `suspended`; a resume is reported as `active`. Suspension is never
  hidden as success.
- **Fix validity.** A fix with negative `horizontalAccuracy` is dropped rather
  than forwarded — forwarding it would let the Dart quality filter treat an
  invalid fix as precise. A negative speed/course is sent as absent, not as 0.
- **Notification integration.** Warnings are delivered through the shared Dart
  notification layer, so wording and de-duplication are identical on both
  platforms.

**Honest limitation:** the Swift bridge has **not** been compiled or run in this
environment — that requires macOS and Xcode, which were unavailable. Its
correctness is argued from the contract it implements and from the Dart contract
test, not from a successful build. This is a blocker in §10.

## 4. Flutter ↔ native communication layer

- The contract is defined once in
  `lib/services/location/native_location_provider.dart` and satisfied by both
  native bridges.
- Method channel `de.krefeld.rider_guard/location` — `isServiceEnabled`,
  `checkPermission`, `requestPermission`, `openLocationSettings`,
  `sessionActive`, `startSession`, `applyPolicy`, `stopSession`, `diagnostics`.
- Event channel `de.krefeld.rider_guard/location_fixes` — one map per fix,
  stamped with the sensor sample time.
- Event channel `de.krefeld.rider_guard/location_session` — the session state,
  replayed to a late listener.
- `location_provider_factory.dart` selects `NativeLocationProvider` on Android
  and iOS and `PluginLocationProvider` (geolocator) elsewhere, so the app runs
  on desktop and in widget tests where the native bridge is absent.

The full wire contract is tabulated in `docs/background/BACKGROUND_LIFECYCLE.md`
§3 and asserted by `test/native_location_provider_test.dart`.

## 5. Seven-layer separation (Phase 4 §C)

| # | Responsibility | Owner | Location |
| --- | --- | --- | --- |
| 1 | Native location acquisition | Kotlin / Swift | `LocationForegroundService.kt`, `LocationPlugin.swift` |
| 2 | Location quality and uncertainty | Pure Dart | `lib/services/location_filter.dart` |
| 3 | Background monitoring lifecycle | Dart controller + native session ownership | `lib/services/monitoring_controller.dart` |
| 4 | Geospatial evaluation | Pure Dart | `lib/domain/` |
| 5 | Legal permission evaluation | Pure Dart | `lib/rules/`, `lib/geometry/geometry_loader.dart` |
| 6 | Alert generation | Pure Dart | `lib/alert/alert_engine.dart` |
| 7 | Notification delivery | Platform plugin | `lib/services/notification_service.dart` |

Only layer 1 is native. Layers 2–6 have no Flutter or platform imports, so the
decision path is identical on both platforms and is exercised by the desk
simulator and the widget tests. This preserves ADR-004: exactly one evaluator,
and it is Dart.

## 6. No duplicate session (Phase 4 §C)

The session is owned by the platform, not the widget tree:

- `LocationEngine` (Android) is process-scoped and `startForegroundService` is
  idempotent, so a repeated start reaches the same service instance. iOS holds a
  single `CLLocationManager` and `startUpdatingLocation` is a no-op for an
  existing session.
- `MonitoringController.dispose()` detaches subscriptions and calls
  `LocationProvider.dispose()`, which releases listeners and **never** calls
  `stopSession()`.
- On start-up `MonitoringController.initialize()` reconciles with
  `diagnostics()`; if the session is already active it re-attaches instead of
  starting a second one.

Only the explicit, user-visible **Stop monitoring** action ends a session.
Closing and reopening the Flutter interface, or locking and unlocking the
screen, never creates a second one. Asserted by `test/location_provider_test.dart`
and `test/native_location_provider_test.dart`.

## 7. Privacy (PRD §13)

- No travel history is retained or transmitted; the fix stream is live-only.
- The Android engine stores one `lastFixAtMs` timestamp and a fix counter; the
  iOS bridge the same, in memory. No coordinates are persisted.
- The diagnostics map contains no coordinate and never leaves the device.
- Nothing in the monitoring path writes a file, database or analytics event.

## 8. Phase 1–3 outstanding items (§F)

| Item | Resolution |
| --- | --- |
| Connect/benchmark the spatial prefilter in the alert path | ✅ `AlertEngine` builds a `SpatialIndex` by default and uses it in `evaluate()`; the `evaluations` counter instruments exact-distance computations for the §18 benchmark. `prefilter: false` gives a brute-force reference. |
| Untrusted direction must never produce an "ahead" notification | ✅ `routeMatchingAvailable` defaults `false`, so `directionTrusted` is always `false` and the "ahead" wording is unreachable; the location-uncertain wording is used instead (PRD §8.5). |
| Keep warning margins configurable and explicitly uncalibrated | ✅ `locationMarginM` and `geometryMarginM` are constructor parameters defaulting to zero, documented as uncalibrated until real-world validation (PRD §8.4). |
| Geometry-role alert eligibility enforced by the alert engine | ✅ `AlertEngine.isAlertEligible` skips non-alert-eligible roles; a missing role is not eligible. Enforced in `AlertEngine.evaluate` and in `MonitoringController`. |
| Real pedestrian-zone warnings disabled without verified geometry | ✅ `assets/krefeld_zones.geojson` remains empty; only a `verified` dataset enables live alerts. |

## 9. Verification run

Commands executed in this phase:

| Command | Result |
| --- | --- |
| `flutter analyze` | **No issues found!** |
| `flutter test` | **232 tests pass** (was 218 before Phase 4; +14 native-contract tests) |
| `flutter build apk --debug` | **Built** `app-debug.apk` (compiles `LocationEngine.kt`, `LocationForegroundService.kt`, `LocationPlugin.kt`, `MainActivity.kt`) |

The 14 new tests assert the exact method-channel surface, wire decoding, late
listener replay, coordinate-free diagnostics and an actionable error when the
bridge is missing. They do not and cannot prove device behaviour; that is §D.

## 10. Blockers and remaining risks

1. **Physical-device testing (§D) not executed.** No Android or iOS device was
   available. Screen-locked and background operation are unverified on hardware.
   Record in `docs/qa/BACKGROUND_LOCATION_DEVICE_REPORT.md`.
2. **iOS Swift bridge not compiled.** No macOS/Xcode in this environment. A
   build and a runtime check on a device are required before Phase 4 for iOS can
   be called ready.
3. **Measurements (§E) not collected.** Update intervals, horizontal accuracy,
   fix age, missed updates, notification latency, battery over a shift and GPS
   recovery time are all unmeasured. They must be measured on hardware; the
   engineering defaults in `BatteryPolicy` remain explicitly uncalibrated.
4. **Gate 3 (regional data) remains open** by design: no verified Krefeld
   geometry is loaded, so live pedestrian-zone warnings are disabled
   independent of Phase 4.
5. **OS limitations to record, not fix.** Android force-stop cannot be
   recovered; iOS may suspend or terminate a backgrounded app. The app reports
   these honestly and promises no uninterrupted operation.

## 11. Gate status

- **Gate 4 (mobile monitoring ready)** — **not met.** The implementations exist
  and the Dart contract is tested, but §D requires both platforms tested on
  physical devices. Until then Phase 4 is **not** production-ready.
- **Gate 3 (regional data)** — still open, unchanged.

## 12. Files added or changed this phase

Added: `android/.../LocationEngine.kt`, `LocationForegroundService.kt`,
`LocationPlugin.kt`; `ios/Runner/LocationPlugin.swift`;
`test/native_location_provider_test.dart`;
`docs/background/BACKGROUND_LIFECYCLE.md`;
`docs/qa/BACKGROUND_LOCATION_DEVICE_REPORT.md`;
`docs/decisions/ADR-011-native-location-bridge-and-session-ownership.md`;
this document.

Changed: `android/.../MainActivity.kt`,
`android/app/src/main/AndroidManifest.xml`, `android/app/build.gradle.kts`,
`ios/Runner/AppDelegate.swift`, `ios/Runner.xcodeproj/project.pbxproj`,
`docs/decisions/ADR-003-background-location-lifecycle.md`,
`docs/decisions/ADR-004-background-evaluation-core.md`, `README.md`.

## 13. Next per the PRD

Regional package integrity and data publishing (Phase 6, ADR-005), then the next
UI refinement milestone (Phase 5). Priority remains actual reliability over
feature count.
