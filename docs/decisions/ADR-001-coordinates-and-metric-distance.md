# ADR-001 — WGS 84 / GeoJSON exchange and metric distance strategy

- **Status:** Accepted
- **Date:** 2026-11-30
- **PRD:** §5.2, §5.3, §5.7, Gate 1

## Context

Rider Guard must measure metres between a device fix and legal restriction
geometry. Two strategies are permitted by the PRD: WGS 84 ellipsoidal geodesic
calculations, or a local projected CRS with an explicit transformation
pipeline. The prototype already used haversine plus a local equirectangular
projection for point-to-segment distance, but this was undocumented and
untested against fixtures.

## Options

1. **Geodesic (WGS 84) throughout.** Haversine for point-to-point; local
   equirectangular projection about the fix latitude for cross-track /
   point-to-segment distance. No projection dependency.
2. **Local projected CRS (ETRS89 / UTM 32N, EPSG:25832) via a proj4-style
   transform.** Accurate for the Krefeld extent; adds a transform dependency and
   must be re-derived per region.

## Decision

Adopt **option 1**. Interchange uses RFC 7946 GeoJSON, WGS 84, coordinate order
`[longitude, latitude]`. Distances are computed geodesically. For
point-to-segment distance the engine projects the fix and the segment endpoints
into a local tangent plane (equirectangular) about the fix latitude, computes
the perpendicular distance to the segment (clamped to the endpoints), then
applies the WGS 84 mean radius. This is accurate to well under 1 m for the
street-scale distances Rider Guard reports at Krefeld's latitude.

The local projected-CRS route is **not** hardcoded globally; a future region at
extreme latitude or requiring sub-metre legality could add EPSG:25832 for
Krefeld specifically, behind the same tested interface.

## Consequences

- No projection library dependency; the engine stays pure Dart and headlessly
  testable.
- Every distance result carries a `measurementMethod` string so the caller
  cannot mistake geodesic proximity for route distance.
- Sub-metre legal precision is not claimed. The PRD does not require it
  (§5.5, §8.3).

## Verification

- Known-point fixtures: 0.001° latitude ≈ 111.2 m; 0.001° longitude at 51.33° ≈
  69.6 m (tests in `test/geo/`).
- Point-on-line → 0 m; point-inside-polygon → 0 m; nearest-segment vs nearest
  vertex distinguished by fixture.
- Round-trip: project → unproject returns the original point within tolerance.
