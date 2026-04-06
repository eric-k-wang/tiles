#!/usr/bin/env bash
set -euo pipefail

NAME="${1:?usage: build-one.sh <casino|conference>}"

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC_DIR="$ROOT/sources/$NAME"
OUT_DIR="$ROOT/outputs/$NAME"

INPUT="$SRC_DIR/input.png"
BOUNDS="$SRC_DIR/bounds.env"

if [[ ! -f "$INPUT" ]]; then
  echo "Missing input: $INPUT" >&2
  exit 1
fi

if [[ ! -f "$BOUNDS" ]]; then
  echo "Missing bounds file: $BOUNDS" >&2
  exit 1
fi

# shellcheck disable=SC1090
source "$BOUNDS"

mkdir -p "$OUT_DIR"
rm -rf "$OUT_DIR/tiles"
rm -f "$OUT_DIR/output.tif" "$OUT_DIR/output_3857.tif"

echo "Building: $NAME"
echo "Input: $INPUT"
echo "Output: $OUT_DIR"

# Georeference PNG -> GeoTIFF (same pixel grid; LZW keeps intermediates lossless.)
docker run --rm -v "$ROOT:/data" \
  ghcr.io/osgeo/gdal:alpine-small-latest \
  gdal_translate \
  -of GTiff \
  -co COMPRESS=LZW \
  -co TILED=YES \
  -a_ullr "$WEST" "$NORTH" "$EAST" "$SOUTH" \
  -a_srs EPSG:4326 \
  "/data/sources/$NAME/input.png" \
  "/data/outputs/$NAME/output.tif"

# Reproject to Web Mercator. Nearest avoids softening during warp.
docker run --rm -v "$ROOT:/data" \
  ghcr.io/osgeo/gdal:alpine-small-latest \
  gdalwarp \
  -overwrite \
  -r near \
  -t_srs EPSG:3857 \
  -co COMPRESS=LZW \
  -co TILED=YES \
  "/data/outputs/$NAME/output.tif" \
  "/data/outputs/$NAME/output_3857.tif"

# Tile with `gdal raster tile` (not python gdal2tiles): GDAL 3.11+ gdal2tiles delegates
# here and defaults to cubic resampling unless overridden. Use nearest for max zoom and
# for lower zooms (overview chain); PNG output stays lossless.
docker run --rm -v "$ROOT:/data" \
  ghcr.io/osgeo/gdal:alpine-small-latest \
  gdal raster tile \
  -i "/data/outputs/$NAME/output_3857.tif" \
  -o "/data/outputs/$NAME/tiles" \
  --min-zoom "$MIN_Z" \
  --max-zoom "$MAX_Z" \
  -r nearest \
  --overview-resampling nearest \
  --convention xyz \
  --webviewer none \
  -q

mkdir -p "$ROOT/tiles/$NAME"
rm -rf "$ROOT/tiles/$NAME"
cp -R "$OUT_DIR/tiles" "$ROOT/tiles/$NAME"

echo "Done: $NAME"
