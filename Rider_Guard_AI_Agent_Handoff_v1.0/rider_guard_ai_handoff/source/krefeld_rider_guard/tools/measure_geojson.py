#!/usr/bin/env python3
"""Validate Krefeld zone GeoJSON and compute geodesic lengths in metres.

Usage: python tools/measure_geojson.py assets/krefeld_zones.geojson
Coordinates must be WGS84 GeoJSON order: longitude, latitude.
"""
import json, math, sys
from pathlib import Path
R = 6371008.8

def haversine(a, b):
    lon1, lat1 = map(math.radians, a[:2]); lon2, lat2 = map(math.radians, b[:2])
    dlat, dlon = lat2-lat1, lon2-lon1
    h = math.sin(dlat/2)**2 + math.cos(lat1)*math.cos(lat2)*math.sin(dlon/2)**2
    return 2*R*math.asin(math.sqrt(h))

def path_len(coords):
    return sum(haversine(a,b) for a,b in zip(coords, coords[1:]))

def geom_len(g):
    t, c = g['type'], g['coordinates']
    if t == 'LineString': return path_len(c)
    if t == 'MultiLineString': return sum(path_len(x) for x in c)
    if t == 'Polygon': return sum(path_len(r) for r in c)
    if t == 'MultiPolygon': return sum(path_len(r) for poly in c for r in poly)
    raise ValueError(f'Unsupported geometry: {t}')

p = Path(sys.argv[1] if len(sys.argv)>1 else 'assets/krefeld_zones.geojson')
data = json.loads(p.read_text(encoding='utf-8'))
features = data.get('features', [])
seen = set(); problems=[]
for i,f in enumerate(features,1):
    props=f.get('properties',{}); fid=props.get('id'); name=props.get('name'); kind=props.get('type')
    if not fid or not name or not kind: problems.append(f'Feature {i}: requires properties.id, name, type')
    if fid in seen: problems.append(f'Feature {i}: duplicate id {fid}')
    seen.add(fid)
    try: length=geom_len(f['geometry'])
    except Exception as e: problems.append(f'Feature {i} ({name}): {e}'); continue
    print(f"{fid or 'NO_ID'}\t{kind}\t{length:.1f} m\t{name or 'NO_NAME'}")
print(f'\nFeatures: {len(features)}')
print('NOTE: lengths are geodesic lengths of supplied geometry, not proof that geometry matches the legal curb/zone boundary.')
if problems:
    print('\nVALIDATION ERRORS:'); print('\n'.join(problems)); sys.exit(1)
if not features:
    print('NO GEOMETRY LOADED — do not enable live alerts.')
