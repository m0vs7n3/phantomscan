#!/bin/zsh
# Pull PhantomScan 3D capture folders from the paired iPhone to the Mac.
# Usage: tools/pull_captures.sh [session-id]   (no argument = all captures)
set -euo pipefail
cd "$(dirname "$0")/.."
DEVICE="${PHANTOMSCAN_DEVICE:-svin}"
BUNDLE="com.cvfinals.stream3dcapture"
DEST="data/phone_captures"
mkdir -p "$DEST"
if [ "$#" -ge 1 ] && [ -n "$1" ]; then
  SRC="Documents/captures3d/$1"
  echo "pulling $SRC from $DEVICE ..."
  xcrun devicectl device copy from --device "$DEVICE" --domain-type appDataContainer --domain-identifier "$BUNDLE" --source "$SRC" --destination "$DEST"
else
  echo "pulling Documents/captures3d from $DEVICE ..."
  xcrun devicectl device copy from --device "$DEVICE" --domain-type appDataContainer --domain-identifier "$BUNDLE" --source "Documents/captures3d" --destination "$DEST"
fi
echo "done. sessions:"
find "$DEST" -maxdepth 2 -name capture.json -print | sed 's#/capture.json##' | sort
