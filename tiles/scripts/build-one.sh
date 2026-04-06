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

TILE_SIZE_1X="${TILE_SIZE_1X:-256}"
TILE_SIZE_2X="${TILE_SIZE_2X:-512}"

mkdir -p "$OUT_DIR"
rm -rf "$OUT_DIR/tiles" "$OUT_DIR/tiles_1x" "$OUT_DIR/tiles_2x"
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

# TMS: build 256px tiles as z/x/y.png and 512px as z/x/y@2x.png so MapLibre templates like
# .../{z}/{x}/{y}{@2x}.png resolve correctly (empty @2x = 1x, "@2x" = retina).
_tile() {
  local size=$1
  local out_sub=$2
  docker run --rm -v "$ROOT:/data" \
    ghcr.io/osgeo/gdal:alpine-small-latest \
    gdal raster tile \
    -i "/data/outputs/$NAME/output_3857.tif" \
    -o "/data/outputs/$NAME/$out_sub" \
    --min-zoom "$MIN_Z" \
    --max-zoom "$MAX_Z" \
    -r nearest \
    --overview-resampling nearest \
    --tile-size "$size" \
    --convention xyz \
    --webviewer none \
    -q
}

_tile "$TILE_SIZE_1X" "tiles_1x"
if [[ -n "${TILE_SIZE_2X:-}" && "$TILE_SIZE_2X" != "0" ]]; then
  _tile "$TILE_SIZE_2X" "tiles_2x"
fi

PUB="$ROOT/tiles/$NAME"
rm -rf "$PUB"
mkdir -p "$PUB"

while IFS= read -r -d '' f; do
  rel="${f#"$OUT_DIR/tiles_1x/"}"
  d="$PUB/$(dirname "$rel")"
  mkdir -p "$d"
  cp "$f" "$PUB/$rel"
done < <(find "$OUT_DIR/tiles_1x" -name '*.png' -print0 2>/dev/null)

if [[ -n "${TILE_SIZE_2X:-}" && "$TILE_SIZE_2X" != "0" && -d "$OUT_DIR/tiles_2x" ]]; then
  while IFS= read -r -d '' f; do
    rel="${f#"$OUT_DIR/tiles_2x/"}"
    dir=$(dirname "$rel")
    base=$(basename "$rel" .png)
    d="$PUB/$dir"
    mkdir -p "$d"
    cp "$f" "$d/${base}@2x.png"
  done < <(find "$OUT_DIR/tiles_2x" -name '*.png' -print0)
fi

echo "Done: $NAME"
