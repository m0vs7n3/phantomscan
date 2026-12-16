#!/bin/zsh
# Reconstruct a PhantomScan 3D photo folder into USDZ + GLB + viewer entry.
# Usage: tools/process_capture.sh <images-dir-or-capture-folder> <model-name> [detail=medium] [longest-dimension-metres]
set -euo pipefail
cd "$(dirname "$0")/.."
if [ "$#" -lt 2 ]; then echo "usage: tools/process_capture.sh <images-dir-or-capture-folder> <model-name> [detail] [longest_m]"; exit 1; fi
INPUT="$1"; NAME="$2"; DETAIL="${3:-medium}"; LONGEST="${4:-}"
if [ -d "$INPUT/images" ]; then IMAGES="$INPUT/images"; else IMAGES="$INPUT"; fi
if [ ! -d "$IMAGES" ]; then echo "not a directory: $IMAGES"; exit 1; fi
mkdir -p out/models web/models
OUT="out/models/${NAME}.usdz"
echo "== PhantomScan 3D =="
echo "images: $IMAGES"
echo "model:  $OUT ($DETAIL)"
/usr/bin/time -p bin/phantommesh "$IMAGES" "$OUT" "$DETAIL" unordered normal 2>&1 | tee "out/models/${NAME}.log" | grep -E 'phantommesh|real|user|sys' | tail -8
if [ ! -f "$OUT" ]; then echo "reconstruction did not produce $OUT"; exit 1; fi
cp "$OUT" "web/models/${NAME}.usdz"
echo "converting USDZ -> GLB with Blender..."
if [ -n "$LONGEST" ]; then
  blender -b -P tools/usdz_to_glb.py -- "$OUT" "web/models/${NAME}.glb" "$LONGEST" >/tmp/phantomscan_blender.log 2>&1
else
  blender -b -P tools/usdz_to_glb.py -- "$OUT" "web/models/${NAME}.glb" >/tmp/phantomscan_blender.log 2>&1
fi
grep -E 'IMPORTED_DIMS|SCALED_TO_LONGEST|EXPORTED' /tmp/phantomscan_blender.log || true
ls -lh "$OUT" "web/models/${NAME}.glb"
echo "open viewer: python3 -m http.server 8138 -d web  ->  http://127.0.0.1:8138/viewer.html?src=./models/${NAME}.glb"
