# ADR-008 — Future map-matching engine evaluation

- **Status:** Deferred (not in MVP)
- **Date:** 2026-11-30
- **PRD:** §9, §8.5, P2

## Context

Road-network matching and network distance would allow wording such as
"X m ahead along your route" and reduce false positives on parallel streets.
It requires a routable offline graph, map-matching against a sequence of fixes,
and confidence thresholds. The PRD places it after the geofence MVP.

## Options

1. **Valhalla** — tiled graph, regional extracts, map matching, bicycle costing,
   designed for mobile use. Preferred first candidate.
2. **OSRM** — strong map-matching test fixtures; hosted trace matching would
   transmit location (privacy-unacceptable by default).
3. **GraphHopper** — repository states official offline routing is no longer
   supported; not selected without a new assessment.

## Decision

Do **not** implement road matching in the MVP. When it is scheduled, benchmark
**Valhalla first** for build size, memory, startup, latency, licence and
Android/iOS integration; use **OSRM** only as an offline test-fixture
comparison. Do not adopt OSRM's hosted matching (it sends GPS to a server).
Never use GraphHopper offline without a fresh feasibility study.

## Consequences

- MVP distance is proximity-only, labelled honestly (ADR-007).
- Direction-dependent wording stays disabled until a validated match exists.

## Verification

Deferred. Requires a documented spike with measured build size, memory,
startup and latency before adoption.
