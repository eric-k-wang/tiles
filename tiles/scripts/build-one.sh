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

echo "Building: $NAME"
echo "Input: $INPUT"
echo "Output: $OUT_DIR"

docker run --rm -v "$ROOT:/data" \
  ghcr.io/osgeo/gdal:alpine-small-latest \
  gdal_translate \
  -of GTiff \
  -a_ullr "$WEST" "$NORTH" "$EAST" "$SOUTH" \
  -a_srs EPSG:4326 \
  "/data/sources/$NAME/input.png" \
  "/data/outputs/$NAME/output.tif"

docker run --rm -v "$ROOT:/data" \
  ghcr.io/osgeo/gdal:alpine-small-latest \
  gdalwarp \
  -r near \
  -t_srs EPSG:3857 \
  "/data/outputs/$NAME/output.tif" \
  "/data/outputs/$NAME/output_3857.tif"

docker run --rm -v "$ROOT:/data" \
  ghcr.io/osgeo/gdal:alpine-normal-latest \
  python3 -m osgeo_utils.gdal2tiles \
  -r near \
  -z "${MIN_Z}-${MAX_Z}" \
  --xyz \
  "/data/outputs/$NAME/output_3857.tif" \
  "/data/outputs/$NAME/tiles"

mkdir -p "$ROOT/tiles/$NAME"
rm -rf "$ROOT/tiles/$NAME"
cp -R "$OUT_DIR/tiles" "$ROOT/tiles/$NAME"

echo "Done: $NAME"
