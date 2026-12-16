#!/bin/zsh
# Download the public Rock36 photo set and create the 12 / 24 / 36-photo subsets.
# Source: Apple Object Capture sample data (mirrored in sunyazhou13/RealityKitDemo).
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p data/samples
cd data/samples
if [ ! -f Rock36Images.zip ]; then
  echo "downloading Rock36Images.zip (~68 MB)..."
  ~/tools/curl-impersonate/curl_chrome146 -L -sS -o Rock36Images.zip \
    https://raw.githubusercontent.com/sunyazhou13/RealityKitDemo/main/CreatingAPhotogrammetryCommandLineApp/Data/Rock36Images.zip
fi
rm -rf rock36 rock12 rock24 && mkdir -p rock36 rock12 rock24
unzip -q -o Rock36Images.zip -d rock36
cp rock36/*_A.HEIC rock12/
cp rock36/*_A.HEIC rock36/*_B.HEIC rock24/
echo "rock12: $(ls rock12 | wc -l | tr -d ' ') photos"
echo "rock24: $(ls rock24 | wc -l | tr -d ' ') photos"
echo "rock36: $(ls rock36 | wc -l | tr -d ' ') photos"
