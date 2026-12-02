# Background monitoring lifecycle

**Document:** RG-DOC-BG-001
**Date:** 2026-12-02
**PRD reference:** RG-PRD-001 v1.0 §12.1–12.6, §13
**Related:** ADR-003, ADR-004, ADR-011

This guide describes how Rider Guard acquires location in the background, how
that acquisition is separated from evaluation, and what the operating systems do
and do not guarantee. It is the reference for the Flutter/native boundary.

## 1. Separation of responsibilities (PRD §12.1)

| # | Responsibility | Owner | Location |
| --- | --- | --- | --- |
| 1 | Native location acquisition | Kotlin service / Swift manager | `android/.../LocationForegroundService.kt`, `ios/Runner/LocationPlugin.swift` |
| 2 | Location quality and uncertainty | Pure Dart | `lib/services/location_filter.dart` |
| 3 | Background monitoring lifecycle | Dart controller + native session ownership | `lib/services/monitoring_controller.dart` |
| 4 | Geospatial evaluation | Pure Dart | `lib/domain/` (geometry, `spatial_index.dart`) |
| 5 | Legal permission evaluation | Pure Dart | `lib/rules/`, `lib/geometry/geometry_loader.dart` |
| 6 | Alert generation | Pure Dart | `lib/alert/alert_engine.dart` |
| 7 | Notification delivery | Platform plugin | `lib/services/notification_service.dart` (flutter_local_notifications) |

Only layer 1 is native. Layers 2–6 are pure Dart and carry no Flutter or
platform imports, so the decision path is identical on both platforms and is
covered by the desk simulator and the widget tests. This preserves ADR-004:
there is exactly one evaluator, and it is Dart.

## 2. The platform-independent contract (PRD §12.2)

`lib/services/location/location_provider.dart` defines the single abstraction
every other layer is built against. One instance is owned by the monitoring
lifecycle; the widget tree never owns the only subscription.

```
isServiceEnabled() -> bool
checkPermission() -> LocationPermissionState
requestPermission({background}) -> LocationPermissionState
openLocationSettings() -> void
sessionActive -> bool
fixes -> Stream<LocationFix>            // broadcast
sessionState -> Stream<BackgroundSessionState>
startSession(BatteryPolicy) -> void     // idempotent
applyPolicy(BatteryPolicy) -> void
stopSession() -> void
diagnostics() -> LocationDiagnostics
dispose() -> void                       // detaches; does NOT stop the session
```

Two implementations exist: `NativeLocationProvider` (Android/iOS, city channel),
and `PluginLocationProvider` (geolocator), used on desktop, in widget tests and
as the behavioural reference the native bridge must match.
`location_provider_factory.dart` picks one per platform.

## 3. Channel contract

The native bridge must implement exactly this surface. It is asserted by
`test/native_location_provider_test.dart`.

**MethodChannel `de.krefeld.rider_guard/location`**

| Method | Argument | Returns |
| --- | --- | --- |
| `isServiceEnabled` | — | `bool` |
| `checkPermission` | — | permission string |
| `requestPermission` | `{ background: bool }` | permission string |
| `openLocationSettings` | — | — |
| `sessionActive` | — | `bool` |
| `startSession` | policy map | — |
| `applyPolicy` | policy map | — |
| `stopSession` | — | — |
| `diagnostics` | — | diagnostics map |

**EventChannel `de.krefeld.rider_guard/location_fixes`** — one map per fix:
`latitude`, `longitude`, `timestampMs`, `accuracyMeters`, `altitudeMeters`,
`speedMetersPerSecond`, `headingDegrees`, `isMocked`. `timestampMs` is the
sensor sample time, never the delivery time, so fix age is meaningful.

**EventChannel `de.krefeld.rider_guard/location_session`** —
`{ "sessionState": "active" | "suspended" | "inactive" }`. The native side
replays the current state on listen, so a listener that attaches after the
session started still learns it is running.

**Policy map** (produced by `BatteryPolicy.toWire()`): `accuracy`
(`high|balanced|low|passive`), `distanceFilterMeters`, `intervalMs`,
`activityType`, `allowBackground`, `pauseAutomatically`,
`showBackgroundIndicator`.

**Diagnostics map**: `sessionActive`, `sessionState`, `permission`,
`serviceEnabled`, `fixCount`, `approximateOnly`, `lastFixAtMs`, `lastError`.
It contains no coordinate.

**Permission strings**: `always`, `whileInUse`, `deniedForever`,
`notDetermined`; any other value is treated as `denied`.

## 4. The single-session guarantee (PRD §12.2)

The acquisition session is owned by the platform, not by the Flutter interface:

- `LocationForegroundService` / `LocationPlugin` hold the session state in
  process-scoped storage (`LocationEngine` on Android). The service is started
  once and re-entered idempotently.
- `MonitoringController.dispose()` detaches its subscriptions and calls
  `LocationProvider.dispose()`, which releases listeners but never calls
  `stopSession()`.
- On start-up `MonitoringController.initialize()` calls `_reconcileSession()`:
  it reads `diagnostics()` and, if `sessionActive` is already true, re-attaches
  instead of starting a new session.

Consequently, closing and reopening the Flutter interface (or locking and
unlocking the screen) never creates a second monitoring session. Only the
explicit, user-visible **Stop monitoring** action ends it. This is asserted by
`test/location_provider_test.dart`.

## 5. Battery and quality policy (PRD §12.6)

The controller selects one of exactly three discrete policies, so the native
cadence cannot thrash:

| Context | Accuracy | Distance filter | Interval |
| --- | --- | --- | --- |
| Moving, within 1 km of a relevant feature | `high` | 10 m | 5 s |
| Moving, far from every feature | `high` | 25 m | 10 s |
| Stationary | `balanced` | 20 m | 30 s |

Accuracy is never relaxed while moving: a warning depends on the fix. Movement
is derived from the fix speed, falling back to haversine distance over time when
the platform does not report speed. A policy is only pushed to the native side
when its identity actually changes. Monitoring itself never opens a network
connection, and no per-fix UI state is rebuilt.

Every number above is an engineering default. They are **uncalibrated** and must
be re-measured on reference devices before any battery figure is published.

## 6. Platform behaviour and limits

### Android

- A location-typed foreground service (`android:foregroundServiceType="location"`)
  with a persistent, truthful, low-importance notification keeps the process
  alive, so the Flutter engine keeps running and the Dart evaluator keeps
  receiving fixes while the screen is locked and Flink is in front.
- `ACCESS_BACKGROUND_LOCATION` must be granted ("Allow all the time"). On
  Android 11+ it is requested on its own and the system routes the rider to a
  settings page; the app reports honestly when the grant is still missing.
- The service returns `START_STICKY`. If the system kills the process it may
  recreate the service with a null intent; it then resumes with the last known
  policy, unless the OS refuses a background foreground-start, in which case
  monitoring stops rather than running dishonestly.
- GPS loss and recovery are reported through `onLocationAvailability`; the
  session stays **active** because the OS has not stopped it. Staleness is
  decided in Dart from fix age.
- A user **force-stop** kills the process and cannot be recovered by design.

### iOS

- The Core Location manager runs with `allowsBackgroundLocationUpdates = true`
  and the Location Updates background mode, keeping the Flutter engine running
  while updates are active.
- "When In Use" is requested first; "Always" is requested only for the
  background session. `authorizationStatus == .denied` is reported as
  `deniedForever`, because iOS cannot re-prompt after a denial.
- `locationManagerDidPauseLocationUpdates` is reported as `suspended`; a resume
  is reported as `active`. Fixes whose `horizontalAccuracy` is negative are
  dropped rather than forwarded.
- iOS may still suspend or terminate the app. This is surfaced as `suspended`
  in the readiness list, never hidden. No uninterrupted operation is promised.

## 7. Privacy (PRD §13)

- No travel history is retained or transmitted. The fix stream is live-only.
- The Android engine keeps a single `lastFixAtMs` timestamp for staleness and a
  fix counter; no coordinates.
- Diagnostics carry no coordinates and never leave the device.
- Nothing in the monitoring path writes a file, database or analytics event.

## 8. Test hooks

- `test/native_location_provider_test.dart` — channel contract and wire decoding.
- `test/location_provider_test.dart` — single session, adaptive policy, platform
  restrictions, no-history rule (with `test/support/fake_location_provider.dart`).
- A debug-only diagnostics panel shows provider, precision, background-session
  state and cadence; it is the observability the physical-device spike needs.
