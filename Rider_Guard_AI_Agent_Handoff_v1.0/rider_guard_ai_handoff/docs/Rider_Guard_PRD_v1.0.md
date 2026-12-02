# Rider Guard — Product Requirements Document

**Document:** RG-PRD-001  
**Version:** 1.0  
**Date:** 29 November 2026  
**Status:** Implementation baseline — subject to the data, legal and device-validation gates in this document  
**Product:** Rider Guard  
**Initial deployment region:** Krefeld, North Rhine-Westphalia, Germany  
**Platforms:** Android and iOS  
**Application framework:** Flutter / Dart, with native platform services where required  
**Primary audience:** AI coding agent / engineering team

---

## 0. Instructions to the AI coding agent

You are the lead mobile engineer, geospatial engineer, privacy engineer and QA engineer responsible for implementing Rider Guard.

You are being given this PRD together with an existing Flutter prototype ZIP. **Inspect the actual repository before changing it.** The existing project is the starting point; do not discard it or create an unrelated mock application.

Your task is to implement a working, testable product in small increments. Do not stop after generating a plan, architecture diagram, Figma screen or static mockup. Modify the code, run its tests, document what works and clearly identify anything that remains incomplete.

### Mandatory agent behaviour

1. Inspect every existing project file, including `lib/main.dart`, `pubspec.yaml`, `README.md`, `NOTICE.md`, `assets/krefeld_zones.geojson`, `geometry_manifest.template.json` and `tools/measure_geojson.py`.
2. Preserve useful existing work, but refactor unsafe or inadequate implementations rather than preserving them merely for compatibility.
3. Never invent geographic coordinates, surveyed lengths, road widths, entrances, legal interpretations, source licences or verification dates.
4. Never treat a non-empty GeoJSON file as proof that a region is verified.
5. Never display “ready”, “protected” or an equivalent success state unless every mandatory readiness condition is satisfied.
6. Do not upload current or historic rider GPS coordinates, delivery routes or delivery addresses to a server.
7. Do not integrate with, inspect, automate or modify Flink. Rider Guard is a separate application that works alongside it.
8. Do not add an intrusive draw-over-app overlay. Use normal operating-system notifications.
9. Do not promise uninterrupted background operation. Android and iOS have different lifecycle and permission constraints; prove behaviour on real devices.
10. Verify current platform APIs, package maintenance, licences and store-policy implications before selecting dependencies. Do not blindly copy old package versions from the prototype.
11. If a requirement cannot be implemented safely, report the limitation and expose a truthful `LIMITED` state. Do not simulate success.
12. Keep implementation decisions, assumptions and deviations in `docs/decisions/` as Architecture Decision Records (ADRs).

### Required execution sequence

- Phase 0: repository audit and background-location feasibility spike.
- Phase 1: data model, geometry validation and coordinate engine.
- Phase 2: local regional package and time-rule engine.
- Phase 3: notification state machine and privacy controls.
- Phase 4: native Android/iOS active-session monitoring.
- Phase 5: UI redesign and accessibility.
- Phase 6: Krefeld data onboarding and real-device validation.
- Phase 7: release preparation and documentation.

Do not claim the product is operationally ready until the release gates in Section 21 have passed.

---

# 1. Product overview

## 1.1 Product vision

Rider Guard is a minimal, privacy-first bicycle safety assistant. During an explicitly activated delivery shift, it monitors the device’s location locally, compares that location with verified pedestrian-zone restriction data, evaluates the applicable local cycling-access rules and issues a timely warning when a rider approaches a known restricted area at a time when cycling is prohibited.

Rider Guard must be designed for more than Krefeld. The application should be able to support new cities and countries by installing validated regional data packages, without requiring a separate application build for every city.

## 1.2 Core user experience

The ideal workflow is:

1. The rider opens Rider Guard before a shift.
2. The rider selects or confirms the region whose verified data is installed.
3. The app explains any missing permissions or data.
4. The rider taps **Start monitoring**.
5. The rider switches to Flink or another delivery app.
6. Rider Guard processes location updates on the device.
7. When a known restricted area is relevant, Rider Guard sends a short notification, vibration and optional spoken warning.
8. The rider can stop monitoring at any time.

The app must not require the rider to look at or operate the phone while cycling.

## 1.3 Product positioning

Rider Guard is a **known-restriction warning assistant**, not:

- a certified navigation system;
- a substitute for road signs, traffic regulations or rider judgement;
- a complete real-time road-closure service;
- a guarantee that every restriction in a city is represented;
- an application that integrates with a delivery company’s internal systems;
- a live location-sharing or fleet-tracking platform.

The interface and legal text must never imply that the absence of an alert means a road is legally safe to cycle on.

## 1.4 Product principles

1. **Local-first:** live positioning and restriction evaluation occur on the device.
2. **Evidence-first:** only source-backed, reviewed geometry can be marked alert-eligible.
3. **Uncertainty-aware:** positioning accuracy and freshness affect the warning decision.
4. **Offline-capable:** installed regional packs work without an active internet connection.
5. **Modular by region:** one app and one schema support many jurisdictions.
6. **Minimal interaction:** one-tap activation and short, useful warnings.
7. **Honest status:** GPS, permissions, regional coverage and data freshness are shown truthfully.
8. **Open contribution, controlled publication:** the community can propose data; only reviewed releases become alert-eligible.

---

# 2. Goals, success criteria and non-goals

## 2.1 MVP goals

- Deliver a working Android and iOS application from the existing Flutter project.
- Support an explicit, user-started monitoring session.
- Process device location locally while the app is backgrounded, within platform rules.
- Install and query a validated regional restriction dataset offline.
- Correctly evaluate local time windows, overnight intervals and weekday exceptions.
- Calculate distance to supported legal geometry in metres using tested geospatial methods.
- Account for location accuracy, fix age, movement and processing delay.
- Deliver deduplicated native notifications, vibration and optional speech.
- Clearly indicate when alerts are limited, unavailable or not trustworthy.
- Establish an open regional data schema and contribution workflow.
- Keep user location history off the server and out of persistent application storage by default.

## 2.2 Success measures

The release candidate must report measured results for:

- warning lead time before a restricted boundary is reached;
- missed warnings in controlled test routes;
- false warnings on parallel or nearby unrestricted roads;
- distance-calculation error against test geometries with known reference values;
- geometry validation pass rate;
- notification latency from receipt of a qualifying fix;
- p50 and p95 geospatial evaluation time;
- battery consumption during a defined test ride;
- successful background-session behaviour on a documented Android and iOS device matrix;
- percentage of regional features with complete provenance and review metadata.

Do not invent performance results. Record device model, OS version, test conditions, sample size and measurement method.

## 2.3 Non-goals for MVP

- Turn-by-turn navigation.
- Automatic alternative-route guidance.
- A full visible map in the main screen.
- Flink integration, screen scraping, accessibility automation or delivery-task reading.
- User accounts, social features, leaderboards or rider tracking.
- A central database of user movement.
- Automatic legal interpretation from OpenStreetMap tags alone.
- Crowdsourced restrictions going live without review.
- Automatic claims that a street is unrestricted because no feature is present.
- Emergency services or law-enforcement integration.

A diagnostic map may be developed for testing and data review, but it is not part of the rider’s primary interface in MVP.

---

# 3. Users and primary scenarios

## 3.1 Primary user

A bicycle delivery rider using a smartphone for navigation and a delivery application. The rider may be moving through dense urban streets, shopping areas and pedestrian zones, often with the screen locked or another app in the foreground.

## 3.2 Secondary users

- Regional data contributors who propose restriction geometry or corrections.
- Regional reviewers who verify official legal sources and GIS data.
- Maintainers who publish signed regional data packs.
- QA testers who validate geometry, warning behaviour and device lifecycle handling.

## 3.3 Key use cases

**UC-01 — Start a shift:** user opens app, sees readiness, starts monitoring and returns to the delivery app.

**UC-02 — Approach a restricted section:** device is moving toward an alert-eligible feature; the app determines proximity, current rule state and quality, then sends an appropriately worded warning.

**UC-03 — Approach a zone from an uncertain direction:** the feature is close but direction or road match is unclear; app says “restricted zone nearby” rather than “ahead”.

**UC-04 — GPS deteriorates:** the app transitions to `LIMITED`, explains why, and avoids giving false distance precision.

**UC-05 — Regional data is missing:** the app allows the user to inspect available regions but clearly states that pedestrian-zone alerts are unavailable for the current location.

**UC-06 — Data pack is stale:** the app continues to communicate its limitations. Previously verified restrictive warnings may be retained conservatively if the package is intact and not revoked, but the app must not claim complete or current coverage.

**UC-07 — User changes city:** the user downloads another regional pack. The app does not need a city-specific build.

**UC-08 — User stops monitoring:** location updates stop, the monitoring service ends, and temporary location buffers are cleared.

**UC-09 — Community proposes new area:** contributor submits geometry, source and rule evidence. CI validates it; a human reviewer approves it before a signed pack is published.

---

# 4. Initial Krefeld rules and region scope

## 4.1 Legal baseline

The initial Krefeld rule baseline comes from the City of Krefeld document **“Öffnung der Fußgängerzonen Krefeld-Mitte für den Radfahrverkehr” (Ortsrecht 6.31)**. It lists six areas where cycling is permitted throughout the day and the remaining pedestrian areas where cycling is permitted from 19:00 to 09:00, with Thursday permission beginning at 21:00.

The official document is available at:

https://service.krefeld.de/system/files/2024-05/6.31-oeffnung_der_fussgaengerzonen_krefeld-mitte_fuer_den_radfahrverkehr.pdf

This source must be checked again against the current effective ordinance and on-street signage immediately before the Krefeld data pack is approved. The application must not treat a historical document, proposal, employee notice or secondary summary as proof that a legal change has come into force.

The published document itself says a map identifying the relevant areas can be inspected at the City of Krefeld’s Vermessungs- und Katasteramt. Obtain the best authoritative geometry available from the city. The earlier prototype README notes that a candidate municipal WFS layer was generalized for cartographic display and is not, by itself, sufficiently precise for a safety geofence. Do not promote generalized display geometry to verified status without a separate accuracy assessment and approval.

## 4.2 Restricted entries

The supplied ordinance lists 11 numbered restricted entries. Mennoniten-Kirch-Straße contains two separate street sections, so the data model must represent **12 distinct restricted geometry features**:

1. Hochstraße — St.-Anton-Straße to Mittelstraße.
2. Dionysiusplatz.
3. Rheinstraße — Dionysiusplatz to Königstraße.
4. Angerhausenstraße — Hochstraße to Mennoniten-Kirch-Straße.
5. Mennoniten-Kirch-Straße — Angerhausenstraße to Rheinstraße.
6. Mennoniten-Kirch-Straße — Marktstraße to Ev.-Kirch-Straße.
7. Marktstraße — Königstraße to Breite Straße.
8. Schwanenmarkt.
9. Evertsstraße — Wiedenhofstraße to Schwanenmarkt.
10. Neumarkt.
11. Neusser Straße — Hansastraße to Südwall.
12. Gladbacher Straße — Lewerentzstraße to Neusser Straße.

## 4.3 Always-permitted entries

The supplied ordinance lists six areas where cycling is permitted throughout the day under the stated baseline rule:

1. Von-der-Leyen-Platz.
2. Luth.-Kirch-Straße — St.-Anton-Straße to Gartenstraße.
3. Carl-Wilhelm-Straße — Klosterstraße to Luth.-Kirch-Straße.
4. Hansastraße — Gladbacher Straße to Petersstraße.
5. Mühlenstraße — Stephanstraße to Dreikönigenstraße.
6. Anne-Frank-Platz access road / Umfahrt.

These are six distinct features. They must not be used as blanket assertions that no other restriction or temporary sign applies.

## 4.4 Time-window semantics

For the initial Krefeld data pack, the permitted cycling window for restricted pedestrian areas is:

- Monday, Tuesday, Wednesday, Friday, Saturday and Sunday: 19:00–09:00.
- Thursday: 21:00–09:00.

The interval crosses midnight. The permission beginning on a given evening continues until 09:00 the following morning. The time-rule engine must evaluate the previous evening’s interval for times between 00:00 and 09:00.

Examples that must pass tests:

- Thursday 20:59: cycling is not permitted in a restricted feature.
- Thursday 21:00: cycling becomes permitted in that feature.
- Friday 00:30: the Thursday 21:00 permission remains in effect.
- Friday 08:59: permission remains in effect.
- Friday 09:00: the overnight permission ends.
- Sunday 19:00: permission begins.
- Monday 08:59: Sunday evening’s permission remains in effect.

Always-permitted feature classes are evaluated separately, subject to other signs and applicable restrictions.

All schedules must use the region’s IANA timezone (`Europe/Berlin` for Krefeld), not the phone’s arbitrary current timezone. Daylight-saving changes must be handled by a maintained timezone database. Dates, holidays, temporary exceptions, effective dates and future rule changes must be representable in the schema.

## 4.5 Behaviour when the rider is allowed to cycle

Do not send a prohibited-cycling warning when the active rule says cycling is permitted. The app may optionally show a neutral informational notification when permission is about to change, but must clearly label it as a time-change reminder rather than a current prohibition.

When cycling is permitted, the app may show a concise reminder that pedestrians have priority and the rider must use walking speed where required by the applicable signs/rules. This wording must be localised and legally reviewed; it must not invent obligations beyond the source.

---

# 5. Geographic model and coordinate standards

## 5.1 Separate four concepts

Do not conflate:

1. **Device position:** the current estimated location and its uncertainty.
2. **Road network:** physical street/path topology used for optional map matching and routing.
3. **Legal restriction geometry:** the authoritative geographical area or road section to which a legal rule applies.
4. **Visual map:** optional display tiles or rendered street graphics.

The safety engine must work without a visible map or map tiles.

## 5.2 Canonical exchange coordinates

- Use GeoJSON compliant with RFC 7946 for geographic interchange.
- GeoJSON coordinates are WGS 84 geographic coordinates, in `[longitude, latitude]` order.
- Do not add a legacy GeoJSON `crs` member to claim that standard GeoJSON uses arbitrary projected coordinates.
- Validate longitude/latitude order and plausible region bounds.
- For GeoPackage, declare the correct SRS in GeoPackage metadata for every geometry column.

RFC 7946: https://www.rfc-editor.org/rfc/rfc7946

## 5.3 Metric calculations

Use one tested geospatial library/implementation for distance and geometric operations. Acceptable strategies:

- WGS 84 ellipsoidal geodesic calculations for global point-to-feature distance; or
- a suitable local projected CRS for a bounded region, with an explicit and tested transformation pipeline.

For Krefeld, ETRS89 / UTM zone 32N (EPSG:25832) is an appropriate candidate for local metric operations. It must be verified against the region’s actual extent and authoritative source CRS. Do not hardcode EPSG:25832 globally for every future city.

EPSG:25832 reference: https://epsg.io/25832

Every transformation must declare source CRS, destination CRS, axis order, units and transformation library/version. The agent must add known-point and round-trip tests.

## 5.4 Geometry types

The runtime and validation pipeline must support:

- `Polygon` including exterior rings and holes;
- `MultiPolygon`;
- `LineString`;
- `MultiLineString`;
- `Point` for surveyed entrances, boundary crossings or reference anchors;
- multiple feature parts where a legal section is disconnected.

`GeometryCollection` may be rejected in the first data schema unless explicitly implemented and tested.

The current prototype only handles a subset of these types and reads only the first polygon ring. This must be fixed.

## 5.5 Legal geometry versus road centreline

**A street centreline alone does not identify the exact legal boundary or the exact point at which a cyclist enters a restricted area.**

Preferred geometry for an alert-eligible feature:

- a surveyed or authoritative polygon representing the restricted public-space footprint; or
- a verified corridor polygon derived from an authoritative road/parcel boundary with documented method and accuracy; or
- a clearly documented legal segment with verified entry boundaries and a defensible corridor width.

A plain road centreline may be used for approximate proximity only. It must not be represented as an exact legal geofence unless the region reviewer has documented and approved the conversion method, width and uncertainty.

Store geometry role explicitly:

- `legal_area`;
- `legal_corridor`;
- `reference_centerline`;
- `entry_boundary`;
- `road_network`.

Only approved `legal_area` or `legal_corridor` geometry with adequate provenance and quality may become `alert_eligible`.

## 5.6 Geometry provenance and precision

Every feature must have:

- stable feature ID;
- region and jurisdiction ID;
- geometry type and geometry role;
- source CRS and coordinate order;
- source dataset/document ID;
- source URL or official archive reference;
- publisher/authority;
- licence and attribution requirements;
- acquisition/retrieval date;
- geometry extraction method;
- geometry creation or survey date;
- horizontal geometry accuracy estimate, if known;
- accuracy method and confidence/meaning;
- reviewer ID or organisation;
- verification date;
- effective legal date range;
- review due date or revalidation policy;
- status (`draft`, `pending_review`, `verified`, `superseded`, `revoked`);
- reason for any manual adjustment.

If accuracy is unknown, store `null` and do not claim high precision.

## 5.7 Distance definitions

Implement and name these separately:

- `straight_line_distance_to_boundary_m`: shortest geodesic or projected metric distance from current estimated point to the relevant legal geometry boundary.
- `distance_to_feature_m`: zero when point is inside a restricted area; otherwise nearest boundary distance.
- `road_network_distance_to_entry_m`: shortest suitable distance along a road graph to an entry point, available only when a reliable map match and routable graph path exist.
- `distance_along_current_route_m`: distance along a user-selected/known route, future capability only.

Never label straight-line distance as route distance.

For polygons, point-in-polygon must correctly handle holes and multipart geometry. For lines, compute nearest segment, not nearest vertex. For a restricted corridor, measure to the corridor boundary.

Return measurement method, uncertainty inputs and match confidence with every result.

## 5.8 Spatial indexing

Use a local SQLite/GeoPackage spatial index (R-tree or equivalent) to preselect nearby candidate features. The index is a performance filter only. Final proximity must be computed against the original full-precision feature geometry.

Test the R-tree query against a brute-force reference implementation to prove that it never drops a true candidate inside the search envelope. Verify that the actual SQLite build has R-tree support; do not assume it is enabled.

SQLite R-tree reference: https://www.sqlite.org/rtree.html

GeoPackage reference: https://www.geopackage.org/spec/

---

# 6. Regional data architecture

## 6.1 One app, many regions

A new city must be added by publishing a regional data package, not by creating a city-specific application build.

Use stable identifiers such as:

- `DE-NW-KR` — Krefeld;
- `DE-NW-DUS` — Düsseldorf;
- `DE-BE-BER` — Berlin;
- `NL-NH-AMS` — Amsterdam.

These are internal product IDs, not official administrative codes. The region schema must support official administrative identifiers separately.

## 6.2 Data layers

Keep these layers logically and licensably separate:

**Layer A — Legal restriction data**

Officially sourced cycling-access zones, access corridors, rules, exceptions and source documents.

**Layer B — Road network**

OpenStreetMap or another appropriately licensed road graph, including road/path topology and relevant cycling access tags. Road tags may assist routing, but they are not the sole authority for local legal restrictions.

**Layer C — Presentation data**

Optional map labels, tile sources and visual styling. This layer is not required for the safety engine.

## 6.3 Regional package format

Recommended package structure:

```text
region-pack.zip
├── manifest.json
├── manifest.sig
├── legal_features.gpkg
├── rules.json
├── sources.json
├── attribution.json
├── quality_report.json
└── optional/
    └── road_network_tiles/       # later phase, only if used
```

The package must include a schema version, data version, region ID, timezone, issue date, effective date, review status, package hash, minimum app version, licence metadata and source list.

## 6.4 Region manifest minimum fields

```json
{
  "schema_version": "1.0.0",
  "region_id": "DE-NW-KR",
  "region_name": "Krefeld",
  "country_code": "DE",
  "jurisdiction_id": "DE-NW-KR-CITY",
  "timezone": "Europe/Berlin",
  "pack_version": "0.1.0",
  "issued_at": "REQUIRED_ISO_8601_TIMESTAMP",
  "effective_from": "REQUIRED_ISO_8601_TIMESTAMP",
  "reviewed_at": "REQUIRED_ISO_8601_TIMESTAMP",
  "review_due_at": "REQUIRED_ISO_8601_TIMESTAMP",
  "status": "pending_review",
  "geometry_crs": "OGC:CRS84",
  "coordinate_order": "longitude,latitude",
  "feature_count": {
    "restricted": 12,
    "always_permitted": 6
  },
  "files": {
    "legal_features.gpkg": {
      "sha256": "REQUIRED_SHA256"
    },
    "rules.json": {
      "sha256": "REQUIRED_SHA256"
    },
    "sources.json": {
      "sha256": "REQUIRED_SHA256"
    }
  },
  "signing_key_id": "REQUIRED_KEY_ID"
}
```

This is a schema example, not a valid production manifest. Placeholder timestamps, hashes, key IDs or approval statuses must cause release validation to fail.

## 6.5 Package status and runtime behaviour

- `draft`: not distributed to normal users.
- `pending_review`: visible only in a test/developer channel; no live alerts.
- `verified`: signed and eligible for alerting subject to feature-level status and app compatibility.
- `stale`: package remains intact but review date has passed; show `LIMITED`, retain conservative known-restriction warnings if not revoked, and do not imply complete coverage.
- `superseded`: new version available; update gracefully.
- `revoked`: do not use for live alerts; explain that region data has been withdrawn.
- `invalid_signature` / `hash_mismatch` / `corrupt`: reject package and do not enable alerts.

An absent feature means **unknown**, not unrestricted.

## 6.6 Package updates and integrity

Use signed release metadata and per-file cryptographic hashes. Prefer an established secure update framework, such as TUF-compatible metadata, rather than inventing a custom cryptographic protocol. If a simpler signing design is selected, document its threat model, key rotation, expiry, rollback protection and offline verification process in an ADR.

Requirements:

- verify signature and all hashes before installation;
- install atomically, never overwrite the currently usable package in place;
- retain the last known good package until the replacement is validated;
- prevent downgrade to an older vulnerable or revoked pack;
- support signing key rotation and revocation;
- verify package schema and minimum app version;
- perform updates when online, preferably on Wi-Fi or before a shift;
- never require network connectivity during normal geospatial evaluation.

---

# 7. Open-source data contribution and governance

## 7.1 Separate repository

Create a dedicated repository, for example `rider-guard-geodata`, separate from the Flutter app.

Recommended structure:

```text
rider-guard-geodata/
├── schema/
│   ├── region.schema.json
│   ├── feature.schema.json
│   ├── rules.schema.json
│   └── source.schema.json
├── regions/
│   └── DE/NW/Krefeld/
│       ├── restrictions.geojson
│       ├── permitted.geojson
│       ├── rules.json
│       ├── sources.json
│       └── attribution.json
├── validators/
│   ├── validate_coordinates.py
│   ├── validate_geometry.py
│   ├── validate_rules.py
│   ├── validate_licences.py
│   └── build_region_pack.py
├── tests/
├── docs/
│   ├── contribution-guide.md
│   └── reviewer-guide.md
└── releases/
```

## 7.2 Contribution workflow

1. Contributor selects a region.
2. Contributor submits geometry and legal source evidence.
3. Contributor supplies licence and redistribution details.
4. Automated CI validates schema, coordinates, geometry, time rules and source metadata.
5. Automated CI creates a geometry quality report.
6. A regional reviewer checks the official rule and the mapping method.
7. A second reviewer approves high-impact legal changes where feasible.
8. Release pipeline builds a signed region pack.
9. The pack is published to static hosting/CDN.
10. Apps discover and download the package without sending rider location.

Unreviewed community contributions must never become active warnings automatically.

## 7.3 Licensing and attribution

Track data sources independently. OpenStreetMap data is licensed under ODbL and requires appropriate attribution; derivative database obligations may apply. Municipal GIS data may have different licence and redistribution terms. Do not combine sources into a distributable database until licence compatibility has been reviewed.

Show required attributions in an accessible About / Data sources screen and include them in every regional package.

References:

- OpenStreetMap attribution guidelines: https://osmfoundation.org/wiki/Licence/Attribution_Guidelines
- Geofabrik regional extracts: https://www.geofabrik.de/en/data/download.html

## 7.4 Data governance roles

- Contributor: proposes geometry or source changes.
- Regional reviewer: checks legal source, geometry and licence.
- Maintainer: approves and publishes release.
- Automated pipeline: checks structural and technical quality only; it cannot determine legal validity by itself.

---

# 8. Geospatial engine requirements

## 8.1 Module boundary

Implement a standalone, deterministic geospatial domain module. It must not depend on Flutter widgets, navigation or notification UI.

Suggested responsibilities:

- coordinate validation and transformation;
- geometry loading and validation;
- spatial-index query;
- point-to-geometry distance;
- polygon containment;
- optional movement direction and map-match interpretation;
- uncertainty/quality classification;
- proximity result generation.

The UI must consume engine results; it must not duplicate geometry calculations.

## 8.2 Location fix model

Every location fix must contain at least:

```text
latitude
longitude
horizontalAccuracyMeters
accuracySemantics / platform source
fixTimestampUtc
receivedTimestampMonotonic
speedMetersPerSecond (nullable)
bearingDegrees (nullable)
bearingAccuracy (nullable when available)
provider / platform source
mockLocation indicator where supported
```

Validation:

- reject NaN, infinity and out-of-range coordinates;
- reject invalid or negative accuracy values;
- detect stale timestamps;
- detect implausible jumps and impossible speed changes;
- avoid treating missing speed or bearing as zero;
- compare event timestamp with monotonic receive time to estimate processing delay;
- detect mock/simulated positions in production sessions where platform APIs expose that signal, without assuming such detection is foolproof.

## 8.3 Accuracy semantics

Do not assume Android and iOS accuracy fields have identical statistical meaning. Android documentation describes horizontal accuracy as an estimated radius at the 68th percentile. Preserve platform semantics in the adapter and do not silently claim a cross-platform confidence guarantee.

Use app-level quality categories, calibrated by testing:

- `GOOD`;
- `DEGRADED`;
- `UNRELIABLE`;
- `STALE`;
- `UNAVAILABLE`.

Initial configurable thresholds may be proposed by the agent, but must be documented as engineering thresholds rather than legal or statistical guarantees.

When quality is poor:

- do not show false metre-level precision;
- do not say “ahead” unless direction is reliable;
- show “restricted zone nearby — location uncertain” when the known feature is sufficiently close;
- transition the overall app to `LIMITED`;
- do not suppress an important conservative proximity warning merely because a route match is absent.

## 8.4 Distance and uncertainty model

A warning-distance calculation must consider:

- geometric distance to the relevant legal boundary;
- reported horizontal location uncertainty;
- geometry-source uncertainty;
- age of the location fix;
- speed and expected processing latency;
- map-match confidence if road-network distance is used.

A candidate trigger model may be:

`effective_trigger_distance = configured_warning_distance + calibrated_location_margin + geometry_margin + speed × (fix_age + processing_delay)`

The multipliers/margins must be configurable and empirically calibrated. This expression is a conservative trigger policy, not a claim that the true position is bounded by the reported radius.

Display approximate rounded distances only when the quality is adequate. If uncertainty is comparable to the reported distance, use qualitative wording such as “nearby”.

## 8.5 Proximity versus route distance

MVP uses geometric proximity to alert-eligible legal geometry. It must label this as “nearby” or “approximately X m from the zone”, not “X m ahead”, unless the app has a reliable direction/route basis.

Road-network distance is a later capability. It may only be displayed when:

- a suitable local road graph is installed;
- a sequence of fixes has a confident map match;
- the candidate path is connected to a defined zone entrance;
- bicycle access and direction constraints have been considered;
- confidence meets a documented threshold.

If the match fails, fall back to straight-line proximity with an explicit label.

## 8.6 No-map MVP

A visible map is not required. The first release must be able to:

- read local legal geometry;
- query nearby features;
- calculate geometric proximity;
- evaluate time rules;
- issue notifications;
- operate offline.

Do not add a visible map solely to make the geospatial calculations work.

---

# 9. Road-network matching and future routing

## 9.1 Phase boundary

Road map matching is not a dependency for the first Krefeld geofence release. It is a later enhancement because the initial legal restriction set is small and road matching adds complexity, data size, platform integration and false-match risks.

## 9.2 Candidate road graph

Use appropriately licensed OpenStreetMap-derived regional road data for topology and bicycle access attributes. Clip the graph to the region plus an appropriate buffer. Keep the legal restriction database logically separate from the road graph.

## 9.3 Engine evaluation

Valhalla is the preferred first candidate to benchmark for future local map matching and routing because its project describes tiled graph data, regional extracts, partial updates, map matching, bicycle costing and mobile use. This is a candidate, not an unconditional dependency. The agent must create a spike and test build size, memory, startup, latency, licence and iOS/Android integration.

Valhalla: https://github.com/valhalla/valhalla

OSRM is a useful comparison for map-matching behaviour and test fixtures, but hosted trace matching would transmit location data and is not the default privacy model.

OSRM API: https://project-osrm.org/docs/v5.24.0/api/

Do not select GraphHopper as the primary offline mobile engine without a new feasibility assessment; its current repository states that official offline routing is no longer supported.

## 9.4 Map matching acceptance rules

- Use multiple sequential observations, not independent nearest-road snapping alone.
- Respect GPS uncertainty radiuses.
- Reject implausible jumps and impossible road transitions.
- Consider direction and speed only when the sensors report reliable values.
- Handle parallel streets and divided carriageways.
- Do not snap a point to a pedestrian street merely because it is geometrically nearest.
- Return confidence and matched edge identity.
- Fall back to proximity-only output when confidence is insufficient.
- Do not tell the rider to turn or reroute in MVP.

---

# 10. Rules engine

## 10.1 Rule model

Do not hardcode Krefeld hours in UI widgets or a single weekday `if` statement.

Represent rules as data with:

- rule ID;
- region and jurisdiction;
- applicable feature IDs or feature classes;
- vehicle/mode (`bicycle` initially);
- access effect (`permitted`, `prohibited`, `conditional`);
- local timezone;
- one or more weekly time intervals;
- start and end date;
- exceptions / holiday calendar references;
- legal source references;
- effective date and review status;
- priority/precedence rules.

## 10.2 Rule evaluation result

Return a structured decision:

```text
accessState: PERMITTED | PROHIBITED | CONDITIONAL | UNKNOWN
ruleId
featureId
regionTimezone
localEvaluationTime
nextTransitionTime (nullable)
sourceStatus
confidence / data status
explanation code
```

## 10.3 Rule precedence

- Official, feature-specific exceptions take precedence over general regional defaults when their legal scope is explicit.
- If two verified rules conflict spatially or temporally and precedence cannot be established, mark the affected geometry/rule as unresolved and do not present a definitive legal result.
- `always_permitted` means permission under the cited base rule, not immunity from other traffic signs, temporary closures or later orders.
- On-street signage and current legally effective orders take precedence over app information.

## 10.4 Time transition warnings

The engine must be able to report the next rule transition. In a future road-matched build, evaluate whether estimated arrival at an entry point occurs before or after a permission change.

In MVP, if an entry-time prediction cannot be computed reliably, do not invent an ETA. A neutral message may say “Cycling permission changes at 19:00; check signs before entering” when the rider is near a relevant feature.

---

# 11. Alert engine and notification behaviour

## 11.1 Default warning bands

Use the following initial user-configurable proximity bands:

- 500 m — early notice;
- 200 m — approach warning;
- 50 m — immediate proximity warning.

These are product defaults, not guaranteed stopping distances. Apply quality and processing-delay margins as described in Section 8.

## 11.2 Notification semantics

Examples:

**High-confidence approach:**

> PEDESTRIAN ZONE AHEAD  
> Hochstraße  
> Approximately 200 m along your matched route. Cycling is currently prohibited. Please choose a permitted alternative.

**Proximity-only:**

> RESTRICTED ZONE NEARBY  
> Hochstraße  
> Approximately 200 m from the mapped boundary. Direction is uncertain. Check your route and local signs.

**Uncertain location:**

> LOCATION UNCERTAIN  
> A known restricted zone may be nearby. Rider Guard cannot confirm your exact position. Check your surroundings and local signs.

**Limited data:**

> REGIONAL DATA LIMITED  
> The installed restriction data needs review. Do not rely on Rider Guard as a complete restriction list.

Never show “safe route” or “you are safe” language.

## 11.3 State machine

Implement explicit per-feature alert states:

- `CLEAR`;
- `EARLY_NOTICE_SENT`;
- `APPROACH_WARNING_SENT`;
- `IMMEDIATE_WARNING_SENT`;
- `POSSIBLE_ENTRY`;
- `PASSED`;
- `UNCERTAIN`;
- `COOLDOWN`.

Transitions must use distance, fix quality, motion history, rule state and confidence. Add hysteresis so small GPS oscillations do not cause repeated notifications.

Deduplicate using the active monitoring session, regional pack version, feature ID and alert stage. Re-arm only after the user has moved sufficiently away or a new approach event is confidently detected.

Do not use one hardcoded notification ID for all regions/features if doing so overwrites unrelated alerts. Use a deterministic notification ID strategy and clean up completed alerts.

## 11.4 Current restriction versus time permitted

Only state that cycling is currently prohibited when the rule engine says so for the evaluated time and feature.

If cycling is currently permitted, do not send a prohibition message. Time-change reminders must be explicitly worded as reminders.

## 11.5 Alert output channels

- Native OS notification banner: enabled by default where permission is granted.
- Vibration: enabled by default, subject to device capability and OS settings.
- Spoken warning: optional and OFF by default.
- Android: persistent service notification while active, plus separate warning notification channel.
- iOS: local notification behaviour subject to OS presentation settings and focus modes.

The application must never attempt to bypass Do Not Disturb, focus modes or notification permissions.

---

# 12. Mobile architecture and background monitoring

## 12.1 High-level components

Recommended logical modules:

```text
app/
  presentation/
  application/
  domain/
    models/
    rules/
    geospatial/
    alerts/
  infrastructure/
    location/
    regional_data/
    storage/
    notifications/
    speech/
  platform/
    android/
    ios/

packages/
  rider_guard_geo/
  rider_guard_rules/
  rider_guard_data/
```

The exact folder structure may differ, but responsibilities must remain separated.

## 12.2 Location service abstraction

Create a platform-independent `LocationProvider` interface and native implementations/adapters.

The interface must expose:

- start active-session monitoring;
- stop monitoring;
- current permission state;
- current service/GPS availability;
- location-fix stream or callback;
- diagnostics and errors;
- background-session state;
- battery/quality policy configuration.

Do not let the widget tree own the only location subscription. Monitoring must be independent of screen visibility.

## 12.3 Android requirements

Implement and verify against current Android developer documentation and target SDK requirements:

- request foreground fine/coarse permission as justified;
- request background permission only if the chosen lifecycle design actually requires it and explain why;
- for continuous active navigation-style monitoring, use a correctly declared location foreground service;
- use `android:foregroundServiceType="location"` and the relevant foreground-service location permission where required by target SDK;
- start the service from a visible user action unless a documented platform exemption applies;
- show a persistent, truthful notification while the service runs;
- handle Android 11+ background permission flow, which requires the user to visit Settings for “Allow all the time” in relevant cases;
- handle approximate-only permission honestly;
- handle notification permission denial;
- handle battery saver, app standby, OEM restrictions and force-stop limitations;
- stop the service and location updates when the user ends the session.

Official references:

- https://developer.android.com/develop/sensors-and-location/location/permissions/background
- https://developer.android.com/develop/sensors-and-location/location/background
- https://developer.android.com/develop/background-work/services/fgs/service-types

## 12.4 iOS requirements

Implement and verify against current Apple Core Location documentation:

- request When In Use first where sufficient;
- request Always only where the feature and lifecycle genuinely require it, with clear rationale;
- configure the Location Updates background mode where required;
- use supported current Core Location background-session/update APIs;
- start the active location session from a visible user action;
- handle background indicators and permission changes;
- process qualifying updates in a supported background execution context;
- handle app suspension, termination, relaunch and queued updates;
- show truthful monitoring status when callbacks are delayed or unavailable;
- do not assume a Flutter widget or foreground Dart isolate remains alive in the background.

If the selected Flutter plugin cannot reliably support the required callback lifecycle, implement native Swift location handling. If the background critical path cannot safely invoke the Dart engine, implement a small native evaluator or an audited shared core. Do not duplicate rule semantics without parity tests.

Official references:

- https://developer.apple.com/documentation/CoreLocation/requesting-authorization-to-use-location-services
- https://developer.apple.com/documentation/corelocation/handling-location-updates-in-the-background
- https://developer.apple.com/documentation/corelocation/cllocationmanager/allowsbackgroundlocationupdates

## 12.5 Background reliability spike — mandatory before committing architecture

Before implementing the full feature set, build a small Android/iOS spike proving:

1. user starts monitoring while app is visible;
2. user switches to Flink or another app;
3. screen locks;
4. device moves through a test route;
5. native location updates continue according to platform behaviour;
6. a local notification can be generated;
7. app returns to foreground and reconstructs accurate session status;
8. user stops monitoring and location service ends.

Test normal backgrounding, low-power mode, permission revocation, process termination and force-stop where applicable. Document platform limitations. Do not claim that force-stop or every termination scenario can be recovered automatically.

## 12.6 Battery policy

Use adaptive location requests:

- higher accuracy and more frequent updates while actively moving and near a relevant feature;
- lower frequency while stationary or far from known features;
- avoid network calls during active monitoring;
- avoid continuously updating the UI for every GPS fix;
- stop all location work after user stops monitoring;
- use monotonic timing and event-driven scheduling where possible.

The agent must measure battery consumption on reference devices and report results. Do not promise a universal battery percentage across devices.

---

# 13. Privacy and data retention

## 13.1 Core privacy rule

Rider Guard must not create or transmit a central record of where the rider travelled.

## 13.2 Data handling table

| Data | Processing/storage | Default retention |
|---|---|---|
| Current GPS fix | Device memory | Until replaced / session ends |
| Recent movement samples | RAM-only ring buffer | Short map-matching window, then discard |
| Rider route history | Not collected | None |
| Delivery addresses/tasks | Not accessed | None |
| Alert state | In memory; minimal local state if needed | Current session only |
| App preferences | Local device storage | Until user changes/deletes |
| Regional legal data | Local GeoPackage | Until updated/deleted |
| Road graph pack | Local storage, optional later | Until updated/deleted |
| Server access logs | No GPS payloads | Minimise and document retention |

## 13.3 Prohibited telemetry

Do not send:

- raw latitude/longitude;
- GPS traces;
- speed/bearing history;
- delivery addresses;
- feature-by-feature rider movement trails;
- notification event locations;
- crash reports containing coordinate payloads.

Do not include coordinates in normal logs, analytics, debugging output or exception messages.

## 13.4 Allowed network activity

The app may request:

- regional package manifests;
- package updates;
- public documentation or attribution metadata;
- optional anonymised, non-location operational metrics only after privacy review and explicit opt-in.

The service must not require an account for core monitoring.

## 13.5 User controls

Provide:

- clear disclosure before location permission request;
- clear visible indication while monitoring is active;
- stop monitoring control;
- delete downloaded regional packs;
- clear local settings/data option;
- privacy policy and source/licence information.

---

# 14. User interface and brand requirements

## 14.1 Brand identity

The product brand is **Rider Guard**, not Krefeld Rider Guard. Krefeld is the initially selected region, not part of the brand logo or permanent application identity.

Create:

- symbol-only app icon;
- horizontal wordmark;
- light and dark logo variants;
- splash-screen asset;
- monochrome fallback.

The visual symbol may combine cycling/mobility and protection, but must remain legible at small app-icon sizes. Do not put a city name into the logo.

## 14.2 Design direction

Use the supplied Dribbble/SENIORA design reference as inspiration for typography, palette discipline and spacing. Do not copy its brand name, logo or unrelated artwork.

Primary visual direction:

- dark, minimal and calm;
- DM Sans typography, bundled locally with appropriate licence;
- restrained teal/green palette;
- clear status semantics;
- generous, consistent spacing;
- simple outline icons;
- no decorative gradients or glassmorphism;
- no excessive shadows, oversized typography or animated decoration.

Suggested palette:

| Token | Colour | Use |
|---|---|---|
| `background` | `#050605` | Main background |
| `surface` | `#17302F` | Main cards, adjusted for contrast |
| `brand_teal` | `#285E5E` | Brand identity |
| `accent_green` | `#88D19D` | Primary action / success |
| `text_primary` | `#FCFAF6` | Main text |
| `text_secondary` | `#ABB2B2` | Supporting text |
| `danger` | `#E87570` | Critical errors |
| `warning` | `#FFF0A8` | Caution state (adjust for contrast) |
| `neutral` | `#4A4A4A` | Neutral borders/surfaces |

The agent must check WCAG contrast and adjust token shades if necessary. Do not blindly use a supplied colour combination that fails contrast.

## 14.3 Main screen

One primary screen only.

Header:
- Rider Guard icon and name;
- selected region label, e.g. Krefeld;
- clear status badge;
- small settings control.

Main monitoring card:

OFF:
- “Monitoring is off”;
- concise explanation;
- one primary “START MONITORING” action.

READY:
- “Zone alerts ready” or “Monitoring active — alerts ready”;
- GPS connected;
- verified region data loaded;
- concise stop action.

LIMITED:
- “Monitoring running — limited”;
- exact reason, such as GPS unavailable, permission incomplete, data stale or zone geometry missing;
- clear action to resolve the issue.

Do not use the word “protected” as an absolute guarantee.

## 14.4 Readiness section

Collapsed by default. Show a compact summary, such as “System status — 4 of 5 checks ready”. Expand to display:

- location services;
- location permission;
- background monitoring capability;
- notifications;
- regional package validity;
- geometry coverage and verification state.

Do not repeat identical diagnostic detail in multiple cards.

## 14.5 Cycling hours

Show only today's rule by default. Allow expansion to see the weekly schedule. Include the region’s timezone and a short local-signage disclaimer.

## 14.6 Settings

Keep a compact settings sheet with:

- vibration alerts (ON by default);
- notification banners (ON by default, subject to permission);
- spoken warnings (OFF by default);
- warning stages 500 m / 200 m / 50 m;
- language (English / German for MVP);
- region selection and regional pack status;
- attribution, privacy and About.

Developer/test controls, GeoJSON import instructions and synthetic test rides must not appear in the normal production settings screen.

## 14.7 Accessibility

- minimum 48×48 logical-pixel targets; primary action preferably larger;
- system font scaling;
- screen-reader semantics;
- text labels alongside icons;
- sufficient contrast;
- do not rely on colour alone;
- one-handed use;
- no requirement to touch the phone while riding;
- accessible warning text and notification actions.

## 14.8 Localisation

MVP languages: English and German.

- use localised system strings;
- use region timezone for rule evaluation;
- display metric distances in metres/kilometres;
- preserve official street names and diacritics;
- do not translate legal street names;
- all alert wording must be reviewed by a fluent speaker.

---

# 15. Data schemas

The agent must deliver versioned JSON Schemas and automated validators. The following are minimum logical entities; exact physical representation may be adapted to GeoPackage conventions.

## 15.1 Region

```text
Region
- regionId: string, stable and unique
- countryCode: ISO 3166-1 alpha-2
- administrativeIds: object
- displayName: localized string
- timezone: IANA timezone ID
- coverageGeometry: Polygon/MultiPolygon
- packageVersion: semantic version
- schemaVersion: semantic version
- status: draft/pending_review/verified/stale/revoked
- issuedAt: timestamp
- reviewedAt: timestamp
- reviewDueAt: timestamp
- sources: SourceReference[]
- licenceManifest: LicenceRecord[]
```

## 15.2 Restriction feature

```text
RestrictionFeature
- featureId: stable unique string
- regionId: string
- name: localized display name
- officialName: string
- featureClass: restricted_area/restricted_corridor/always_permitted_area/entry_boundary
- geometryRole: legal_area/legal_corridor/reference_centerline/entry_boundary
- geometry: supported GeoPackage geometry
- ruleIds: string[]
- vehicleModes: string[]
- geometryAccuracyMeters: number|null
- geometryAccuracyMethod: string|null
- sourceReferences: string[]
- reviewStatus: draft/pending_review/verified/superseded/revoked
- verifiedAt: timestamp|null
- effectiveFrom: timestamp|null
- effectiveTo: timestamp|null
- reviewDueAt: timestamp|null
- attributionIds: string[]
- alertEligible: boolean
- alertEligibilityReason: string
```

`alertEligible` must be computed/validated from the manifest and feature evidence; contributors must not be able to set it to true without passing review.

## 15.3 Rule

```text
AccessRule
- ruleId: stable unique string
- jurisdictionId: string
- appliesToFeatureIds: string[]
- vehicleMode: bicycle
- accessEffect: permitted/prohibited/conditional
- timezone: IANA timezone ID
- weeklyIntervals: array of weekday + local start + local end
- effectiveFrom: timestamp|null
- effectiveTo: timestamp|null
- exceptions: structured list
- priority: integer / explicit precedence model
- legalSourceIds: string[]
- reviewedAt: timestamp
- status: verified/unverified/revoked
```

Support intervals that cross midnight. Do not model the overnight opening as unrelated independent daily booleans.

## 15.4 Source reference

```text
SourceReference
- sourceId
- publisher
- title
- sourceUrl or archiveReference
- documentId
- publishedAt (nullable)
- retrievedAt
- sha256 (where appropriate)
- sourceType: ordinance/gis_dataset/traffic_order/sign_survey/community_reference
- licenceId
- extractionMethod
- relevantSectionOrPage
- reviewer
- reviewerNotes
```

## 15.5 Licence record

```text
LicenceRecord
- licenceId
- sourceId
- licenceName
- licenceUrl
- attributionText
- redistributionAllowed
- derivativeDatabaseConditions
- shareAlikeConditions
- reviewStatus
- reviewerNotes
```

## 15.6 Location fix and evaluation result

Keep transient in memory:

```text
LocationFix
- latitude
- longitude
- horizontalAccuracyMeters
- accuracySemantics
- fixTimeUtc
- receivedMonotonicTime
- speedMps|null
- bearingDegrees|null
- bearingAccuracy|null
- provider
- isMock|null

ProximityEvaluation
- featureId
- geometricDistanceMeters|null
- measurementMethod
- locationQuality
- geometryQuality
- roadMatchConfidence|null
- directionConfidence|null
- accessDecision
- evaluatedAtUtc
- suggestedAlertStage
- explanationCode
```

Do not persist raw location fixes or evaluation histories by default.

---

# 16. Data validation pipeline

Create a Python-based command-line validation and pack-generation tool. It must be reproducible and usable in CI.

## 16.1 Structural checks

- JSON Schema validation;
- unique stable IDs;
- all referenced region, rule and source IDs exist;
- valid timestamps and IANA timezone IDs;
- valid coordinate order and numeric ranges;
- geometry type supported;
- non-empty geometries;
- valid polygon rings and closure;
- no self-intersecting invalid polygons;
- correct handling of holes and multipart features;
- no impossible or out-of-region coordinates;
- no unapproved geometry-role/type combinations;
- no duplicate/overlapping feature conflicts unless documented;
- valid time intervals and explicit overnight handling;
- no placeholder hashes, URLs, reviewers or dates in release candidates.

## 16.2 Geospatial checks

- transform to the declared local CRS;
- calculate lengths and areas only from valid source geometry;
- verify feature bounding boxes;
- detect zero-length and implausibly short/long segments;
- detect disconnected segments where a single connected feature is expected;
- flag overlaps between always-permitted and restricted features;
- flag geometry too imprecise for alert eligibility;
- compare generated R-tree candidate results against brute-force geometry evaluation;
- export a human-readable QA report and optional diagnostic map.

Automated checks can flag errors, but they cannot certify legal correctness.

## 16.3 Krefeld release checks

A Krefeld release candidate must account for:

- 12 restricted geometry features, representing 11 numbered ordinance entries because one street entry has two separate segments;
- six always-permitted features;
- all required local time rules;
- official legal source;
- authoritative/acceptable geometric source for each alert-eligible feature;
- separate evidence for the legal footprint and the road network where needed.

The package may be published as `pending_review`, but it must not be alert-eligible until all release checks and human review pass.

---

# 17. Testing strategy

## 17.1 Unit tests — time rules

Test every weekday at:

- one minute before permitted opening;
- exact opening time;
- one minute after opening;
- one minute before 09:00;
- exact 09:00;
- one minute after 09:00.

Explicitly test Thursday 20:59/21:00, Friday 00:30 and the morning after each opening day. Test daylight-saving transition dates using `Europe/Berlin`.

## 17.2 Geometry unit tests

Test:

- point on line;
- point on polygon boundary;
- point inside polygon;
- point inside a polygon hole;
- point outside polygon;
- MultiPolygon;
- MultiLineString;
- nearest point on segment versus nearest vertex;
- longitudes and latitudes not swapped;
- geodesic/projected result against known fixtures;
- round-trip coordinate transformation;
- invalid geometry rejection;
- antimeridian-safe/general geographic handling where applicable to the reusable engine.

Use synthetic fixtures with known distances. Do not create synthetic values and label them as Krefeld measurements.

## 17.3 Spatial-index tests

For each test fix:

- compare R-tree candidates with brute-force exact calculations;
- assert no feature within the configured search envelope is omitted;
- test features crossing index cell/tile bounds;
- test multipart geometries and bounding-box expansion for uncertainty.

## 17.4 Location-quality tests

Test:

- high accuracy;
- degraded accuracy;
- invalid accuracy;
- stale fix;
- out-of-order fixes;
- GPS loss and restoration;
- mock location where detectable;
- impossible jumps;
- missing speed/bearing;
- low-speed/near-stationary movement;
- background callback delay.

## 17.5 Alert tests

Test all stages at 500 m, 200 m and 50 m, including uncertainty margins. Verify:

- no alert in a permitted time window;
- alert in a prohibited time window;
- no duplicate alert on every fix;
- correct escalation from early to approach to immediate;
- hysteresis when GPS oscillates around a threshold;
- re-arming after leaving and approaching again;
- adjacent zones do not suppress one another incorrectly;
- no “ahead” wording without trustworthy direction;
- no route-distance wording without a validated map match;
- no false “ready” status if a required condition fails.

## 17.6 Privacy tests

- assert no location network requests;
- inspect application logs for coordinates;
- inspect crash/analytics payloads for location values;
- verify temporary buffers are cleared on stop;
- verify no history file/database is created;
- verify network is not required for an installed pack;
- verify region-pack downloads do not include GPS query parameters.

## 17.7 Native device tests

Test at least:

- two representative Android devices from different manufacturers;
- one current supported iPhone and one older supported iPhone;
- screen locked;
- Flink in foreground;
- low-power/battery-saver mode;
- notification permission disabled;
- approximate location only;
- location services disabled;
- app backgrounded for an extended session;
- app process terminated where platform permits testing;
- permission revoked during a session;
- network disconnected after pack installation.

Record OS version, device and test steps.

---

# 18. Performance and reliability requirements

The agent must benchmark and report these provisional engineering targets:

- p95 local candidate lookup and geometry evaluation under 50 ms for a regional pack containing at least 10,000 features on a documented mid-range reference device;
- no network dependency for location evaluation after a package is installed;
- no unbounded growth in GPS sample memory;
- bounded notification queue and voice queue;
- no duplicate warning storm during a continuous approach;
- package validation before atomic activation;
- application remains usable if package download fails;
- monitoring shutdown reliably cancels native location updates.

Battery consumption must be measured over a controlled 60-minute and 120-minute ride, with screen-off and delivery app foreground. Report incremental battery usage and the location update policy. Do not claim a universal battery target across phone models until tested.

---

# 19. Error states and user-facing behaviour

| Condition | App state | Required behaviour |
|---|---|---|
| Monitoring stopped | `OFF` | No location updates; show Start action |
| Location permission absent | `LIMITED` / cannot start | Explain and open settings flow |
| Location services disabled | `LIMITED` | Explain that GPS is unavailable |
| Background capability unavailable | `LIMITED` | Explain expected behaviour and limits |
| Notifications denied | `LIMITED` | Monitoring may continue, but visible alert channel is impaired |
| No regional pack | `LIMITED` | No restriction alerts; prompt to install supported region |
| Package signature invalid | `BLOCKED` | Reject package; no alerts from it |
| Package expired/review overdue | `LIMITED` | State that coverage may be out of date |
| Geometry incomplete | `LIMITED` | Do not claim complete region coverage |
| GPS fix stale | `LIMITED` | Do not report precise distance |
| GPS accuracy poor | `LIMITED` or degraded | Use cautious nearby wording when justified |
| Rule conflict | `LIMITED` for affected feature | Do not issue definitive legal interpretation |
| Local sign/temporary closure unknown | Informational disclaimer | Remind user that signs govern |
| Monitoring service interrupted | `LIMITED` | Explain that background processing was interrupted |

Do not conflate `OFF`, `LIMITED`, `BLOCKED` and `READY`.

`READY` means the app has a valid active session, adequate location input, notifications configured and a verified regional feature set for the declared coverage. It does not mean the app guarantees legal safety.

---

# 20. Deliverables

## 20.1 Mobile application

- Refactored Flutter project;
- Android native location service and configuration;
- iOS Core Location background implementation and configuration;
- local regional pack reader;
- local spatial index;
- coordinate transformation and geometry engine;
- time-aware legal rules engine;
- alert state machine;
- notification, vibration and optional speech output;
- minimal dark Rider Guard UI;
- English and German strings;
- settings persistence;
- truthful readiness/limited states.

## 20.2 Geodata repository

- region schema;
- feature schema;
- rule schema;
- source/licence schema;
- Krefeld region draft;
- automated validators;
- geometry QA report;
- package builder;
- signed release workflow;
- contribution and reviewer guides.

## 20.3 Documentation

- README with development setup;
- architecture overview;
- ADRs for platform and geospatial decisions;
- data model documentation;
- region-pack format;
- legal-data onboarding guide;
- privacy/data retention statement;
- Android/iOS background behaviour guide;
- manual QA checklist;
- release checklist;
- known limitations.

## 20.4 Screenshots and builds

Generate screenshots from the actual running Flutter application for:

- monitoring OFF;
- monitoring READY;
- monitoring LIMITED — GPS unavailable;
- monitoring LIMITED — region data not installed;
- settings sheet;
- sample warning notification.

Provide an Android debug APK for testing when build tooling is available. Provide iOS build instructions and an Xcode project ready for signing; do not claim an installable IPA if signing/provisioning is unavailable.

---

# 21. Definition of done and release gates

## Gate 0 — Prototype audit complete

- Existing project reviewed.
- Dependencies and licenses checked.
- Current UI and logic documented.
- Background location feasibility spike completed on both platforms.
- ADRs created for major platform choices.

## Gate 1 — Geospatial foundation complete

- RFC 7946 coordinate contract enforced.
- Metric/geodesic calculation implementation selected and tested.
- Polygon holes and multipart geometry supported.
- Line/corridor semantics documented.
- Geometry validation tool works.
- Spatial index queries match brute-force reference results.

## Gate 2 — Rule engine complete

- Krefeld time-window tests pass, including overnight semantics and Thursday exception.
- Timezone uses `Europe/Berlin`.
- Rule/source status is evaluated.
- Conflicts are surfaced rather than guessed.

## Gate 3 — Regional data ready

- Krefeld package contains the expected 12 restricted features and six always-permitted features when their geometry is obtained and approved.
- Every alert-eligible feature has complete provenance and review evidence.
- No placeholder or invented coordinates remain.
- Package signature/hash validation passes.
- Attribution/licence review passes.

**If this gate is not satisfied, the app may be tested in simulation but must not claim live Krefeld zone-alert readiness.**

## Gate 4 — Mobile monitoring ready

- Active-session monitoring works on physical Android and iOS devices.
- Background behaviour is documented and tested.
- Permission changes are handled.
- Native notifications work while the delivery app is foregrounded, subject to OS settings.
- Monitoring stops reliably.

## Gate 5 — Alerts ready

- Uncertainty-aware warnings work.
- State machine prevents notification storms.
- Direction and distance wording is honest.
- No warning is presented as route distance without a reliable map match.
- All alert tests pass.

## Gate 6 — Privacy and usability ready

- No raw location data is transmitted or persisted by default.
- Logs and crash reports are location-safe.
- UI accessibility checks pass.
- English and German text is present and reviewed.
- Users can stop monitoring and remove region packs.

## Gate 7 — Release candidate

- `flutter pub get` succeeds.
- `flutter analyze` has no unresolved relevant errors.
- `flutter test` passes.
- geodata CI passes.
- physical-device test matrix is documented.
- release notes and limitations are supplied.
- no unresolved critical or high-severity safety/data integrity issue remains.

Only after all required gates pass may the build be called a production-ready Rider Guard release.

---

# 22. Implementation priorities

| Priority | Requirement | Release |
|---|---|---|
| P0 | Repository audit and background lifecycle spike | Phase 0 |
| P0 | Verified regional schema and provenance | MVP |
| P0 | Robust geometry parsing and distance | MVP |
| P0 | Timezone-aware rule engine | MVP |
| P0 | Local pack verification and privacy boundary | MVP |
| P0 | Native background session and notifications | MVP |
| P0 | Uncertainty-aware status and warnings | MVP |
| P0 | Krefeld authoritative geometry acquisition | Data gate |
| P1 | Open-source data contribution repository | MVP foundation / next release |
| P1 | Regional pack update service | Next release |
| P1 | German/English localisation | MVP |
| P2 | Offline road graph and Valhalla spike | Later release |
| P2 | Map matching and network distance | Later release |
| P2 | Alternative route generation | Future release |
| P3 | Visible map and advanced navigation UI | Optional future release |

---

# 23. Architecture decisions to record

The coding agent must create ADRs for at least:

- ADR-001: WGS84/GeoJSON exchange and metric distance calculation strategy.
- ADR-002: GeoPackage/SQLite storage and spatial indexing.
- ADR-003: native Android/iOS background-location lifecycle.
- ADR-004: whether Dart alone is sufficient for background critical processing or native/shared-core evaluation is necessary.
- ADR-005: signed regional package update and key management.
- ADR-006: source/licence separation for municipal and OSM data.
- ADR-007: alert-distance semantics and uncertainty policy.
- ADR-008: future map-matching engine evaluation (Valhalla first candidate).

Every ADR must include context, options, decision, consequences, verification method and date.

---

# 24. Final build instruction to the AI agent

Build Rider Guard as a real, maintainable mobile safety product. Start by auditing the supplied project and proving the native background-location lifecycle. Then implement the geospatial data model, geometry engine, time rules, regional package validation and alert state machine before polishing the interface.

Do not fabricate Krefeld coordinates or lengths. The prototype’s empty `assets/krefeld_zones.geojson` is intentional. Obtain authoritative geometry and review it before enabling live Krefeld warnings.

Do not assume the nearest street centreline is the legal boundary. Do not call a straight-line distance a route distance. Do not show “ahead” without reliable direction or route evidence. Do not interpret missing data as permission. Do not treat an app screen that says “active” as proof that background location updates are arriving.

Deliver source code, tests, package schemas, data validation tools, documentation, actual screenshots and a precise implementation report. List every incomplete item honestly.

**The product’s most important feature is not the notification. It is the integrity of the geographic and legal data behind that notification.**

---

# References and implementation sources

The following official or primary sources should be checked again by the coding agent at implementation time because APIs, policies and source data can change.

1. **City of Krefeld — Ortsrecht 6.31:** https://service.krefeld.de/system/files/2024-05/6.31-oeffnung_der_fussgaengerzonen_krefeld-mitte_fuer_den_radfahrverkehr.pdf
2. **RFC 7946 — GeoJSON:** https://www.rfc-editor.org/rfc/rfc7946
3. **OGC GeoPackage standard:** https://www.geopackage.org/spec/
4. **SQLite R-tree:** https://www.sqlite.org/rtree.html
5. **EPSG:25832 — ETRS89 / UTM zone 32N:** https://epsg.io/25832
6. **Android background location permissions:** https://developer.android.com/develop/sensors-and-location/location/permissions/background
7. **Android background location access:** https://developer.android.com/develop/sensors-and-location/location/background
8. **Android foreground-service types:** https://developer.android.com/develop/background-work/services/fgs/service-types
9. **Apple location authorization:** https://developer.apple.com/documentation/CoreLocation/requesting-authorization-to-use-location-services
10. **Apple background location updates:** https://developer.apple.com/documentation/corelocation/handling-location-updates-in-the-background
11. **OpenStreetMap attribution guidance:** https://osmfoundation.org/wiki/Licence/Attribution_Guidelines
12. **Geofabrik OSM regional extracts:** https://www.geofabrik.de/en/data/download.html
13. **Valhalla routing engine:** https://github.com/valhalla/valhalla
14. **OSRM API and map matching:** https://project-osrm.org/docs/v5.24.0/api/
15. **GraphHopper repository and mobile/offline status:** https://github.com/graphhopper/graphhopper

---

**End of PRD — RG-PRD-001 v1.0**
