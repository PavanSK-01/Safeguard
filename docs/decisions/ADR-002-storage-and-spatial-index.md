# ADR-002 — Storage and spatial indexing

- **Status:** Accepted
- **Date:** 2026-11-30
- **PRD:** §5.8, §15, §18, Gate 1

## Context

The PRD recommends a local SQLite/GeoPackage spatial index (R-tree) to
preselect nearby candidate features, and requires that candidate selection
never drop a true match inside the search envelope. The Krefeld MVP has a small
feature count (12 restricted + 6 always-permitted). The prototype had no index
and compared every fix against every feature.

## Options

1. **GeoPackage + SQLite R-tree** (`sqflite` / `sqlite3` + R-tree). Matches the
   PRD recommendation; adds a native dependency and does not run in the plain
   Dart headless test VM without a ffi/sqlite3 build.
2. **In-memory bounding-box grid index** over the parsed feature list.
   Dependency-free, deterministic, fully headless-testable, provably equivalent
   to brute force.
3. **No index** (status quo).

## Decision

Adopt **option 2 for the MVP**: an in-memory uniform grid index keyed by
feature bounding boxes, expanded by the query radius before lookup. Final
proximity is always computed against the original full-precision geometry — the
index is a pure prefilter. Feature data is exchanged as a versioned JSON pack
and parsed at load time. GeoPackage/SQLite (option 1) is deferred to the
regional-scaling milestone.

## Consequences

- No native storage dependency; the index is unit-testable against a
  brute-force reference in the standard Flutter test runner (satisfies Gate 1).
- The index is rebuilt on load; acceptable for the MVP feature count. The
  performance target (§18: p95 < 50 ms for ≥10,000 features) is **not yet
  demonstrated** and is a documented limitation.
- A migration ADR is required before large regions ship.

## Verification

- `test/geo/spatial_index_test.dart` compares index candidates against a
  brute-force scan for every fix in a generated grid and asserts the index
  never omits a feature whose true distance is within the query radius.
- Features straddling cell boundaries and multipart bounding boxes are covered.
