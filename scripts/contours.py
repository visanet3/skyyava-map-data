#!/usr/bin/env python3
"""Горизонтали → GeoJSONSeq с полями ele (м) и level (1 — утолщённая, каждые 25 м)."""
import json, sys
from osgeo import ogr
src, dst = sys.argv[1], sys.argv[2]
ds = ogr.Open(src); lyr = ds.GetLayer(0)
n = 0
with open(dst, 'w') as f:
    for feat in lyr:
        ele = float(feat.GetField('ele'))
        g = json.loads(feat.GetGeometryRef().ExportToJson())
        f.write(json.dumps({'type': 'Feature', 'properties': {'ele': int(round(ele)), 'level': 1 if round(ele) % 25 == 0 else 0}, 'geometry': g}) + '\n')
        n += 1
print('горизонталей:', n)
