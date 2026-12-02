# ADR-005 — Regional package integrity and update strategy

- **Status:** Accepted (MVP scope)
- **Date:** 2026-11-30
- **PRD:** §6.3, §6.6, Gate 3

## Context

The PRD recommends signed regional packages with per-file hashes,
atomic install, rollback protection and key rotation, preferring a
TUF-compatible framework. The MVP ships Krefeld data, which is **not yet
available** (the asset is intentionally empty).

## Options

1. **Full TUF-style signed update service** with a CDN and key management.
2. **Bundled offline JSON pack** with a provenance object and declared SHA-256
   hashes, no remote update in MVP.
3. Custom signing scheme.

## Decision

Adopt **option 2 for the MVP**. A region pack is a directory/asset containing a
`manifest.json` (schema version, region id, timezone, versions, timestamps,
status, CRS, coordinate order, feature counts, per-file SHA-256) plus the
feature data. Integrity of a bundled pack is verified by recomputing the
declared hashes at load. There is **no network update path in the MVP**, so
rollback/downgrade protection is not yet applicable.

A signed, remotely-updatable pack (option 1, TUF-compatible) is required before
any non-bundled region ships; adopting option 3 is explicitly rejected because
inventing a cryptographic protocol is an anti-pattern.

## Consequences

- No network is required for geospatial evaluation (§6.6, §13.4, §18).
- No attack surface from a download path yet.
- `pending_review` / `verified` / `stale` / `revoked` statuses are modelled in
  the manifest so the runtime can refuse alerts from non-verified packs.

## Threat model (MVP)

Bundled assets are protected by the application signing chain. The realistic
threat is a *wrong or stale* dataset, mitigated by the manifest status and the
"alert-eligible only when verified" gate, not by cryptography.

## Verification

`test/` asserts that a pack whose declared hash does not match, or whose status
is not `verified`, never enables alerts.
