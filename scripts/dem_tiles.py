#!/usr/bin/env python3
"""Рельеф для приложения: тайлы terrarium (PNG 256) z8–12 в MBTiles.
Вход: GeoTIFF в EPSG:3857 (сглаженный DEM). Выход: dem.mbtiles → pmtiles convert."""
import math, sqlite3, sys, io
import numpy as np
from osgeo import gdal
from PIL import Image

src, out, bbox = sys.argv[1], sys.argv[2], [float(v) for v in sys.argv[3].split(',')]
W, S, E, N = bbox
R = 6378137.0

def tile_bounds(x, y, z):
    n = 2 ** z; size = 2 * math.pi * R / n
    minx = -math.pi * R + x * size; maxy = math.pi * R - y * size
    return minx, maxy - size, minx + size, maxy

def lon2x(lon, z): return int((lon + 180) / 360 * 2 ** z)
def lat2y(lat, z):
    r = math.radians(lat)
    return int((1 - math.log(math.tan(r) + 1 / math.cos(r)) / math.pi) / 2 * 2 ** z)

db = sqlite3.connect(out)
db.executescript("""CREATE TABLE IF NOT EXISTS metadata (name text, value text);
CREATE TABLE IF NOT EXISTS tiles (zoom_level integer, tile_column integer, tile_row integer, tile_data blob);
CREATE UNIQUE INDEX IF NOT EXISTS tile_index on tiles (zoom_level, tile_column, tile_row);""")
meta = {'name': 'SkyYava DEM', 'format': 'png', 'type': 'baselayer', 'minzoom': '8', 'maxzoom': '12',
        'bounds': f'{W},{S},{E},{N}', 'encoding': 'terrarium', 'attribution': 'Copernicus DEM GLO-30, GEDTM30 (OpenGeoHub, CC BY 4.0)'}
db.executemany('INSERT INTO metadata VALUES (?,?)', meta.items())
ds = gdal.Open(src)
count = 0
for z in range(8, 13):
    for x in range(lon2x(W, z), lon2x(E, z) + 1):
        for y in range(lat2y(N, z), lat2y(S, z) + 1):
            b = tile_bounds(x, y, z)
            t = gdal.Warp('', ds, format='MEM', outputBounds=b, width=256, height=256, resampleAlg='bilinear', dstNodata=-32768)
            a = t.GetRasterBand(1).ReadAsArray().astype(np.float64)
            if np.all(a <= -1000): continue
            a[a <= -1000] = 0
            v = a + 32768
            r = np.floor(v / 256); g = np.floor(v % 256); bb = np.floor((v - np.floor(v)) * 256)
            img = np.dstack([r, g, bb]).clip(0, 255).astype(np.uint8)
            buf = io.BytesIO(); Image.fromarray(img, 'RGB').save(buf, 'PNG', optimize=True)
            db.execute('INSERT OR REPLACE INTO tiles VALUES (?,?,?,?)', (z, x, (2 ** z - 1) - y, buf.getvalue()))
            count += 1
db.commit(); db.close()
print(f'тайлов рельефа: {count}')
