# ADR-007 — Alert-distance semantics and uncertainty policy

- **Status:** Accepted
- **Date:** 2026-11-30
- **PRD:** §8.3, §8.4, §8.5, §11.1, §11.2, Gate 5

## Context

The prototype alerted purely on geometric distance and always said "ahead",
which the PRD forbids without reliable direction/route evidence (§8.5, §11.2).
Location accuracy, fix age and geometry-source precision all affect whether a
warning is trustworthy.

## Options

1. Geometric proximity, fixed wording.
2. Uncertainty-aware proximity with honest, quality-dependent wording.
3. Route/road-matched distance (requires a road graph — out of MVP scope).

## Decision

Adopt **option 2**. Rules:

- The measurable value is **geometric proximity to the mapped legal boundary in
  metres**, measured geodesically (ADR-001). It is never called "route
  distance" or "distance ahead".
- Wording is chosen by location and direction confidence:
  - direction unreliable → "restricted zone **nearby** — approximately X m from
    the mapped boundary".
  - direction reliable → "pedestrian zone **ahead** — approximately X m along
    your matched route" **only** when a validated road match exists (not in the
    MVP; MVP has no road graph, so "ahead" is not used).
  - location uncertain → "**Location uncertain** — a known restricted zone may
    be nearby".
- A conservative trigger distance is
  `configured_warning_distance + location_margin + geometry_margin + speed × (fix_age + processing_delay)`.
  This is a policy, not a claim that the true position is bound by the reported
  radius.
- Rounded distances are shown only when uncertainty is small relative to the
  distance; otherwise qualitative "nearby".

## Consequences

- The alert engine must carry fix quality, geometry quality and (nullable)
  direction confidence into the decision, and the message builder must select
  wording from those inputs.
- No false ETA or "ahead" claim in the MVP.

## Verification

`test/` covers: no alert when permitted; alert when prohibited; no duplicate
storm across a continuous approach; hysteresis at a band boundary; re-arming
after leaving and returning; no "ahead" wording without direction confidence.
