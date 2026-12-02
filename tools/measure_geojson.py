#!/usr/bin/env python3
"""Validate Rider Guard zone GeoJSON and report geodesic lengths in metres.

Usage:
    python tools/measure_geojson.py [path/to/file.geojson]

Structural validation (PRD section 16.1):
  * root is a GeoJSON FeatureCollection
  * every feature has properties.id, properties.name and a supported type
  * feature ids are unique
  * the geometry type is supported (GeometryCollection is rejected)
  * every coordinate is a finite [longitude, latitude] pair inside WGS 84 range
  * polygon rings are closed and have at least four positions
  * holes and multipart parts are each validated

Coordinate contract: RFC 7946, WGS 84, [longitude, latitude] order.

Exit status is non-zero when any validation error is found, so the tool is
usable as a CI gate. Lengths are geodesic lengths of the supplied geometry;
they are not proof that the geometry matches the legal curb or zone boundary.
"""
from __future__ import annotations

import json
import math
import sys
from pathlib import Path

R = 6371008.8  # IUGG mean Earth radius, metres
SUPPORTED_TYPES = {"Point", "LineString", "MultiLineString", "Polygon", "MultiPolygon"}
ALLOWED_FEATURE_TYPES = {"restricted", "always_allowed"}


def haversine(a, b):
    lon1, lat1 = map(math.radians, a[:2])
    lon2, lat2 = map(math.radians, b[:2])
    dlat, dlon = lat2 - lat1, lon2 - lon1
    h = math.sin(dlat / 2) ** 2 + math.cos(lat1) * math.cos(lat2) * math.sin(dlon / 2) ** 2
    return 2 * R * math.asin(math.sqrt(min(1.0, h)))


def path_len(coords):
    return sum(haversine(a, b) for a, b in zip(coords, coords[1:]))


def geom_len(gtype, coords):
    if gtype == "Point":
        return 0.0
    if gtype == "LineString":
        return path_len(coords)
    if gtype == "MultiLineString":
        return sum(path_len(line) for line in coords)
    if gtype == "Polygon":
        return sum(path_len(ring) for ring in coords)
    if gtype == "MultiPolygon":
        return sum(path_len(ring) for polygon in coords for ring in polygon)
    raise ValueError(f"unsupported geometry type: {gtype}")


def check_position(pair, label, problems):
    if not isinstance(pair, list) or len(pair) < 2:
        problems.append(f"{label}: coordinate is not a [lon, lat] pair")
        return None
    lon, lat = pair[0], pair[1]
    if not isinstance(lon, (int, float)) or not isinstance(lat, (int, float)):
        problems.append(f"{label}: coordinate is not numeric")
        return None
    if not (math.isfinite(lon) and math.isfinite(lat)):
        problems.append(f"{label}: coordinate is not finite")
        return None
    if abs(lon) > 180 or abs(lat) > 90:
        problems.append(f"{label}: coordinate [{lon}, {lat}] is outside WGS 84 range")
        return None
    return (float(lon), float(lat))


def check_line(coords, label, problems, minimum_points):
    if not isinstance(coords, list):
        problems.append(f"{label}: expected a coordinate array")
        return
    if len(coords) < minimum_points:
        problems.append(f"{label}: needs at least {minimum_points} positions")
        return
    for i, pair in enumerate(coords):
        check_position(pair, f"{label}[{i}]", problems)


def check_ring(ring, label, problems):
    if not isinstance(ring, list):
        problems.append(f"{label}: expected a ring array")
        return
    if len(ring) < 4:
        problems.append(f"{label}: a closed ring needs at least 4 positions")
        return
    positions = []
    for i, pair in enumerate(ring):
        pos = check_position(pair, f"{label}[{i}]", problems)
        if pos:
            positions.append(pos)
    if len(positions) >= 2 and positions[0] != positions[-1]:
        problems.append(f"{label}: ring is not closed (first position must equal last)")


def check_geometry(geometry, label, problems):
    if not isinstance(geometry, dict):
        problems.append(f"{label}: geometry is not an object")
        return None
    gtype = geometry.get("type")
    if gtype == "GeometryCollection":
        problems.append(f"{label}: GeometryCollection is not supported")
        return None
    if gtype not in SUPPORTED_TYPES:
        problems.append(f"{label}: unsupported geometry type {gtype!r}")
        return None
    coords = geometry.get("coordinates")
    if not isinstance(coords, list) or not coords:
        problems.append(f"{label}: geometry has no coordinates")
        return None

    if gtype == "Point":
        check_position(coords, f"{label} point", problems)
    elif gtype == "LineString":
        check_line(coords, f"{label} line", problems, 2)
    elif gtype == "MultiLineString":
        for i, line in enumerate(coords):
            check_line(line, f"{label} line[{i}]", problems, 2)
    elif gtype == "Polygon":
        for i, ring in enumerate(coords):
            check_ring(ring, f"{label} ring[{i}]", problems)
    elif gtype == "MultiPolygon":
        for i, polygon in enumerate(coords):
            if not isinstance(polygon, list) or not polygon:
                problems.append(f"{label} polygon[{i}]: expected a non-empty ring list")
                continue
            for j, ring in enumerate(polygon):
                check_ring(ring, f"{label} polygon[{i}] ring[{j}]", problems)
    return gtype


def main(argv):
    path = Path(argv[1] if len(argv) > 1 else "assets/krefeld_zones.geojson")
    problems = []
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        print(f"ERROR: {path} does not exist")
        return 1
    except json.JSONDecodeError as exc:
        print(f"ERROR: {path} is not valid JSON: {exc}")
        return 1

    if data.get("type") != "FeatureCollection":
        print("ERROR: root object must be a GeoJSON FeatureCollection")
        return 1

    features = data.get("features", [])
    seen = set()
    counts = {"restricted": 0, "always_allowed": 0}
    print(f"{'id':<34}{'type':<16}{'length':>12}  name")

    for i, feature in enumerate(features, 1):
        label = f"Feature {i}"
        if not isinstance(feature, dict):
            problems.append(f"{label}: not a Feature object")
            continue
        props = feature.get("properties") or {}
        fid = props.get("id")
        name = props.get("name")
        ftype = props.get("type")

        if not fid:
            problems.append(f"{label}: missing properties.id")
        elif fid in seen:
            problems.append(f"{label}: duplicate id {fid!r}")
        else:
            seen.add(fid)
        if not name:
            problems.append(f"{label}: missing properties.name")
        if ftype not in ALLOWED_FEATURE_TYPES:
            problems.append(f"{label}: invalid properties.type {ftype!r}")
        else:
            counts[ftype] += 1

        gtype = check_geometry(feature.get("geometry"), label, problems)
        length = 0.0
        if gtype:
            try:
                length = geom_len(gtype, feature["geometry"]["coordinates"])
            except (ValueError, TypeError) as exc:
                problems.append(f"{label}: {exc}")
        print(f"{fid or 'NO_ID':<34}{str(ftype):<16}{length:>10.1f} m  {name or 'NO_NAME'}")

    print(f"\nFeatures: {len(features)}")
    print(f"Restricted: {counts['restricted']}  Always-permitted: {counts['always_allowed']}")
    print(
        "NOTE: lengths are geodesic lengths of the supplied geometry, not proof "
        "that geometry matches the legal curb/zone boundary."
    )

    if not features:
        print("NO GEOMETRY LOADED — do not enable live alerts.")

    if problems:
        print("\nVALIDATION ERRORS:")
        for problem in problems:
            print(f"  - {problem}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
