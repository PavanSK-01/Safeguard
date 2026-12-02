# Physical-device background-monitoring report

**Document:** RG-QA-DEVICE-001
**Date:** 2026-12-02
**PRD:** §12.5, §17.7, §18, Gate 4
**Phase 4 requirement:** §D (feasibility testing), §E (measurement)
**Procedure:** `docs/qa/BACKGROUND_LOCATION_SPIKE.md` (RG-QA-SPIKE-001)

> **Status: NOT EXECUTED.** No physical Android or iOS device was available in
> this environment. This file is the report **template** and the evidence
> checklist the spike must be recorded against. No result below may be filled
> in from an emulator, a simulator, a unit test or an assumption. Until both
> platforms are recorded here as **PASS** (or as a recorded OS limitation),
> Phase 4 is **not** production-ready and live pedestrian-zone warnings stay
> disabled (Gate 3 remains open independently).

An emulator or simulator is **not** a physical device and cannot substitute.
Aggressive OEM battery managers, real GPS acquisition and real lock-screen
behaviour are the properties under test and only exist on hardware.

## 1. Required hardware matrix (PRD §17.7)

| Slot | Platform | Requirement | Device used | Status |
| --- | --- | --- | --- | --- |
| A1 | Android | A physical device, manufacturer X | — | ⬜ not run |
| A2 | Android | A second physical device from a **different** manufacturer | — | ⬜ not run |
| I1 | iOS | A current supported iPhone | — | ⬜ not run |
| I2 | iOS | One older supported iPhone (if available) | — | ⬜ not run |

The Phase 4 acceptance in the task is the minimum: **at least one Android and
one iPhone physical device**. The full §17.7 matrix is required before release.

## 2. Build under test

Record once per report; every device row references it.

| Field | Value |
| --- | --- |
| App build | debug (`flutter build apk --debug` / Xcode debug) |
| Commit hash | |
| `flutter` / Dart version | 3.35.x / 3.9.x |
| Region pack version | (empty dataset — no live warnings) |
| Date of test | |

Prerequisites, per device, before starting the procedure:

- Location **while in use** granted, then **Allow all the time** (Android) /
  **Always** (iOS).
- Battery optimisation **disabled** for the app (Android) unless the run is
  specifically the "battery saver enabled" scenario.
- The app installed as a debug build so the diagnostics panel is visible.

## 3. Scenario matrix (Phase 4 §D)

For each device, run every row. Record the observed result and classify it.

| # | Scenario | Android A1 | Android A2 | iOS I1 | iOS I2 |
| --- | --- | --- | --- | --- | --- |
| 1 | Flink open in the foreground | | | | |
| 2 | Rider Guard in the background (Flutter interface not visible) | | | | |
| 3 | Screen locked | | | | |
| 4 | Screen unlocked, Rider Guard in the foreground | | | | |
| 5 | GPS temporarily unavailable (tunnel / indoor) | | | | |
| 6 | Location permission revoked mid-session | | | | |
| 7 | Notifications disabled | | | | |
| 8 | Battery saver / low-power mode enabled | | | | |
| 9 | Application force-closed (swipe away; Android force-stop) | | | | |
| 10 | Device restart | | | | |
| 11 | Monitoring stopped and restarted | | | | |

Expected behaviour for each row (what a **pass** looks like) is described in
`docs/background/BACKGROUND_LIFECYCLE.md` §6 and §7. Record the actual
observation, not the expectation.

## 4. Observation form (per device)

Copy this block once per device.

```
Device / model:
Manufacturer:
OS version + build:
OEM battery profile (if any):
Build / commit:
Diagnostics path used: settings sheet → diagnostics panel

1  Flink foreground .................... fixes continue? ___
2  Rider Guard background ............. fixes continue? ___  cadence ___
3  Screen locked ...................... fixes continue? ___  latency ___
4  Screen unlocked .................... status reconstructed? ___
5  GPS unavailable .................... detected? ___  recovered? ___  recovery time ___
6  Permission revoked mid-session ..... detected? ___  session state shown: ___
7  Notifications disabled ............. warning surfaced honestly? ___
8  Battery saver enabled .............. interval changed? ___  missed updates ___
9  Force-closed ....................... recovered? ___  (expected: no, Android)
10 Device restart ..................... recovered? ___  (expected: no, by design)
11 Stop / restart monitoring .......... stopped cleanly? ___  restarted once? ___
    Single-session check .............. reopening the UI created a second session? ___
    Battery-optimisation state ........ ___

Fix counter while backgrounded:      ___
Last-fix age (worst case):           ___
Foreground notification visible?     ___ (Android)
Notes / surprises:
```

## 5. Measurement tables (Phase 4 §E)

Only fill these from measured data. If a value was not measured, write
**not measured** — do not estimate. Format: median (p95) where samples exist.

| Metric | Android A1 | Android A2 | iOS I1 | iOS I2 |
| --- | --- | --- | --- | --- |
| Location update interval, moving near a feature (target 5 s) | | | | |
| Location update interval, moving far from features (target 10 s) | | | | |
| Location update interval, stationary (target 30 s) | | | | |
| Horizontal accuracy — median / p95 (m) | | | | |
| Location fix age at evaluation (target < 5 s while moving) | | | | |
| Missed updates (gaps > 2× the policy interval) per 30 min | | | | |
| Notification latency, fix → OS banner (s) | | | | |
| Battery consumption over a representative shift (60 / 120 min) | | | | |
| Recovery time after a GPS interruption (s) | | | | |

**Battery method.** Record the starting and ending battery percentage over a
fixed-duration delivery-style ride with the screen mostly off and Flink open.
State the device, the ride duration and whether the screen was on. Do **not**
publish a universal battery target — the PRD forbids it; report the measured
figure for the tested device only.

## 6. Operating-system limitation vs application defect

Every failing row must be classified, because the two require different actions.

| Class | Meaning | Action |
| --- | --- | --- |
| **OS limitation** | The platform does not permit the behaviour by design (e.g. Android force-stop cannot be recovered; iOS may suspend a backgrounded app). | Document; ensure the app reports it honestly and does not promise it. |
| **App defect** | The app could have behaved correctly but did not (e.g. a duplicate session, a missed restart it should have handled, a warning not shown while it should have been). | Raise a defect, fix in code, re-test. |
| **Inconclusive** | Result not repeatable, or a measuring instrument failed. | Re-run with more samples. |

Record the classification next to each failing row in the observation form.

## 7. Evidence to attach

- A screen recording of scenarios 2, 3 and 9 on each device.
- The diagnostics panel photographed before and after each background run.
- A note of the exact OS permission dialogs encountered (Android 11+ routes
  background location to a settings page; iOS shows the Always prompt).
- For any Android background start refused by the OS, the recorded reason
  string from the diagnostics panel.

## 8. Recording rules

- One report per device run; keep the raw form, do not summarise away a failure.
- State the build and date; a result is meaningless without them.
- Mark every unmeasured cell explicitly. Fabricated or copied numbers invalidate
  the whole report.
- Until all four matrix slots are recorded, keep `docs/decisions/ADR-003` and
  this document's status line unchanged and Gate 4 **open**.
