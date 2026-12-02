# Phase 0 — Repository audit

**Document:** RG-AUDIT-001
**Date:** 2026-11-30
**Scope:** Existing Flutter prototype at the repository root, the supplied handoff package, third-party dependencies and platform configuration.
**PRD reference:** RG-PRD-001 v1.0, Gate 0.

This audit records the state of the repository exactly as found. It does not
invent behaviour. Every claim below is traceable to a file in this repository.

## 1. Repository layout

| Path | Role |
| --- | --- |
| `lib/` | Application source (single-screen Flutter app + service layer). |
| `test/` | Seven test files, 72 tests. |
| `assets/krefeld_zones.geojson` | Zone dataset. **Empty by design.** |
| `assets/fonts/` | DM Sans static instances + `OFL.txt`. |
| `android/`, `ios/`, `web/`, `windows/`, `linux/`, `macos/` | Flutter platform shells. |
| `tools/measure_geojson.py` | Geodesic length/validation helper. |
| `geometry_manifest.template.json` | Provenance template for the empty dataset. |
| `Rider_Guard_AI_Agent_Handoff_v1.0/` | Supplied handoff package (PRD + original prototype snapshot + visual references). |

`Rider_Guard_AI_Agent_Handoff_v1.0/rider_guard_ai_handoff/source/krefeld_rider_guard/`
is an **older, incomplete snapshot** of the prototype (a monolithic
`lib/main.dart`). It is nested inside the analysed project tree and currently
breaks `flutter analyze` (see §6). It is reference material, not application
source.

## 2. Dependencies and licences

Declared in `pubspec.yaml`:

| Package | Declared | Resolved | Purpose | Licence |
| --- | --- | --- | --- | --- |
| `geolocator` | ^13.0.2 | 13.0.4 | Location stream, permissions, foreground-service config | MIT |
| `flutter_local_notifications` | ^18.0.1 | 18.0.1 | Native notification banners | BSD-3-Clause |
| `flutter_tts` | ^4.2.0 | 4.2.0 | Optional spoken warnings | MIT |
| `vibration` | ^2.0.1 | 2.1.0 | Warning vibration | MIT |
| `shared_preferences` | ^2.3.3 | 2.5.5 | Rider preference persistence | BSD-3-Clause |
| `flutter_lints` (dev) | ^5.0.0 | 5.0.0 | Lint ruleset | BSD-3-Clause |

Transitive: `timezone 0.10.1` and `device_info_plus 11.5.0` are already present
via the dependency graph. `timezone` is directly relevant to PRD §4.4
(timezone-aware rules) and is available without a new direct dependency.

DM Sans is bundled locally (`assets/fonts/`) under the SIL Open Font Licence
1.1; the licence text ships at `assets/fonts/OFL.txt`. No runtime font download
occurs.

**Finding:** all declared licences are permissive and compatible with a closed
or open distribution. No copyleft obligation is introduced by the current
dependency set. ODbL obligations only arise if OpenStreetMap data is later
bundled (PRD §7.3) — it is not bundled today.

## 3. Current application architecture

| Area | File | Notes |
| --- | --- | --- |
| Theme / design tokens | `lib/theme/app_theme.dart` | Nine brand colours, 8-pt spacing, DM Sans, dark-only. Matches the README token table. |
| Zone model + geometry/time kernel | `lib/models/zone.dart` | `Zone` (paths) + `ZoneEngine` (haversine, point-to-segment, point-in-polygon, Krefeld hours). Pure Dart, no platform dependency. |
| Geometry loading + validation | `lib/geometry/geometry_loader.dart` | `GeometryLoader.parse`, `GeometryValidator`, `GeometryReadiness` (missing/invalid/unverified/verified). |
| Alert decision kernel | `lib/alert/alert_engine.dart` | Distance bands 500/200/50 m, per-zone+band cooldown. |
| Alert wording | `lib/alert/alert_messages.dart` | Fixed strings. |
| GPS quality gating | `lib/services/location_filter.dart` | Accuracy ≤ 80 m, age ≤ 30 s. |
| Monitoring lifecycle | `lib/services/monitoring_controller.dart` | `ChangeNotifier`; owns permission, GPS stream, evaluation, readiness. |
| Notification/vibration/TTS | `lib/services/notification_service.dart` | Three fixed notification IDs (501/502/503). |
| Settings | `lib/settings/app_settings.dart` | Persisted booleans for vibration/banners/voice and three stages. |
| Widgets | `lib/widgets/*.dart` | Header, status card, readiness section, cycling-hours card, settings sheet. |
| Simulation (debug-only) | `lib/simulation.dart`, `lib/screens/simulation_screen.dart` | Synthetic, clearly-labelled invented zones; gated behind `kDebugMode`. |

### Data flow

`main.dart` constructs `AppSettings` → `NotificationService` →
`MonitoringController`. The controller loads geometry, builds the
`AlertEngine`, gates GPS fixes through `LocationFilter`, and on a usable fix
calls `AlertEngine.evaluate` and `NotificationService.showZoneAlert`. The
widget tree renders `MonitoringController` state and never owns the location
subscription.

## 4. Behaviour verified as correct (preserve)

- **Honest states.** `MonitoringState` {off, ready, limited} with a measured
  `limitationReason`; `protectionActive` requires monitoring **and** verified
  geometry **and** a fresh, usable fix. The app cannot claim protection on
  unverified data.
- **Data gate.** `GeometryLoader.parse` classifies missing / invalid /
  unverified / verified; only `verified` calls `enablesAlerts`. Empty dataset →
  `missing`.
- **Krefeld weekly rule (single local clock).** `ZoneEngine.cyclingPermitted`
  implements 19:00–09:00 with the Thursday 21:00 exception, including the
  overnight carry-over. Covered by tests for every weekday.
- **Alert stages are independent** (`enabledBands`) with a per-zone+band
  cooldown.
- **Geodesic distance** via haversine; point-to-**segment** (not vertex)
  distance for lines; point-in-polygon for polygons.
- **Dark-only, high-contrast UI** with 48 px minimum targets and a 56 px
  primary action; colour always paired with a text label.

## 5. Gaps against the PRD (the actual work)

| # | PRD section | Gap in current code |
| --- | --- | --- |
| G1 | §5.4 Geometry types | `Zone.fromFeature` reads **only the first ring** of a `Polygon`/`MultiPolygon`. Holes are dropped; additional polygons are dropped; `Point` is unsupported. |
| G2 | §5.7 Containment | Point-in-polygon ignores holes. |
| G3 | §5.8 Spatial indexing | No spatial index; every fix is compared against every feature. |
| G4 | §4.4 / §10 timezone | Time rules use `DateTime` local-time arithmetic, **not** the region IANA timezone (`Europe/Berlin`). DST is not handled; rule hours are hardcoded in `ZoneEngine` rather than data-driven. |
| G5 | §5.3 / §5.6 / §15 | No geometry-role, stable IDs, provenance model, source/licence records, or `alertEligible` computation. Validation ignores RFC 7946 ordering rules beyond a bounding box. |
| G6 | §6 Regional architecture | No region/package concept, manifest, schema version or `DE-NW-KR` region identity. A single hardcoded asset path. |
| G7 | §10.1 Rule model | Rules are code, not data; no rule IDs, effects, effective dates, exceptions or precedence. |
| G8 | §11.3 Alert state machine | Current engine is a stateless band+cooldown check. No `CLEAR/EARLY/APPROACH/IMMEDIATE/POSSIBLE_ENTRY/PASSED/UNCERTAIN/COOLDOWN` states, no hysteresis, no direction confidence, no "nearby vs ahead" wording. |
| G9 | §8.2 / §8.3 Fix model | `Position` is consumed directly; no `LocationFix` with accuracy semantics, monotonic receive time, mock-location flag, or quality categories GOOD/DEGRADED/UNRELIABLE/STALE/UNAVAILABLE. |
| G10 | §8.4 Uncertainty model | No uncertainty-aware trigger distance. Alerts are purely geometric. |
| G11 | §11.2 Wording | Messages say "ahead" and "metres ahead" unconditionally, which the PRD forbids without reliable direction/route evidence. |
| G12 | §13 Privacy | No explicit privacy statement, no data-retention control, no "clear data / remove region pack" controls, no log/coord safety test. |
| G13 | §14 Brand / §14.8 Localisation | Brand "Rider Guard" is correct, but `CFBundleDisplayName` is "Krefeld Rider Guard"; no English/German localisation; region label is hardcoded "Krefeld". |
| G14 | §16 Validation pipeline | Validation is Dart-only and Krefeld-bbox-specific. No Python JSON-Schema validator, pack builder or QA report. |
| G15 | §20 Documentation | No `/docs` tree, no ADRs, no privacy statement, no region-pack format doc, no QA/release checklists. |
| G16 | §12.5 Spike | No documented physical-device background-location spike; background behaviour is asserted from configuration only. |
| G17 | §4.2 Data | `assets/krefeld_zones.geojson` is empty. **Blocked on authoritative City of Krefeld geometry.** (Correct state.) |

## 6. Build and test baseline (measured)

Environment: Flutter 3.35.3 stable, Dart 3.9.2, Windows.

| Command | Result |
| --- | --- |
| `flutter pub get` | Succeeds. 32 packages have newer versions incompatible with current constraints. |
| `flutter test` | **72 / 72 pass.** |
| `flutter analyze` | **10 issues** — 9 errors + 1 warning. **All in `Rider_Guard_AI_Agent_Handoff_v1.0/.../source/krefeld_rider_guard/lib/main.dart`** (the handoff snapshot), not in application source. |

The analyse failure is an artefact of the handoff package being nested inside
the analysed tree. Application source (`lib/`, `test/`) is clean. Phase 0 fixes
this by excluding the handoff package from analysis (`analysis_options.yaml`).

## 7. Platform configuration (verified present)

- **Android** (`android/app/src/main/AndroidManifest.xml`): `ACCESS_FINE_LOCATION`,
  `ACCESS_COARSE_LOCATION`, `ACCESS_BACKGROUND_LOCATION`, `FOREGROUND_SERVICE`,
  `FOREGROUND_SERVICE_LOCATION`, `POST_NOTIFICATIONS`, `WAKE_LOCK`.
  `build.gradle.kts` enables core-library desugaring and uses Flutter's default
  `minSdk` (24 on Flutter 3.35). `gradle.properties` sets
  `kotlin.compiler.execution.strategy=in-process`.
- **iOS** (`ios/Runner/Info.plist`): `NSLocationWhenInUseUsageDescription`,
  `NSLocationAlwaysAndWhenInUseUsageDescription`, `NSLocationAlwaysUsageDescription`,
  `UIBackgroundModes: [location]`.
- **Gap:** `CFBundleDisplayName` is "Krefeld Rider Guard"; the PRD brand is
  "Rider Guard" (§14.1).

## 8. Gate 0 status

| Gate 0 requirement | Status |
| --- | --- |
| Existing project reviewed | ✅ this document |
| Dependencies and licences checked | ✅ §2 |
| Current UI and logic documented | ✅ §3–§5 |
| Background-location feasibility spike on both platforms | ⚠️ code + procedure provided (`docs/qa/BACKGROUND_LOCATION_SPIKE.md`); **physical-device execution outstanding and cannot be performed in this environment** |
| ADRs created for major platform choices | ✅ `docs/decisions/` |

**Gate 0 is complete for all items that can be completed without physical
Android/iOS hardware. The device spike is a documented blocker.**
