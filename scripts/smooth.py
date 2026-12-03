#!/usr/bin/env python3
"""Гауссово сглаживание DEM (убирает «шум» леса и зданий у горизонталей)."""
import sys
import numpy as np
from osgeo import gdal
from scipy.ndimage import gaussian_filter
src, dst, sigma = sys.argv[1], sys.argv[2], float(sys.argv[3])
ds = gdal.Open(src)
a = ds.GetRasterBand(1).ReadAsArray().astype(np.float32)
nod = ds.GetRasterBand(1).GetNoDataValue()
mask = (a == nod) if nod is not None else np.zeros_like(a, bool)
a[mask] = np.nan
fill = np.where(np.isnan(a), np.nanmean(a), a)
sm = gaussian_filter(fill, sigma)
sm[mask] = nod if nod is not None else 0
drv = gdal.GetDriverByName('GTiff')
out = drv.Create(dst, ds.RasterXSize, ds.RasterYSize, 1, gdal.GDT_Float32, ['COMPRESS=DEFLATE', 'TILED=YES'])
out.SetGeoTransform(ds.GetGeoTransform()); out.SetProjection(ds.GetProjection())
b = out.GetRasterBand(1); b.WriteArray(sm)
if nod is not None: b.SetNoDataValue(nod)
out.FlushCache()
print('сглажено, sigma =', sigma)
