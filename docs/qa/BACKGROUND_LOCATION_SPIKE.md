# Background-location feasibility spike (Phase 0)

**Document:** RG-QA-SPIKE-001
**Date:** 2026-11-30
**PRD:** §12.5, Gate 0, Gate 4

This is the mandatory spike procedure from PRD §12.5. It must be executed on
**physical devices**. It has **not** been executed at the time of writing; the
code observability it needs is provided, and results must be recorded here or in
a dated results file.

## Why a spike is required

An "active" app screen is **not** evidence that background location updates are
arriving. Android foreground services can be killed under aggressive battery
management; iOS can suspend or terminate a backgrounded app. The architecture
(ADR-003, ADR-004) cannot be finalised until the real lifecycle is observed.

## Observability provided by the app

A debug-only diagnostics panel reports, live:

- monitoring state (off / ready / limited) and the limitation reason;
- total fixes received and time since the last fix;
- last fix accuracy (m), latitude/longitude rounded for display only;
- whether location services are enabled and the permission level.

Open it from the settings sheet (visible only in debug builds).

## Procedure (one platform at a time)

1. Install a debug build on the device. Grant location while-in-use, then
   **Allow all the time** for background.
2. Disable battery optimisation / power saving for Rider Guard.
3. Open Rider Guard, tap **START MONITORING**, and note the diagnostics values.
4. Switch to a second app (or lock the screen).
5. Travel a route for at least 1 km, crossing at least one known coordinate.
6. Observe whether the fix counter and last-fix age keep advancing.
7. If a test coordinate is loaded, confirm a native notification banner appears
   with the app backgrounded.
8. Return to Rider Guard and check that session status is reconstructed
   correctly (monitoring still active, fix age sane).
9. Repeat under low-power mode, with notification permission denied, with
   approximate-only location, and with location services disabled.
10. Terminate the app (swipe away) and, where the platform allows, force-stop,
    and record whether monitoring recovers.
11. Tap **STOP MONITORING** and confirm updates cease (fix counter stops, the
    foreground notification disappears on Android).

## Results template

| Field | Value |
| --- | --- |
| Device / model | |
| OS version | |
| Build (commit) | |
| Steps followed | |
| Fixes continued while backgrounded? | |
| Banner shown while backgrounded? | |
| Status reconstructed on resume? | |
| Behaviour under low-power mode | |
| Behaviour when permission revoked mid-session | |
| Behaviour after termination / force-stop | |
| Monitoring stopped cleanly? | |
| Notes / surprises | |

**Required matrix (PRD §17.7):** two Android devices from different
manufacturers; one current and one older supported iPhone.

## Known limitations to record honestly

- Force-stop cannot be assumed recoverable on Android.
- iOS suspension/termination cannot be prevented.
- Exact behaviour differs by OEM and OS version; results are per-device.
