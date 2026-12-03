#!/usr/bin/env python3
"""Объекты OSM, которых нет в схеме OpenMapTiles: ЛЭП и опоры, вышки и мачты, просеки,
заборы, лесополосы, насыпи, родники. Вход — GeoJSONSeq из osmium export, выход — GeoJSONSeq для tippecanoe."""
import json, re, sys

def height(t):
    for k in ('height', 'tower:height'):
        v = t.get(k)
        if v:
            m = re.match(r'^\s*(\d+(?:[.,]\d+)?)', v)
            if m: return round(float(m.group(1).replace(',', '.')), 1)
    return None

def kind(t):
    p = t.get('power'); mm = t.get('man_made'); b = t.get('barrier'); n = t.get('natural')
    if p == 'line': return 'power_line', 12
    if p in ('minor_line', 'cable'): return 'power_minor', 14
    if p == 'tower': return 'power_tower', 14
    if p == 'pole': return 'power_pole', 14
    if p in ('substation',): return 'substation', 13
    if mm in ('mast', 'communications_tower', 'tower', 'water_tower', 'chimney'):
        return ('mast' if mm != 'chimney' else 'chimney'), 12
    if mm == 'cutline': return 'cutline', 12
    if mm == 'embankment' or t.get('embankment') == 'yes': return 'embankment', 14
    if b in ('fence', 'wall', 'retaining_wall'): return 'fence', 14
    if n == 'tree_row': return 'tree_row', 13
    if n == 'spring': return 'spring', 13
    if b in ('gate', 'lift_gate', 'swing_gate'): return 'gate', 14
    if t.get('amenity') == 'hunting_stand': return 'hunting_stand', 13
    if t.get('tourism') == 'viewpoint': return 'viewpoint', 13
    if t.get('historic') in ('memorial', 'monument', 'ruins', 'archaeological_site', 'wayside_cross', 'wayside_shrine', 'castle', 'manor', 'fort', 'tomb'): return 'historic', 13
    if mm == 'water_well' or t.get('amenity') == 'drinking_water': return 'well', 14
    if t.get('ford') == 'yes' or t.get('highway') == 'ford': return 'ford', 14
    return None, None

src, dst = sys.argv[1], sys.argv[2]
n = 0
with open(src, encoding='utf-8') as f, open(dst, 'w', encoding='utf-8') as out:
    for line in f:
        line = line.strip().lstrip('\x1e')
        if not line: continue
        ft = json.loads(line); t = ft.get('properties') or {}
        k, minz = kind(t)
        if not k: continue
        g = ft['geometry']
        if k in ('power_tower', 'power_pole', 'mast', 'chimney', 'spring', 'gate', 'hunting_stand', 'viewpoint', 'well', 'ford') and g['type'] != 'Point':
            continue
        if k == 'historic' and g['type'] != 'Point':
            continue
        if k == 'substation' and g['type'] == 'Polygon':
            pass
        props = {'kind': k}
        h = height(t)
        if h is not None: props['height'] = h
        for key in ('name', 'voltage', 'tower:type', 'ref'):
            if t.get(key): props[key.replace(':', '_')] = t[key][:40]
        out.write(json.dumps({'type': 'Feature', 'properties': props, 'geometry': g,
                              'tippecanoe': {'minzoom': minz, 'layer': 'extra'}}, ensure_ascii=False) + '\n')
        n += 1
print('доп. объектов:', n)
