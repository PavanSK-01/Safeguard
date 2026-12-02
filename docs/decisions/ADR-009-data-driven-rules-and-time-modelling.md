# ADR-009 — Data-driven access rules and cross-midnight time modelling

- **Status:** Accepted (MVP scope)
- **Date:** 2026-11-30
- **PRD:** §4.4, §10, §15.3, Gate 2

## Context

The MVP must apply Krefeld's cycling-permission schedule: cycling is permitted in
the listed pedestrian areas from 19:00 to 09:00 the following morning, except on
Thursdays, when the window opens at 21:00. The schedule must be evaluated in the
region's IANA timezone (`Europe/Berlin`), and PRD §15.3 requires that the
overnight permission is **not** modelled as unrelated independent daily
booleans. The PRD also requires the rule to be data (rule ID, jurisdiction,
effect, timezone, weekly intervals, effective dates, exceptions, priority,
review status) rather than code, so new cities and future rule changes do not
require a new app build.

The pre-existing implementation hardcoded the schedule as a weekday `if`
statement returning a boolean, and had no concept of an evaluated state, a
review status, timezone handling or conflicts.

## Options

1. **Keep a hardcoded boolean function** and add the Thursday branch inline.
2. **Data-driven rules**: a JSON-serialisable `AccessRule` schema evaluated by a
   pure `RuleEngine`, with the overnight window modelled as a single
   cross-midnight interval per opening day.
3. **Per-day booleans**: a `Map<weekday, bool>` for "permitted today", plus a
   separate evening/morning split.

## Decision

Adopt **option 2**. Rules are data (`RuleSet` ⇄ `rules.json`), each carrying its
own ID, jurisdiction, applicable feature IDs/classes, vehicle mode, effect,
IANA timezone, weekly intervals, effective dates, priority, legal sources and
review status. A pure, headless `RuleEngine` evaluates them in the region
timezone using the bundled IANA database and returns a structured
`RuleDecision` (`accessState`, `ruleId`, `regionTimezone`,
`localEvaluationTime`, `nextTransitionTimeUtc`, `sourceStatus`,
`explanationCode`).

The Krefeld permission is represented as **seven cross-midnight intervals** (six
ordinary 19:00→09:00, one Thursday 21:00→09:00). Interval start is inclusive and
end is exclusive.

Option 3 is rejected because a per-day boolean cannot represent the window that
spans midnight: it would double-count or drop the morning tail and cannot
express "permitted from 19:00 until 09:00 tomorrow" as one fact.

## Consequences

- The schedule is authored once, in data, and is JSON-serialisable, so the same
  rules can be shipped inside a regional package and reloaded without recompiling
  the app (§6).
- The engine performs no I/O and holds no clock, so it is fully unit-testable
  headlessly and deterministic across runner timezones.
- The engine distinguishes a *declared effect* from an *evaluated state* and can
  return `unknown` — it never guesses a legal outcome when no verified rule
  covers the feature or two rules of equal precedence disagree (§10.3).
- Only `verified` rules produce a definitive decision; `unverified` rules yield
  `unknown` and `revoked` rules are ignored.
- `timezone` becomes a direct dependency; the version is pinned so the bundled
  database is reproducible.

## Verification

`test/rules/rule_engine_test.dart` asserts the full weekly window (every weekday
at each boundary, the Thursday exception, Friday 00:30 and the morning close
after each opening day), correct behaviour across the spring-forward and
fall-back nights through `Europe/Berlin`, timezone independence from the runner
(`Asia/Shanghai`), verified / unverified / revoked status handling, and conflict
surfacing (`accessState == unknown`, `explanationCode == conflict_unresolved`).
Gate 2 is met and recorded in `docs/audit/PHASE_2_REGIONAL_RULES_ENGINE.md`.
