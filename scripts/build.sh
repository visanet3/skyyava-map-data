#!/usr/bin/env bash
# Сборка офлайн-карты зоны: OpenStreetMap (схема OpenMapTiles) + горизонтали + рельеф.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/zone.env
W=work; OUT=dist; mkdir -p $W $OUT
IFS=, read -r MINX MINY MAXX MAXY <<< "$BBOX"

echo "::group::OpenStreetMap"
CURL="curl -fsSL --retry 4 --retry-all-errors --retry-delay 20 --connect-timeout 30"
if [ ! -s $W/cfd.osm.pbf ]; then
  # основной источник — Geofabrik; запасной — openstreetmap.fr (Москва + Московская область, склеенные)
  if ! $CURL -o $W/cfd.osm.pbf https://download.geofabrik.de/russia/central-fed-district-latest.osm.pbf; then
    echo "Geofabrik недоступен, беру выгрузки openstreetmap.fr"
    FR=https://download.openstreetmap.fr/extracts/russia/central_federal_district
    $CURL -o $W/msk.osm.pbf $FR/moscow-latest.osm.pbf
    $CURL -o $W/mo.osm.pbf $FR/moscow_oblast-latest.osm.pbf
    osmium merge --overwrite $W/msk.osm.pbf $W/mo.osm.pbf -o $W/cfd.osm.pbf
  fi
fi
osmium extract --overwrite -b "$BBOX" -s smart $W/cfd.osm.pbf -o $W/zone.osm.pbf
OSM_DATE=$(osmium fileinfo -g header.option.osmosis_replication_timestamp $W/cfd.osm.pbf 2>/dev/null || osmium fileinfo -e -g data.timestamp.last $W/zone.osm.pbf 2>/dev/null || true)
echo "Данные OSM на: ${OSM_DATE:-неизвестно}"
echo "::endgroup::"

echo "::group::Векторные тайлы (Planetiler)"
java -Xmx12g -jar tools/planetiler.jar --osm-path=$W/zone.osm.pbf --output=$OUT/zone.pmtiles --download --download-dir=$W/sources \
  --bounds="$BBOX" --maxzoom=14 --languages=ru,en --force
echo "::endgroup::"

echo "::group::Дополнительные объекты (ЛЭП, вышки, просеки, заборы, шлагбаумы, охотничьи вышки, броды)"
osmium tags-filter --overwrite $W/zone.osm.pbf nw/power=line,minor_line,cable,tower,pole,substation \
  nw/man_made=mast,communications_tower,tower,water_tower,chimney,cutline,embankment \
  w/barrier=fence,wall,retaining_wall w/natural=tree_row n/natural=spring \
  n/barrier=gate,lift_gate,swing_gate n/amenity=hunting_stand,drinking_water n/tourism=viewpoint n/historic n/man_made=water_well n/ford=yes n/highway=ford \
  -o $W/extra.osm.pbf
osmium export --overwrite -f geojsonseq -a type -u type_id $W/extra.osm.pbf -o $W/extra-raw.geojsons
python3 scripts/extra.py $W/extra-raw.geojsons $W/extra.geojsons
tippecanoe -q -f -o $W/extra.mbtiles -l extra -Z11 -z14 --no-tile-size-limit --no-feature-limit -r1 $W/extra.geojsons
tools/pmtiles convert $W/extra.mbtiles $OUT/extra.pmtiles
echo "::endgroup::"

echo "::group::Рельеф: Copernicus GLO-30 (поверхность) и GEDTM30 (земля без леса и зданий)"
TIFS=()
for lat in 54 55; do for lon in 036 037 038; do
  n="Copernicus_DSM_COG_10_N${lat}_00_E${lon}_00_DEM"
  [ -f $W/$n.tif ] || curl -fsSL --retry 6 --retry-all-errors --retry-delay 30 --connect-timeout 30 -o $W/$n.tif "https://copernicus-dem-30m.s3.amazonaws.com/$n/$n.tif"
  TIFS+=("$W/$n.tif")
done; done
gdalbuildvrt -q -overwrite $W/dsm.vrt "${TIFS[@]}"
gdal_translate -q -projwin $MINX $MAXY $MAXX $MINY $W/dsm.vrt $W/dsm4326.tif
# GEDTM30 v1.2 (OpenGeoHub, CC BY 4.0): ансамблевая модель «голой земли» — горизонтали не скачут на лесе и домах
GEDTM=https://s3.opengeohub.org/global/dtm/v1.2/gedtm_rf_m_30m_s_20060101_20151231_go_epsg.4326.3855_v1.2.tif
DTM_SRC=$W/dsm4326.tif
if GDAL_HTTP_MAX_RETRY=5 GDAL_HTTP_RETRY_DELAY=10 gdal_translate -q -projwin $MINX $MAXY $MAXX $MINY /vsicurl/$GEDTM $W/gedtm_raw.tif \
   && python3 scripts/dtm_fix.py $W/gedtm_raw.tif $W/dsm4326.tif $W/gedtm.tif; then
  DTM_SRC=$W/gedtm.tif; DTM_NAME="GEDTM30"
else
  echo "::warning::GEDTM30 недоступен — рельеф и горизонтали по Copernicus DSM"; DTM_NAME="Copernicus GLO-30"
fi
echo "$DTM_NAME" > $W/dtm_name.txt
gdalwarp -q -overwrite -t_srs EPSG:3857 -tr 20 20 -r cubic -co COMPRESS=DEFLATE -co TILED=YES $DTM_SRC $W/dtm3857.tif
gdalwarp -q -overwrite -t_srs EPSG:3857 -tr 20 20 -r cubic -co COMPRESS=DEFLATE -co TILED=YES $W/dsm4326.tif $W/dsm3857.tif
python3 scripts/smooth.py $W/dtm3857.tif $W/dem_light.tif 0.7      # тени склонов, высоты, профиль
python3 scripts/smooth.py $W/dtm3857.tif $W/dem_contour.tif 1.6    # горизонтали
python3 scripts/smooth.py $W/dsm3857.tif $W/dsm_light.tif 0.5      # прямая видимость с лесом и строениями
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
rm -f $W/dsm.mbtiles
python3 scripts/dem_tiles.py $W/dsm_light.tif $W/dsm.mbtiles "$BBOX"
tools/pmtiles convert $W/dsm.mbtiles $OUT/dsm.pmtiles
echo "::endgroup::"

echo "::group::Манифест"
VER=$(date -u +%Y%m%d)
python3 - "$VER" "${OSM_DATE:-}" <<'PY'
import hashlib, json, os, sys
ver, osm = sys.argv[1], sys.argv[2]
env = {k.strip(): v.strip().strip('"') for k, v in (l.split('=', 1) for l in open('scripts/zone.env', encoding='utf-8') if '=' in l and not l.startswith('#'))}
files = []
for n in ['zone.pmtiles', 'extra.pmtiles', 'contours.pmtiles', 'dem.pmtiles', 'dsm.pmtiles']:
    p = os.path.join('dist', n); h = hashlib.sha256()
    with open(p, 'rb') as f:
        for ch in iter(lambda: f.read(1 << 20), b''): h.update(ch)
    files.append({'name': n, 'size': os.path.getsize(p), 'sha256': h.hexdigest()})
m = {'version': ver, 'osmDate': osm, 'zone': env['ZONE_NAME'], 'center': [float(env['CENTER_LON']), float(env['CENTER_LAT'])],
     'dtm': open('work/dtm_name.txt').read().strip(), 'radiusKm': float(env['RADIUS_KM']), 'bbox': [float(v) for v in env['BBOX'].split(',')], 'files': files}
json.dump(m, open('dist/manifest.json', 'w'), ensure_ascii=False, indent=1)
print(json.dumps(m, ensure_ascii=False, indent=1))
PY
echo "::endgroup::"
ls -la $OUT
