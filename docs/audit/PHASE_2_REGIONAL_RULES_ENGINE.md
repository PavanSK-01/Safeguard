# Phase 2 — Regional data architecture and rules engine

**Document:** RG-AUDIT-003
**Date:** 2026-11-30
**Scope:** The data-driven access-rule engine, the region / regional-package
models, the refactor of the hardcoded cycling-hours rule onto the engine, and
its tests.
**PRD reference:** RG-PRD-001 v1.0, §4.4, §6, §10, §15.1–15.3, §17.1, Gate 2.

This document records what was actually built and measured. Every claim is
traceable to a file in this repository and to a command that was run.

## 1. What Gate 2 requires

| Gate 2 requirement | Status |
| --- | --- |
| Krefeld time-window tests pass, including overnight semantics | ✅ `test/rules/rule_engine_test.dart` (cross-midnight windows) |
| Thursday exception passes | ✅ Thursday opens 21:00, not 19:00 |
| Timezone uses `Europe/Berlin` | ✅ `KrefeldRules.timezone`; DST tests through the bundled IANA DB |
| Rule/source status is evaluated | ✅ verified / unverified / revoked drive the decision |
| Conflicts are surfaced rather than guessed | ✅ equal-precedence disagreement ⇒ `unknown` + `conflict_unresolved` |

## 2. New rules module (`lib/rules/`)

Pure Dart, no Flutter or platform imports, so it runs headlessly in tests.

| File | Responsibility |
| --- | --- |
| `access_state.dart` | `AccessEffect` (the effect a rule *declares*) and `AccessState` (what the engine *returns*, including `unknown`). |
| `weekly_interval.dart` | One weekly local-time interval. Supports a single interval that **crosses midnight** (PRD §15.3). Start inclusive, end exclusive; validation and `HH:mm` parsing/formatting. |
| `access_rule.dart` | `AccessRule` — rule ID, jurisdiction, applicable feature IDs/classes, vehicle mode, `accessEffect`, IANA timezone, weekly intervals, effective dates, priority, legal sources, review status. `RuleStatus` = verified / unverified / revoked. |
| `rule_decision.dart` | `RuleDecision` — `accessState`, `ruleId`, `featureId`, `regionTimezone`, `localEvaluationTime`, `nextTransitionTimeUtc`, `sourceStatus`, stable `ExplanationCode`. |
| `rule_engine.dart` | `RuleEngine` — evaluates rules in the region's IANA timezone; class defaults; priority resolution; conflict surfacing; next-transition and next-opening queries. |
| `rule_set.dart` | `RuleSet` — the in-memory `rules.json` representation; builds the engine; JSON round-trip. |
| `krefeld_rules.dart` | The single source of truth for the Krefeld schedule, expressed as data, plus its `Region` record. |

## 3. New region module (`lib/domain/`)

| File | Responsibility |
| --- | --- |
| `region.dart` | `Region` (identity, country, display name, IANA timezone, versions, dates, sources) and `RegionStatus` (draft / pending_review / verified / stale / superseded / revoked / corrupt) with `enablesLiveAlerts`. |
| `region_manifest.dart` | `RegionManifest` — the machine-readable `region-pack.zip` contract, and `validate()`, the release gate. Rejects placeholders, non-semver versions, a wrong `coordinate_order`, missing/invalid per-file SHA-256 hashes, unknown IANA timezones, missing feature counts and a `review_due_at` before `reviewed_at`. |

## 4. Scheduling model (PRD §15.3)

The Krefeld permission is **not** modelled as independent daily booleans. Each
evening's permission is one interval that begins on the opening day and ends at
09:00 the following morning, crossing midnight:

| Opening day | Interval |
| --- | --- |
| Monday | Mon 19:00 → Tue 09:00 |
| Tuesday | Tue 19:00 → Wed 09:00 |
| Wednesday | Wed 19:00 → Thu 09:00 |
| Thursday | **Thu 21:00 → Fri 09:00** |
| Friday | Fri 19:00 → Sat 09:00 |
| Saturday | Sat 19:00 → Sun 09:00 |
| Sunday | Sun 19:00 → Mon 09:00 |

A single verified rule (`de-nw-kr-bicycle-permitted-window`, priority 100,
jurisdiction `DE-NW-KR-CITY`) carries all seven intervals and applies to the
`restricted_area` and `restricted_corridor` feature classes. Outside an interval
the feature-class default applies, which for a restricted pedestrian area is
`prohibited`.

## 5. Refactors (behaviour preserved)

| File | Change |
| --- | --- |
| `lib/models/zone.dart` | `ZoneEngine.cyclingPermitted` and `ZoneEngine.nextOpening` now delegate to `KrefeldRules.engine` instead of a hardcoded weekday `if`. **`cyclingPermitted` takes a UTC instant** (it previously took an ambiguous local `DateTime`); the region conversion happens inside the engine. |
| `pubspec.yaml` | Added `timezone: ^0.10.1` as a direct dependency (the maintained IANA database required by PRD §4.4; it was already present transitively). |
| `test/zone_engine_test.dart` | Time-window assertions now build instants from `Europe/Berlin` via `tz.TZDateTime`, so they assert the region timezone rather than the runner's local timezone. |

A latent defect was found and fixed while testing: the next-boundary search
never produced the end boundary of a **non-crossing** interval, so its transition
was mis-reported as the following week. It was harmless for Krefeld (all windows
cross midnight) but wrong for any daytime-only rule; the search now emits both
boundaries for every interval. `test/rules/rule_engine_test.dart` covers the
non-crossing case.

## 6. New tests

| File | Tests | Coverage |
| --- | --- | --- |
| `test/rules/rule_engine_test.dart` | 28 | Crossing-midnight interval semantics and Sunday→Monday wrap; every weekday at one minute before opening, exact opening, one minute after; the morning close at 08:59 / 09:00 / 09:01 after each opening day; Thursday 20:59 / 21:00 and Friday 00:30; verified / unverified / revoked status handling; class defaults; effective-date gating; equal- vs higher-priority conflicts and agreeing rules; next transition and next opening; `rules.json` round-trip; input validation. |
| `test/region_manifest_test.dart` | 12 | Release-candidate validation pass; `pending_review` fails release but passes structure; placeholder, semver, coordinate-order, missing-hash, malformed-hash, unknown-timezone, missing-count and date-order rejections; `RegionStatus` lifecycle and wire round-trip. |
| `test/rules/rule_engine_test.dart` (DST group) | included above | 19:00 local = 17:00Z in summer and 18:00Z in winter; a fixed UTC hour entering and leaving the window across the DST boundary; the 09:00 close on both sides of the spring-forward and fall-back nights; `Asia/Shanghai` proves the engine is not using a fixed offset. |

PRD §17.1 requires testing every weekday at each boundary and DST transition
dates using `Europe/Berlin`; both are covered above.

## 7. Build and test baseline (measured)

Environment: Flutter 3.35.3 stable, Dart 3.9.2, Windows.

| Command | Result |
| --- | --- |
| `flutter analyze` | **No issues found.** |
| `flutter test` | **165 / 165 pass** (was 125 before Phase 2; +40). |
| `python tools/measure_geojson.py assets/krefeld_zones.geojson` | Exit **0**, "NO GEOMETRY LOADED" (unchanged). |

## 8. Blockers and remaining work

- **The data gate remains open.** `assets/krefeld_zones.geojson` is empty by
  design, so live Krefeld alerts stay disabled (Gate 3). `KrefeldRules.region`
  is deliberately `pending_review`.
- **`RuleEngine` is not yet consulted by the alert engine for the decision
  message.** `ZoneEngine.cyclingPermitted` now routes through it, but the alert
  engine still consumes the boolean rather than the richer `RuleDecision`
  (`explanationCode`, `nextTransitionTimeUtc`). Surfacing that detail belongs to
  the alert state machine and wording work (Phase 3).
- **The regional package is not yet loadable at runtime.** The `RuleSet` /
  `RegionManifest` models and JSON forms exist and are validated, but no loader
  reads a `region-pack.zip` and no per-file SHA-256 is recomputed yet; the Krefeld
  data is still constructed in code. Wiring the pack loader is part of Phase 6
  (Krefeld data onboarding). ADR-005 covers the integrity strategy.
- **`timezone` is pinned to `^0.10.1`** while `0.11.x` exists; the upgrade is
  deliberately deferred so the bundled database version is reproducible.

## 9. Gate 2 verdict

Every item in §1 is met and measured (§6). Gate 2 is **complete**. Gate 3 (the
regional data gate) remains open and is unaffected by Phase 2; it is listed as a
blocker above.
