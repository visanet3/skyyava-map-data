#!/usr/bin/env python3
"""Приводит GEDTM30 (рельеф без леса и зданий) к метрам и сверяет с Copernicus DSM.
Если масштаб не сходится (дециметры) — делит на 10. Если данных нет — код выхода 1."""
import sys
import numpy as np
from osgeo import gdal
dtm_path, dsm_path, out = sys.argv[1], sys.argv[2], sys.argv[3]
d = gdal.Open(dtm_path); s = gdal.Open(dsm_path)
a = d.GetRasterBand(1).ReadAsArray().astype(np.float64)
nod = d.GetRasterBand(1).GetNoDataValue()
bad = ~np.isfinite(a) | (np.abs(a) > 1e6)
if nod is not None: bad |= (a == nod)
if bad.mean() > 0.2: print('GEDTM30: слишком много пропусков'); sys.exit(1)
ref = s.GetRasterBand(1).ReadAsArray().astype(np.float64)
mr = np.nanmedian(np.where(ref > -1000, ref, np.nan)); md = np.nanmedian(np.where(bad, np.nan, a))
k = 1.0
if 5 < md / mr < 20: k = 0.1
elif not (0.7 < md / mr < 1.3): print(f'GEDTM30: неожиданный масштаб {md:.1f} против {mr:.1f}'); sys.exit(1)
a = a * k; a[bad] = -32768
drv = gdal.GetDriverByName('GTiff')
o = drv.Create(out, d.RasterXSize, d.RasterYSize, 1, gdal.GDT_Float32, ['COMPRESS=DEFLATE', 'TILED=YES'])
o.SetGeoTransform(d.GetGeoTransform()); o.SetProjection(d.GetProjection())
b = o.GetRasterBand(1); b.WriteArray(a.astype(np.float32)); b.SetNoDataValue(-32768); o.FlushCache()
print(f'GEDTM30: медиана {md * k:.1f} м (DSM {mr:.1f} м), масштаб ×{k}, разница DSM−DTM в среднем {mr - md * k:.1f} м')
