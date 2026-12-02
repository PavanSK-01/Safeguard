# Krefeld Rider Guard

A minimal, production-oriented bicycle safety assistant for delivery riders in
Krefeld, Germany. It runs **alongside** the Flink delivery app, monitors the
rider's GPS position in the background and raises an operating-system warning
before the rider enters a pedestrian zone where cycling is currently
prohibited.

It does not integrate with, modify or overlay Flink.

The intended flow is:

> Open app → Tap **START MONITORING** → Return to Flink → receive warnings only
> when necessary.

![Home screen — monitoring off](screenshots/home_off.png)
![Home screen — zone alerts ready](screenshots/home_ready.png)
![Home screen — monitoring running, limited](screenshots/home_limited.png)
![Settings bottom sheet](screenshots/settings_sheet.png)

These four images are produced by `tool/screenshots/capture_test.dart`, which
renders the real widgets with the production theme and the bundled DM Sans at
1080 × 2340. They are screenshots of the running Flutter application, not
mockups.

## What the app does

- **One screen.** A compact header (bicycle identity mark, "Rider Guard",
  "Krefeld", a status pill and a settings action), one monitoring card with a
  single action, an expandable system-readiness section, the cycling-hours
  card and a short footnote.
- **One-tap activation.** `START MONITORING` / `STOP MONITORING` — never two
  competing buttons, and never a large bright-red button unless there is a
  genuine emergency.
- **Three honest monitoring states.** `Off`, `Ready` ("Zone alerts ready") and
  `Limited` ("Monitoring running — limited"). The limited state names the
  measured reason — GPS signal lost, street geometry not installed, background
  location permission missing, notifications disabled, or location accuracy
  insufficient — and states plainly that pedestrian-zone alerts are currently
  unavailable. **The app never claims a rider is protected while it cannot
  reliably determine position or zone boundaries.**
- **Real operating-system notifications** (not in-app cards, and no overlays
  drawn over Flink) at 500 m (early), 200 m (approach) and 50 m (immediate),
  with vibration and optional spoken warnings. The three stages are
  **independently configurable** — turning a far stage off never turns a
  closer one off.
- **Compact readiness reporting.** Five checks — GPS, location permission,
  background location, notifications and zone geometry — summarised as
  "N of 5 checks ready" and expandable to per-check detail, with a shortcut
  into the relevant system setting where the platform supports one. In
  particular, **warnings are disabled unless verified zone geometry is
  installed.**
- **Background operation** through a foreground location service (Android) and
  background location mode (iOS).

Rider Guard is a dark-only utility: it is opened outdoors and briefly, so it
never follows a light theme.

## Design system

The refined interface is built from a small set of tokens in
`lib/theme/app_theme.dart`, so every screen shares the same rhythm.

| Token | Value |
| --- | --- |
| Black Metal — background | `#050605` |
| Inner Space — brand teal | `#285E5E` |
| Fennel — primary accent and success | `#88D19D` |
| Unbleached — primary text | `#FCFAF6` |
| Tin Foil — secondary text | `#ABB2B2` |
| Pueblo Rose — danger | `#E87570` |
| Golden Wash — warning | `#FFFDC7` |
| Shaded Steel — neutral | `#4A4A4A` |
| Silver Phoenix — optional accent | `#EAE9F6` |

Green communicates normal operation, yellow a temporary limitation and red a
real error. Colour is never the only signal: every dot is paired with a text
label.

Spacing follows an 8-point scale (4/8/12/16/20/24/32). Cards use a 20 px
radius, secondary surfaces 16 px and badges are fully rounded. Interactive
targets are at least 48 × 48 logical pixels; the primary action is 56 px tall.

**Typography.** DM Sans (Regular 400, Medium 500, Semibold 600, Bold 700), as
required. The four static instances are bundled locally under `assets/fonts/`
and declared in `pubspec.yaml`, so nothing is downloaded at runtime. Times,
distances and accuracy values use tabular numerals so they do not jitter.
DM Sans is licensed under the SIL Open Font Licence 1.1; the licence text is
included at `assets/fonts/OFL.txt`.

## Architecture

| Area | Files |
| --- | --- |
| Theme / design tokens | `lib/theme/app_theme.dart` |
| Coordinate contract + bounding boxes | `lib/domain/coordinates.dart` |
| Geodesic / projected measurement | `lib/domain/geodesy.dart` |
| Geometry model (sealed hierarchy) | `lib/domain/geometry.dart` |
| Geometry role + feature class | `lib/domain/geometry_role.dart` |
| GeoJSON codec (RFC 7946) | `lib/domain/geometry_codec.dart` |
| Spatial index (prefilter) | `lib/domain/spatial_index.dart` |
| Region + regional package model | `lib/domain/region.dart`, `lib/domain/region_manifest.dart` |
| Data-driven access rules (engine) | `lib/rules/*` |
| Zone model + engine facade | `lib/models/zone.dart` |
| Alert state machine + wording | `lib/alert/alert_engine.dart`, `lib/alert/alert_stage.dart`, `lib/alert/alert_event.dart`, `lib/alert/alert_band.dart`, `lib/alert/alert_messages.dart` |
| Geometry loading + validation | `lib/geometry/geometry_loader.dart` |
| GPS quality gating | `lib/services/location_filter.dart` |
| Monitoring lifecycle | `lib/services/monitoring_controller.dart` |
| Notifications / vibration / TTS | `lib/services/notification_service.dart` |
| Location provider abstraction | `lib/services/location/location_provider.dart`, `native_location_provider.dart` |
| Native location bridge — Android | `android/.../LocationForegroundService.kt`, `LocationPlugin.kt`, `LocationEngine.kt` |
| Native location bridge — iOS | `ios/Runner/LocationPlugin.swift` |
| Settings | `lib/settings/app_settings.dart` |
| Header + status pill | `lib/widgets/rider_guard_header.dart` |
| Monitoring card + action button | `lib/widgets/monitoring_status_card.dart` |
| System readiness (collapsed / expanded) | `lib/widgets/readiness_section.dart` |
| Cycling-hours card | `lib/widgets/cycling_permission_card.dart` |
| Settings bottom sheet | `lib/widgets/settings_sheet.dart` |
| Shared primitives | `lib/widgets/common.dart` |
| Screen + service wiring | `lib/main.dart` |

The geospatial foundation lives in `lib/domain/` and is pure Dart with no
platform or Flutter dependency, so it runs headlessly in tests. Coordinates use
the RFC 7946 contract — WGS 84, `[longitude, latitude]` — and are carried in
named-field `GeoPosition` / `BoundingBox` types so the axis order cannot be
transposed by accident. Distances are computed geodesically (haversine, mean
Earth radius 6371008.8 m) and point-to-segment proximity is computed in a local
equirectangular tangent plane; every proximity result records which
`MeasurementMethod` produced it, so straight-line proximity is never presented
as route distance. Point-in-polygon uses even-odd ray casting and subtracts
`Polygon` holes. `MultiPolygon` and `MultiLineString` are supported;
`GeometryCollection` is deliberately rejected by the codec. The in-memory
grid `SpatialIndex` narrows candidates before exact full-precision geometry
tests, and its results are asserted to equal a brute-force reference.

The scheduling rules are data, not code. `lib/rules/` holds a JSON-serialisable
`AccessRule` (rule ID, jurisdiction, applicable feature IDs/classes, effect,
IANA timezone, weekly intervals, effective dates, priority, legal sources,
review status) evaluated by a pure, headless `RuleEngine` that runs in the
region's IANA timezone (`Europe/Berlin`) via the bundled IANA database, so
daylight-saving changes and the phone's own timezone cannot change the outcome.
An evaluation returns a structured `RuleDecision` — the access state, the rule
that decided, the region timezone, the local evaluation time, the next
transition instant, the source status and a stable explanation code. The engine
never guesses: an unverified rule, a feature with no applicable rule, or two
rules of equal precedence that disagree all yield `unknown` rather than a
default. `lib/domain/region.dart` and `lib/domain/region_manifest.dart` carry
the region identity and package lifecycle; `RegionManifest.validate` is the
release gate that rejects placeholders and unverified packages.

The alert decision is a per-feature state machine, not a per-fix threshold. For
each restricted feature the pure `AlertEngine` (`lib/alert/`) tracks an
`AlertStage` and only notifies on an escalation, or after the cooldown has
elapsed; leaving a feature and returning re-arms it. Warning bands (500 / 200 /
50 m) are independent, so disabling a far stage never disables a closer one. The
engine receives an `AlertFix` carrying the fix's `FixQuality` — `good`, degraded,
`unreliable`, `stale` or `unavailable` — and never warns on a stale or missing
fix; an unreliable fix warns only within 50 m and uses the location-uncertain
wording. It returns an `AlertEvent` with a rider-facing message and a
deterministic de-duplication key (`packVersion|featureId|stage`) that is also the
notification id. The wording never says "ahead" without a validated road match
(there is none in the MVP), never states a distance when the position is
uncertain, and never claims the rider is safe. No location history is kept: the
engine holds only a stage and a last-notified instant per feature, in RAM.

## Zone geometry — the data gate

`assets/krefeld_zones.geojson` is **intentionally empty**. No street
coordinates, lengths, geofence boundaries or GPS positions have been invented.
The app will not raise a zone warning until verified geometries are loaded.

The published City of Krefeld cycling-permission ordinance lists:

**Restricted pedestrian areas**

1. Hochstraße — St.-Anton-Straße to Mittelstraße
2. Dionysiusplatz
3. Rheinstraße — Dionysiusplatz to Königstraße
4. Angerhausenstraße — Hochstraße to Mennoniten-Kirch-Straße
5. Mennoniten-Kirch-Straße — Angerhausenstraße to Rheinstraße
6. Mennoniten-Kirch-Straße — Marktstraße to Ev.-Kirch-Straße
7. Marktstraße — Königstraße to Breite Straße
8. Schwanenmarkt
9. Evertsstraße — Wiedenhofstraße to Schwanenmarkt
10. Neumarkt
11. Neusser Straße — Hansastraße to Südwall
12. Gladbacher Straße — Lewerentzstraße to Neusser Straße

(Items 5 and 6 are two **separate** geometry segments and must stay separate.)

**Always-permitted areas**

1. Von-der-Leyen-Platz
2. Luth.-Kirch-Straße — St.-Anton-Straße to Gartenstraße
3. Carl-Wilhelm-Straße — Klosterstraße to Luth.-Kirch-Straße
4. Hansastraße — Gladbacher Straße to Petersstraße
5. Mühlenstraße — Stephanstraße to Dreikönigenstraße
6. Anne-Frank-Platz access road

### Readiness gate

`GeometryLoader.parse` classifies the dataset as one of:

| State | Meaning |
| --- | --- |
| `missing` | No file, or zero features |
| `invalid` | Bad JSON, bad geometry, bad properties, or coordinates outside the conservative Krefeld bounding box |
| `unverified` | Geometries present but missing `verified` / `source` / `verified_on` |
| `verified` | Every feature carries verified provenance and a plausible position |

Only `verified` enables live alerts.

### Import workflow

1. Add features to `assets/krefeld_zones.geojson`. Coordinates must be
   GeoJSON `[longitude, latitude]` in WGS 84. Supported geometry types are
   `Point`, `LineString`, `MultiLineString`, `Polygon` and `MultiPolygon`;
   `Polygon` rings must be closed and have at least four positions, and holes
   are honoured. `GeometryCollection` is rejected.
2. Tag each feature with `type: "restricted"` (or `"always_allowed"`), plus
   `verified: true`, `source` and `verified_on`.
3. Set `properties.geometry_role` to declare the semantics of the geometry:
   `legal_area`, `legal_corridor`, `reference_centerline`, `entry_boundary` or
   `road_network`. Only `legal_area` and `legal_corridor` are alert-eligible —
   a `reference_centerline` is a visual hint and never raises a warning.
4. Run `python tools/measure_geojson.py assets/krefeld_zones.geojson`. It is a
   structural validator, not just a measurer: it exits non-zero on any error
   (unknown ids, missing properties, unsupported geometry, unclosed or short
   rings, non-numeric or out-of-range coordinates) and prints per-feature
   geodesic lengths. On an empty dataset it prints
   "NO GEOMETRY LOADED — do not enable live alerts." and exits zero, so it can
   be used directly as a CI gate.
5. Record dataset version, CRS and sources in the top-level `provenance`
   object.
6. `flutter test` exercises the codec and validator against missing, invalid,
   unverified and verified datasets.

Example feature:

```json
{
  "type": "Feature",
  "properties": {
    "id": "hochstrasse-st-anton-mittel",
    "name": "Hochstraße (St.-Anton-Straße to Mittelstraße)",
    "type": "restricted",
    "geometry_role": "legal_corridor",
    "verified": true,
    "source": "City of Krefeld cycling ordinance …",
    "verified_on": "2026-01-01"
  },
  "geometry": {
    "type": "LineString",
    "coordinates": [[6.5635, 51.3336], [6.5635, 51.3324]]
  }
}
```

Do not treat an empty or stale dataset as evidence that an area is
unrestricted.

## Cycling-hours rule

The schedule below is expressed as data in `lib/rules/krefeld_rules.dart` and
evaluated by the rules engine in `Europe/Berlin`, not hardcoded in the UI. Each
evening's permission is a single interval that crosses midnight.

- Monday, Tuesday, Wednesday, Friday, Saturday, Sunday: permitted 19:00–09:00.
- Thursday: permitted 21:00–09:00.

Local traffic signs and official regulations take priority over this schedule
at all times.

## Native setup

### Android

`android/app/src/main/AndroidManifest.xml` declares `ACCESS_FINE_LOCATION`,
`ACCESS_COARSE_LOCATION`, `ACCESS_BACKGROUND_LOCATION`, `FOREGROUND_SERVICE`,
`FOREGROUND_SERVICE_LOCATION`, `POST_NOTIFICATIONS` and `WAKE_LOCK`.
`android/app/build.gradle.kts` enables core-library desugaring (required by
`flutter_local_notifications`) and uses Flutter's default `minSdkVersion`
(24 on Flutter 3.35).

`android/gradle.properties` sets `kotlin.compiler.execution.strategy=in-process`
so the Kotlin compiler runs inside the Gradle process. The out-of-process Kotlin
daemon cannot always create its temp marker files in restricted/sandboxed
build environments, which fails the build with `AccessDeniedException`.

Monitoring runs as a foreground location service with a small, ongoing,
low-priority notification. Acquisition is a custom Kotlin foreground service
(`LocationForegroundService.kt`) using the Fused Location Provider, bridged to
Dart through `LocationPlugin.kt`; the process-scoped session state lives in
`LocationEngine.kt`. See `docs/background/BACKGROUND_LIFECYCLE.md` and ADR-011.
Request *background* location separately and
explain why it is needed; on Android 11+ the rider must also choose **Allow all
the time** in system settings. Battery optimisation should be disabled for the
app for reliable operation with the screen locked.

### iOS

`ios/Runner/Info.plist` adds `NSLocationWhenInUseUsageDescription`,
`NSLocationAlwaysAndWhenInUseUsageDescription`, `NSLocationAlwaysUsageDescription`
and `UIBackgroundModes: [location]`. Enable *Background Modes → Location
updates* in Xcode. Request Always authorisation after in-use has been granted.
Acquisition is a custom Swift `CLLocationManager` bridge
(`ios/Runner/LocationPlugin.swift`, registered in `AppDelegate.swift`).

**iOS may suspend or terminate apps.** Continuous background tracking must be
tested on real devices. Background behaviour is **not** guaranteed to be
identical to Android.

## Build and run

1. Install Flutter stable (developed against 3.35.x / Dart 3.9) and either
   Xcode or the Android SDK.
2. `flutter pub get`
3. `flutter run` — or `flutter run -d <device>`, `flutter build apk`,
   `flutter build ios`.

## Quality checks

```
flutter pub get
flutter analyze   # No issues found!
flutter test      # 232 tests pass
python tools/measure_geojson.py assets/krefeld_zones.geojson   # geometry gate
```

Tests cover the coordinate contract, the RFC 7946 codec (all supported types,
holes, multipart, and rejection of `GeometryCollection`, unclosed rings, short
rings and out-of-range coordinates), geodesic and local-tangent-plane
measurement, point-to-segment clamping, point-in-polygon with holes, spatial
index equivalence against a brute-force reference, the data-driven rules engine
(the full weekly permission schedule including the Thursday exception and
crossing-midnight semantics, every weekday at each boundary, daylight-saving
transitions through `Europe/Berlin`, timezone independence from the runner,
verified / unverified / revoked rule handling, class defaults, effective-date
gating and conflict surfacing), regional-package manifest validation
(placeholders, hashes, versions, coordinate order, review dates), permission
transitions, missing/invalid/unverified/verified GeoJSON, restricted-polygon and
always-permitted detection, the alert state machine (escalation,
de-duplication, hysteresis, re-arming, cooldown, per-feature tracking, band
independence, quality gating and the three rider-facing wordings),
deterministic notification ids, GPS accuracy and stale-fix handling, settings
persistence, the native location-bridge channel contract (the exact method and
event surface both the Kotlin and Swift bridges must implement), and the
home-screen / cycling-hours / settings-sheet widget behaviour.

The four screenshots in `screenshots/` are regenerated with the separate
capture harness (it is deliberately not part of `flutter test`):

```
flutter test tool/screenshots/capture_test.dart
```

## Remaining limitations and unfinished functionality

- **No verified geometry is loaded.** The GeoJSON asset is empty by design, so
  live zone warnings are disabled and the app reports "warnings disabled". This
  is the single blocking item for real-world use.
- The geospatial foundation (Phase 1) and the data-driven rules engine
  (Phase 2) are complete and tested. The `SpatialIndex` prefilter is now wired
  into the alert hot path: `AlertEngine` builds it by default and evaluates only
  the candidates it returns, so results are unchanged while exact distance
  computations drop. The `evaluations` counter instruments the PRD §18
  benchmark, which has not yet been measured on a large dataset or on hardware;
  `prefilter: false` remains available as a brute-force reference.
- The alert state machine (Phase 3) is complete and tested. Warnings are worded
  honestly — "restricted zone nearby, approximately X m from the mapped
  boundary, direction is uncertain" — because the MVP has no road graph, so
  `directionTrusted` is always `false` and the "ahead" wording is unreachable by
  design (ADR-008). The trigger margins (`locationMarginM`, `geometryMarginM`)
  exist for the uncertainty formula in PRD §8.4 but default to zero; calibrating
  them from measured speed and accuracy is outstanding.
- The rules engine returns a structured decision (explanation code, deciding
  rule, next transition instant, source status), but the alert message still
  surfaces only the allowed/prohibited boolean. Presenting the next transition
  time and the deciding rule to the rider belongs to the UI work (Phase 5).
- The regional-package models (`RuleSet`, `RegionManifest`) and their JSON forms
  are validated, but no runtime loader reads a `region-pack.zip` yet and no
  per-file SHA-256 is recomputed; the Krefeld data is still constructed in code.
  Wiring the pack loader is Phase 6 (Krefeld data onboarding), per ADR-005.
- `GeometryRole` semantics are enforced: the alert engine skips any feature
  whose role is not alert-eligible (only `legal_area` and `legal_corridor`),
  and a feature with no declared role is not eligible. The dataset must state
  the role; the app never infers one.
- The City of Krefeld bicycle-information WFS identifies pedestrian-zone line
  features, but its geometries are generalised for cartographic display
  (~1:10,000–1:20,000) and the endpoint returned HTTP 403 during this build, so
  those lines are not precise enough for a safety-critical geofence and were
  not used.
- A GPS geofence cannot guarantee exact curb-level detection; urban-canyon
  drift and map alignment require conservative buffers.
- **Background reliability is inherently best-effort and is not yet
  device-verified.** Monitoring is owned by the platform: an Android location
  foreground service and an iOS Core Location session, driven through one
  shared Flutter channel contract (ADR-011). The Dart contract test passes and
  the Android build compiles, but physical-device testing (PRD §12.5, §17.7) and
  the battery/latency measurements have **not** been run — see
  `docs/qa/BACKGROUND_LOCATION_DEVICE_REPORT.md`. Android may still kill the
  service under aggressive battery management, and iOS may suspend or terminate
  the app; the app reports these states honestly and promises no uninterrupted
  operation.
- Spoken warnings use the platform TTS engine; voice, accent and ducking
  behaviour vary by device and are untested on hardware.
- The "Run simulated test ride" developer tool uses synthetic, invented zones
  purely to exercise the rule engine — it is not real Krefeld data and is
  clearly labelled as such. It is gated behind `kDebugMode`, so it does not
  appear in release builds; the same applies to all other developer-only
  content, which was removed from the normal settings sheet.
- The screenshots are captured at a single device size (360 × 780 logical
  pixels, 3× density). The layouts are built with `SafeArea`, a single
  scrolling column and non-overflowing text, and are exercised by widget
  tests, but they have not been photographed on every phone size, on iOS
  hardware, or at the largest accessibility text scales.
- Accessibility was implemented structurally (semantics labels, 48 px minimum
  targets, text always paired with colour, no interaction required while
  cycling) but has not been audited with a screen reader or on a physical
  device.
- No analytics, accounts, statistics or navigation features are included by
  design.
