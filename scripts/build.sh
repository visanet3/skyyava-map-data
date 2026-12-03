#!/usr/bin/env bash
# Сборка офлайн-карты зоны: OpenStreetMap (схема OpenMapTiles) + горизонтали + рельеф.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/zone.env
W=work; OUT=dist; mkdir -p $W $OUT
IFS=, read -r MINX MINY MAXX MAXY <<< "$BBOX"

echo "::group::OpenStreetMap"
[ -f $W/cfd.osm.pbf ] || curl -fsSL --retry 6 --retry-all-errors --retry-delay 30 --connect-timeout 30 -o $W/cfd.osm.pbf https://download.geofabrik.de/russia/central-fed-district-latest.osm.pbf
osmium extract --overwrite -b "$BBOX" -s smart $W/cfd.osm.pbf -o $W/zone.osm.pbf
OSM_DATE=$(osmium fileinfo -g header.option.osmosis_replication_timestamp $W/cfd.osm.pbf || true)
echo "Данные OSM на: ${OSM_DATE:-неизвестно}"
echo "::endgroup::"

echo "::group::Векторные тайлы (Planetiler)"
java -Xmx12g -jar tools/planetiler.jar --osm-path=$W/zone.osm.pbf --output=$OUT/zone.pmtiles --download --download-dir=$W/sources \
  --bounds="$BBOX" --maxzoom=14 --languages=ru,en --force
echo "::endgroup::"

echo "::group::Рельеф (Copernicus GLO-30)"
TIFS=()
for lat in 54 55; do for lon in 036 037 038; do
  n="Copernicus_DSM_COG_10_N${lat}_00_E${lon}_00_DEM"
  [ -f $W/$n.tif ] || curl -fsSL --retry 6 --retry-all-errors --retry-delay 30 --connect-timeout 30 -o $W/$n.tif "https://copernicus-dem-30m.s3.amazonaws.com/$n/$n.tif"
  TIFS+=("$W/$n.tif")
done; done
gdalbuildvrt -q $W/dem.vrt "${TIFS[@]}"
gdalwarp -q -overwrite -te $MINX $MINY $MAXX $MAXY -te_srs EPSG:4326 -t_srs EPSG:3857 -tr 20 20 -r cubic -co COMPRESS=DEFLATE -co TILED=YES $W/dem.vrt $W/dem3857.tif
python3 scripts/smooth.py $W/dem3857.tif $W/dem_light.tif 0.8      # для теней и профиля
python3 scripts/smooth.py $W/dem3857.tif $W/dem_contour.tif 2.2    # для горизонталей
echo "::endgroup::"

echo "::group::Горизонтали"
rm -f $W/contours.gpkg
gdal_contour -q -a ele -i 5 $W/dem_contour.tif $W/contours.gpkg
ogr2ogr -f GPKG -t_srs EPSG:4326 -simplify 2 $W/contours4326.gpkg $W/contours.gpkg
python3 scripts/contours.py $W/contours4326.gpkg $W/contours.geojsons
tippecanoe -q -f -o $W/contours.mbtiles -l contours -Z9 -z14 --no-tile-size-limit --simplification=4 \
  -j '{"contours":["any",["==","level",1],[">=","$zoom",12]]}' -P $W/contours.geojsons
tools/pmtiles convert $W/contours.mbtiles $OUT/contours.pmtiles
echo "::endgroup::"

echo "::group::Тайлы рельефа"
rm -f $W/dem.mbtiles
python3 scripts/dem_tiles.py $W/dem_light.tif $W/dem.mbtiles "$BBOX"
tools/pmtiles convert $W/dem.mbtiles $OUT/dem.pmtiles
echo "::endgroup::"

echo "::group::Манифест"
VER=$(date -u +%Y%m%d)
python3 - "$VER" "${OSM_DATE:-}" <<'PY'
import hashlib, json, os, sys
ver, osm = sys.argv[1], sys.argv[2]
env = dict(l.split('=', 1) for l in open('scripts/zone.env', encoding='utf-8') if '=' in l and not l.startswith('#'))
files = []
for n in ['zone.pmtiles', 'contours.pmtiles', 'dem.pmtiles']:
    p = os.path.join('dist', n); h = hashlib.sha256()
    with open(p, 'rb') as f:
        for ch in iter(lambda: f.read(1 << 20), b''): h.update(ch)
    files.append({'name': n, 'size': os.path.getsize(p), 'sha256': h.hexdigest()})
m = {'version': ver, 'osmDate': osm, 'zone': env['ZONE_NAME'].strip('"'), 'center': [float(env['CENTER_LON']), float(env['CENTER_LAT'])],
     'radiusKm': float(env['RADIUS_KM']), 'bbox': [float(v) for v in env['BBOX'].strip('"').split(',')], 'files': files}
json.dump(m, open('dist/manifest.json', 'w'), ensure_ascii=False, indent=1)
print(json.dumps(m, ensure_ascii=False, indent=1))
PY
echo "::endgroup::"
ls -la $OUT
