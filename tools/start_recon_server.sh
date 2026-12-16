#!/bin/zsh
# Start the PhantomScan 3D Mac reconstruction server (listens on 0.0.0.0:8765).
set -euo pipefail
cd "$(dirname "$0")/.."
if lsof -nP -iTCP:8765 -sTCP:LISTEN >/dev/null 2>&1; then
  echo "recon server already running on :8765"
  curl -sS --max-time 2 http://127.0.0.1:8765/health || true
  echo
  exit 0
fi
mkdir -p out
nohup python3 server/recon_server.py > out/recon_server.out 2>&1 &
echo $! > out/recon_server.pid
sleep 0.8
cat out/recon_server.out
IP=$(ipconfig getifaddr en0 || true)
echo "Mac LAN IP: ${IP:-unknown}"
echo "Phone app server field should be: http://${IP:-192.168.100.122}:8765"
curl -sS --max-time 2 "http://127.0.0.1:8765/health"; echo
