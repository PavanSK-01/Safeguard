# Krefeld Rider Guard — prototype 0.1

Cross-platform Flutter prototype for bicycle pedestrian-zone alerts in Krefeld. Intended to run alongside Flink; it does not integrate with or modify Flink.

## Current implementation
- GPS location stream and distance calculation against imported GeoJSON line/polygon features.
- Krefeld time-window rule engine: permitted 19:00–09:00, Thursday 21:00–09:00.
- Local notification, optional voice and vibration alert; distance thresholds 500 m / 200 m / 50 m.
- Separate always-permitted-area data classification.
- iOS/Android Flutter foundation.

## Critical data status
`assets/krefeld_zones.geojson` is intentionally empty. No street coordinates, lengths or geofences have been fabricated. The app will not issue zone alerts until verified geometries are loaded. The published City of Krefeld cycling-permission ordinance lists 17 pedestrian areas (12 named street/area segments after splitting Mennoniten-Kirch-Straße) and six all-day-permitted areas. The city's bicycle-information WFS identifies pedestrian-zone line features, but its geometries are generalized for cartographic display (approximately 1:10,000–1:20,000) and the WFS endpoint returned HTTP 403 during this build. Those lines are not sufficiently precise by themselves for a safety-critical geofence.

## GeoJSON import contract
Add features to `assets/krefeld_zones.geojson`:

```json
{
  "type": "Feature",
  "properties": {
    "id": "hochstrasse-st-anton-mittel",
    "name": "Hochstraße (St.-Anton-Straße to Mittelstraße)",
    "type": "restricted",
    "length_m": 123.4,
    "description": "Measured centerline length; source and verification date recorded in companion metadata"
  },
  "geometry": { "type": "LineString", "coordinates": [[6.56, 51.33], [6.56, 51.33]] }
}
```

GeoJSON coordinates must be `[longitude, latitude]`. For plazas/pedestrian areas, use `Polygon` with `type: "restricted"`; for always-permitted areas use `type: "always_allowed"`. Keep source URL, source date, measurement method, and field verification status in a companion `geometry_manifest.json` before enabling live alerts.

## Permissions / platform setup

### Android
Add to `android/app/src/main/AndroidManifest.xml` inside `<manifest>`:
- `ACCESS_FINE_LOCATION`, `ACCESS_COARSE_LOCATION`, `ACCESS_BACKGROUND_LOCATION`
- `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_LOCATION`, `POST_NOTIFICATIONS`

Configure a foreground location service and its persistent notification before production release. Request background location separately after explaining why it is needed. Android 11+ requires the user to grant background location from Settings.

### iOS
In `ios/Runner/Info.plist`, add `NSLocationWhenInUseUsageDescription`, `NSLocationAlwaysAndWhenInUseUsageDescription`, and `UIBackgroundModes` containing `location`. Enable Background Modes > Location updates in Xcode. Request Always authorization after an in-use permission has been granted. iOS may suspend or terminate apps; test on real devices.

## Build
1. Install Flutter stable and Xcode / Android Studio.
2. `flutter pub get`
3. Configure the native permissions above.
4. `flutter run` (or `flutter build apk` / `flutter build ios`).

## Safety and legal caveats
- The ordinance and posted traffic signs control. Always obey local signs and temporary closures.
- This is a prototype, not a certified navigation or legal-compliance product.
- A GPS geofence cannot guarantee exact curb/entry detection; GPS error, urban-canyon drift, and map alignment require conservative warning buffers.
- Do not treat an empty or stale geometry dataset as evidence that an area is unrestricted.
