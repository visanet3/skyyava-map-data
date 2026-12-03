# SkyYava Карта — офлайн-данные зоны

Публичный репозиторий с офлайн-картой для приложения **SkyYava Карта**: зона Домодедово + 50 км.

Каждый понедельник GitHub Actions собирает свежие файлы и публикует их в разделе **Releases**:

| Файл | Что внутри |
|---|---|
| `zone.pmtiles` | векторная карта по схеме OpenMapTiles: дома, дороги, тропы, вода, подписи (OpenStreetMap) |
| `extra.pmtiles` | то, чего нет в OpenMapTiles: ЛЭП и опоры, вышки и мачты с высотой, просеки, заборы, лесополосы, насыпи, родники |
| `contours.pmtiles` | горизонтали через 5 м (утолщённые — через 25 м) по рельефу земли, с отметками высот |
| `dem.pmtiles` | рельеф земли без леса и зданий (GEDTM30): тени склонов, высоты, профиль |
| `dsm.pmtiles` | поверхность с лесом и строениями (Copernicus GLO-30): прямая видимость |
| `manifest.json` | версия, размеры и контрольные суммы файлов |

Приложение берёт их по адресу `releases/latest/download/…`.

Данные: © участники OpenStreetMap (ODbL 1.0); GEDTM30 © OpenGeoHub (CC BY 4.0); Copernicus DEM GLO-30 © DLR e.V. 2010–2014 и © Airbus Defence and Space GmbH 2014–2018, предоставлено в рамках программы Copernicus (ЕС/ЕКА).

Сборка вручную: `scripts/build.sh` (нужны Java 25, GDAL, osmium, tippecanoe, pmtiles, planetiler.jar в `tools/`).
