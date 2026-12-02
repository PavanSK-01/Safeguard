# ADR-006 — Source and licence separation (municipal vs OSM)

- **Status:** Accepted
- **Date:** 2026-11-30
- **PRD:** §6.2, §7.3

## Context

Rider Guard combines layers with different legal provenance: official
municipal cycling restrictions (Layer A), a road network that may come from
OpenStreetMap (Layer B), and optional presentation tiles (Layer C). OSM data is
licensed ODbL and carries share-alike/derivative-database obligations;
municipal GIS data may be under different terms.

## Options

1. Merge all layers into one distributable database.
2. Keep layers logically and physically separate; combine only at runtime.

## Decision

Adopt **option 2**. Layer A (legal restrictions) is authored from official
sources with per-source licence records. Layer B (road network) is not bundled
in the MVP. Layer C is not required for the safety engine and is absent. No
single distributable database mixes ODbL and municipal data until licence
compatibility is reviewed. Required attributions are recorded per source and
surfaced in the app.

## Consequences

- No derivative-database obligation is triggered by the MVP, which bundles no
  OSM data.
- The region-pack schema carries explicit `sources` and `licences` records so
  obligations travel with the data.

## Verification

Reviewed at region-pack release (§16.3, §7.3). No OSM data is present in the
repository today.
