# Phase 1 — Geospatial foundation

**Document:** RG-AUDIT-002
**Date:** 2026-11-30
**Scope:** The geospatial domain module, the refactor of the existing zone model
onto it, and the geometry validation tool.
**PRD reference:** RG-PRD-001 v1.0, Gate 1.

This document records what was actually built and measured. Every claim is
traceable to a file in this repository and to a command that was run.

## 1. What Gate 1 requires

| Gate 1 requirement | Status |
| --- | --- |
| RFC 7946 coordinate contract enforced | ✅ `lib/domain/geometry_codec.dart` |
| Metric/geodesic calculation selected and tested | ✅ `lib/domain/geodesy.dart` + tests |
| Polygon holes and multipart geometry supported | ✅ `lib/domain/geometry.dart` |
| Line/corridor semantics documented | ✅ `lib/domain/geometry_role.dart` |
| Geometry validation tool works | ✅ `tools/measure_geojson.py` |
| Spatial index queries match brute-force reference | ✅ `test/geo/spatial_index_test.dart` |

## 2. New domain module (`lib/domain/`)

Pure Dart, no Flutter or platform imports, so it runs headlessly in tests.

| File | Responsibility |
| --- | --- |
| `coordinates.dart` | `GeoPosition` (named `longitude` / `latitude` fields, so axis order cannot be transposed) and `BoundingBox` (`of`, `containsPosition`, `intersects`, `containsBox`, `union`, `expandedMeters`). |
| `geodesy.dart` | The single metric implementation. `MeasurementMethod` (`geodesic_haversine`, `projected_local_tangent_plane`); `Geodesy.haversineMeters`, `pointToSegmentMeters` (clamps the projection parameter to the segment), `projectMeters` / `unprojectMeters`. Mean Earth radius 6371008.8 m. |
| `geometry.dart` | `sealed class Geometry` with `GeoPoint`, `LineString`, `MultiLineString`, `Polygon` (exterior + holes) and `MultiPolygon`. `ProximityResult` carries `distanceMeters`, `inside` and the `MeasurementMethod` that produced it. Point-in-polygon is even-odd ray casting that subtracts holes. |
| `geometry_role.dart` | `GeometryRole` (`legal_area`, `legal_corridor`, `reference_centerline`, `entry_boundary`, `road_network`) with `isAlertEligible`; `FeatureClass`; `ReviewStatus`. |
| `geometry_codec.dart` | RFC 7946 decode/encode. Rejects `GeometryCollection`, unsupported types, unclosed rings, rings with fewer than four positions, non-numeric and out-of-range coordinates. |
| `spatial_index.dart` | In-memory bounding-box grid (`SpatialIndex<T>`) used purely as a candidate prefilter; final distance is always computed against full-precision geometry. |

`GeometryCollection` is deliberately not modelled; the codec rejects it so it
can never enter the safety path half-parsed.

## 3. Refactors (behaviour preserved)

| File | Change |
| --- | --- |
| `lib/models/zone.dart` | `Zone` now stores a decoded `Geometry` instead of raw `paths`. `distanceToMeters` delegates to the geometry; `ZoneEngine.haversineMeters` delegates to `Geodesy`. Added an optional `GeometryRole? role`. **This closes gaps G1 (only the first ring was read) and G2 (holes were ignored).** |
| `lib/geometry/geometry_loader.dart` | `_validateGeometry` now delegates to `GeometryCodec.decode` and maps decode errors to problem strings, then checks the conservative Krefeld bounding box. Added validation of an unknown `properties.geometry_role`. Readiness classification (missing / invalid / unverified / verified) is unchanged. |
| `test/zone_engine_test.dart` | Updated to the new `Zone` API; time-window, readiness and haversine assertions unchanged in intent. |

All pre-existing behaviours — the weekly time rule, readiness mapping, alert
bands and cooldowns, GPS gating and the widget tests — continue to pass after
the refactor.

## 4. New tests

| File | Coverage |
| --- | --- |
| `test/geo/geodesy_test.dart` | Known-distance fixtures (0.001° latitude ≈ 111.2 m; 0.001° longitude at 51.33° ≈ 69.6 m), symmetry, point-to-segment nearest point, endpoint clamping, zero-length segment, project/unproject round-trip and axis orientation, `MeasurementMethod` wire labels. |
| `test/geo/geometry_test.dart` | Polygon containment (inside / outside / edge / hole), hole subtraction, MultiPolygon contains / bounds / nearest part, LineString and MultiLineString nearest segment, GeoPoint, type names, exposed holes, `ProximityResult.method`, bounding-box union / expansion / intersection / empty rejection. |
| `test/geo/geometry_codec_test.dart` | Decode of all five supported types (including a polygon with a hole), rejection of `GeometryCollection`, unsupported types, unclosed rings, short rings, out-of-range and non-numeric coordinates and single-position lines; decode → encode → decode round trip. |
| `test/geo/spatial_index_test.dart` | 20 × 20 point grid; index candidate set is a superset of every brute-force true match with no duplicates; exact post-filter equals brute force across radii 50 / 200 / 500 / 1000 m; cell-boundary straddler; multipart extent; empty index. |

## 5. Geometry validation tool (`tools/measure_geojson.py`)

Rewritten from a length helper into a structural validator usable directly as a
CI gate. It returns a non-zero exit code on any error. It checks the
FeatureCollection root, unique ids, required properties, allowed feature types,
supported geometry types (`GeometryCollection` rejected), finite WGS 84-range
`[lon, lat]` pairs, closed rings with at least four positions, holes and
multipart parts, and prints per-feature geodesic lengths with restricted /
always-permitted counts.

Measured behaviour:

| Input | Result |
| --- | --- |
| `assets/krefeld_zones.geojson` (empty) | Prints `NO GEOMETRY LOADED — do not enable live alerts.`, exit code **0**. |
| A malformed fixture (missing id, bad type, short ring) | Prints three per-feature errors, exit code **1**. |

## 6. Build and test baseline (measured)

Environment: Flutter 3.35.3 stable, Dart 3.9.2, Windows.

| Command | Result |
| --- | --- |
| `flutter analyze` | **No issues found.** |
| `flutter test` | **125 / 125 pass** (was 72 before Phase 1). |
| `python tools/measure_geojson.py assets/krefeld_zones.geojson` | Exit **0**, "NO GEOMETRY LOADED". |

## 7. Blockers and remaining work

- **`SpatialIndex` is not wired into the monitoring hot path.** The alert
  engine still compares against every feature directly. Correctness is
  unaffected at the current feature count; the index is a performance
  prefilter (ADR-002). Wiring it in is deferred until the regional package
  exists (Phase 2).
- **`GeometryRole` alert-eligibility is not yet enforced by the alert engine.**
  The role is modelled and validated but a `reference_centerline` would still be
  evaluated. Until Phase 2/3 enforces the gate, only alert-eligible features
  should be placed in the dataset.
- **The data gate remains open.** `assets/krefeld_zones.geojson` is empty by
  design, so live Krefeld alerts stay disabled until authoritative City of
  Krefeld geometry is obtained (Gate 3).
- **Phase 2 onward is not started:** the regional package / manifest, the
  data-driven rules engine (G4, G7), the alert state machine and wording
  (G8, G11), the fix/uncertainty model (G9, G10), native monitoring, the UI
  work (G12–G14) and the data onboarding (G17).

## 8. Gate 1 verdict

Every item in §1 is met and measured (§6). Gate 1 is **complete**. The gates
that remain open (notably Gate 3, the data gate) are unaffected by Phase 1 and
are listed as blockers above.
