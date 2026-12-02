# ADR-004 — Dart vs native evaluation on the background critical path

- **Status:** Accepted (option 1) — narrowed by Phase 4; device spike still outstanding
- **Date:** 2026-11-30 (updated 2026-12-02)
- **PRD:** §12.4, §12.5, §8, Gate 4

## Context

The geospatial and rule evaluation currently runs on the Dart isolate inside the
`MonitoringController`. On Android the foreground service keeps the process
alive, so Dart callbacks fire. On iOS, a backgrounded or suspended app may not
execute Dart callbacks reliably; a native `CLLocationManager` delegate may be
the only code guaranteed to run.

## Options

1. **Dart-only evaluation** (status quo) while a platform service keeps the
   process alive.
2. **Native evaluator** (Kotlin/Swift) duplicating proximity + rule logic.
3. **Shared audited core** (e.g. a compiled Rust/C core) invoked from both.

## Decision

Keep **option 1** for the MVP while the ADR-003 spike has not disproven it. If
and only if the spike shows Dart callbacks are dropped while suspended, choose
option 3 over option 2: duplicating rule semantics in two native languages
without a shared core is the highest-risk path for a safety feature.

Any move to option 2 or 3 **requires parity tests** proving identical decisions
on the same inputs against the Dart reference implementation.

**Update (2026-12-02, Phase 4).** The native acquisition bridges (ADR-011) do
**not** change this decision: they acquire fixes and report lifecycle and
permission state only, and evaluate no geometry, rule or alert. There is exactly
one evaluator and it remains Dart. Option 1 is therefore the chosen option for
the MVP, not a conditional placeholder; options 2 and 3 stay unselected and
would still require parity tests if ever adopted.

## Consequences

- No duplicated rule logic while Dart evaluation remains viable.
- The engine is written to be portable (`lib/domain/` has no Flutter imports),
  so it can be lifted into a shared core later without rewriting semantics.

## Verification

Option 1 is verified structurally: `lib/domain/`, `lib/rules/` and `lib/alert/`
carry no Flutter or platform imports, and the native bridges contain no
geometry, rule or alert code. The residual question — whether a suspended iOS
app still receives Dart fix callbacks — can only be answered by the ADR-003
device spike, which is **not yet executed**. Until then that ADR is accepted for
the MVP, and options 2 and 3 remain closed.
