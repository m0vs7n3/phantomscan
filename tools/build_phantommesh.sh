#!/bin/zsh
# Build the macOS Object Capture CLI used by PhantomScan 3D.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p bin
swiftc -O tools/photogrammetry_cli.swift -o bin/phantommesh -framework RealityKit -framework Metal
echo "built bin/phantommesh"
