# Rider Guard — AI Agent Handoff

Start with `docs/Rider_Guard_PRD_v1.0.md`. It is the authoritative implementation specification.

## Included materials

- `docs/Rider_Guard_PRD_v1.0.md` — complete product and engineering requirements.
- `source/krefeld_rider_guard/` — existing Flutter prototype source. Inspect before modifying.
- `visual-references/current-app-off-state.png` — existing OFF screen.
- `visual-references/current-app-active-limited-state.png` — existing active/limited screen.
- `visual-references/current-settings-sheet.png` — existing settings sheet.
- `visual-references/dribbble-brand-reference.png` — typography, colour and visual-design inspiration.
- `visual-references/rider-guard-logo-exploration-not-final.png` — optional logo exploration, not an approved final asset.

## Important

The existing `assets/krefeld_zones.geojson` is intentionally empty. Do not invent Krefeld coordinates, feature lengths, boundaries or legal interpretations. The app must remain in a limited/not-ready state until authoritative geometry has been obtained, reviewed and packaged.

Implement the PRD in phases. Prove Android and iOS background-location behaviour on physical devices. Do not claim production readiness until the PRD release gates pass.
