# ADR-003 — Native Android / iOS background-location lifecycle

- **Status:** Accepted — extended by ADR-011; device spike still outstanding
- **Date:** 2026-11-30 (updated 2026-12-02)
- **PRD:** §12.3, §12.4, §12.5, Gate 4

## Context

Monitoring must continue while the rider uses another app (Flink) or the lock
screen is on, and must deliver a warning when a restricted zone is approached.
Android and iOS have different lifecycle and permission rules. The PRD requires
a spike on physical devices before the architecture is locked.

## Options

**Android**
1. `geolocator` `AndroidSettings` with `ForegroundNotificationConfig`
   (location foreground service, type `location`).
2. A custom Kotlin foreground service + platform channel.

**iOS**
1. `geolocator` `AppleSettings` with background mode `location`,
   `pauseLocationUpdatesAutomatically: false`, `showBackgroundLocationIndicator:
   true`.
2. A custom Swift `CLLocationManager` implementation.

## Decision

Use **option 1 on both platforms** as the baseline, because it is already wired
and the native configuration required by the PRD is present. Android runs a
location foreground service with an ongoing, truthful notification. iOS uses the
Location Updates background mode; the app never assumes the Dart isolate stays
alive, and treats delayed callbacks honestly.

If the spike proves the `geolocator` iOS callback lifecycle cannot reach the
Dart engine while suspended, ADR-004 is resolved toward a native Swift
location sink (option 2), and a parity-tested shared core is introduced.

**Update (2026-12-02, Phase 4).** The platform-owned acquisition path is
**option 2 on both platforms**, built without waiting for the spike: one native
Kotlin location foreground service and one native Swift `CLLocationManager`
bridge, both implementing a single shared channel contract. The `geolocator`
implementation is retained only as the desktop and widget-test provider and as
the behavioural reference. The channel contract, the single-session ownership
model and the "native acquires, Dart decides" rule are recorded in **ADR-011**.
ADR-004 is therefore narrowed: the Dart evaluator is kept, and a native
evaluator remains out of scope unless the device spike proves Dart callbacks are
dropped while suspended.

## Consequences

- Monitoring is explicit-session only and always started by a visible user
  action, satisfying the Android foreground-start rule.
- A persistent notification is shown while monitoring, satisfying "clear
  visible indication" (§13.5).
- iOS behaviour is **best-effort**; suspension/termination cannot be prevented.

## Verification

Physical-device spike per `docs/qa/BACKGROUND_LOCATION_SPIKE.md`. Code provides
a debug-only diagnostics panel (`lib/screens/diagnostics_screen.dart`) reporting
fix count, last-fix age, accuracy and monitoring state to make the spike
observable.

The native implementations that satisfy this ADR are in place: the Android
Kotlin service compiles (`flutter build apk --debug`) and the shared channel
contract is asserted by `test/native_location_provider_test.dart` (14 tests).
**The physical-device spike has not been executed on hardware**, the Swift
bridge has not been compiled (no macOS/Xcode in this environment), and the
device matrix required by PRD §12.5 / §17.7 is outstanding. See
`docs/qa/BACKGROUND_LOCATION_DEVICE_REPORT.md` and
`docs/audit/PHASE_4_NATIVE_MONITORING.md` §10.
