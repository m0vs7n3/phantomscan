#!/usr/bin/env python3
"""PhantomScan 3D local reconstruction server for the iPhone app.

Runs on the Mac, listens on 0.0.0.0:8765.
Phone POSTs /reconstruct?name=<model>&detail=<medium|full> with body:
  repeated [uint64 big-endian byte length][JPEG bytes]
Server writes images, runs bin/phantommesh, returns USDZ bytes.
GET /health returns JSON status.
"""
from __future__ import annotations

import json
import os
import shutil
import struct
import subprocess
import sys
import tempfile
import threading
import time
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUTDIR = ROOT / "out" / "models"
OUTDIR.mkdir(parents=True, exist_ok=True)
CLI = ROOT / "bin" / "phantommesh"
PORT = int(os.environ.get("PHANTOMSCAN_PORT", "8765"))
LOCK = threading.Lock()
LOG = ROOT / "out" / "recon_server.log"


def log(msg: str) -> None:
    line = time.strftime("%H:%M:%S ") + msg
    print(line, flush=True)
    try:
        with LOG.open("a") as f:
            f.write(line + "\n")
    except Exception:
        pass


def safe_name(raw: str) -> str:
    keep = "".join(c for c in raw if c.isalnum() or c in "-_.")
    return (keep or ("model_" + time.strftime("%Y%m%d-%H%M%S")))[:80]


class Handler(BaseHTTPRequestHandler):
    server_version = "PhantomScanRecon/1.0"

    def log_message(self, fmt, *args):
        # quiet default HTTP logging
        pass

    def _send(self, code: int, body: bytes, content_type: str, extra: dict | None = None):
        self.send_response(code)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        if extra:
            for k, v in extra.items():
                self.send_header(k, v)
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path.startswith("/health"):
            body = json.dumps({"ok": True, "service": "phantomscan-recon", "port": PORT}).encode()
            self._send(200, body, "application/json")
        else:
            self._send(404, b"not found", "text/plain")

    def do_POST(self):
        parsed = urllib.parse.urlparse(self.path)
        if parsed.path != "/reconstruct":
            self._send(404, b"not found", "text/plain")
            return
        qs = urllib.parse.parse_qs(parsed.query)
        name = safe_name(qs.get("name", [""])[0] or ("model_" + time.strftime("%Y%m%d-%H%M%S")))
        detail = (qs.get("detail", ["medium"])[0] or "medium").lower()
        if detail not in ("preview", "reduced", "medium", "full"):
            detail = "medium"
        try:
            length = int(self.headers.get("Content-Length", "0"))
        except ValueError:
            length = 0
        if length <= 0 or length > 600 * 1024 * 1024:
            self._send(400, b"bad content length", "text/plain")
            return
        body = self.rfile.read(length)
        # parse repeated [uint64 BE len][bytes]
        images: list[bytes] = []
        pos = 0
        try:
            while pos < len(body):
                if pos + 8 > len(body):
                    break
                n = struct.unpack(">Q", body[pos:pos + 8])[0]
                pos += 8
                if n == 0 or pos + n > len(body):
                    break
                images.append(body[pos:pos + n])
                pos += n
        except Exception as e:
            self._send(400, f"bad payload: {e}".encode(), "text/plain")
            return
        log(f"request name={name} detail={detail} images={len(images)} bytes={len(body)}")
        if not images:
            self._send(400, b"no images", "text/plain")
            return
        with LOCK:
            tmp = Path(tempfile.mkdtemp(prefix="phantomscan_recon_"))
            try:
                imgdir = tmp / "images"
                imgdir.mkdir(parents=True)
                for i, data in enumerate(images, 1):
                    (imgdir / f"{i:04d}.jpg").write_bytes(data)
                out = OUTDIR / f"{name}.usdz"
                if out.exists():
                    out.unlink()
                cmd = [str(CLI), str(imgdir), str(out), detail, "unordered", "normal"]
                log("run " + " ".join(cmd))
                t0 = time.time()
                proc = subprocess.run(cmd, capture_output=True, text=True, timeout=1800)
                elapsed = time.time() - t0
                log(f"done rc={proc.returncode} elapsed={elapsed:.1f}s out_exists={out.exists()}")
                tail = "\n".join(proc.stdout.splitlines()[-6:])
                if proc.returncode != 0 or not out.exists():
                    msg = f"reconstruction failed (rc={proc.returncode})\n{tail}\n{proc.stderr[-800:]}"
                    self._send(500, msg.encode(), "text/plain")
                    return
                data = out.read_bytes()
                self._send(200, data, "application/octet-stream", {
                    "X-Model-Name": name,
                    "X-Elapsed-Sec": f"{elapsed:.1f}",
                    "X-Images": str(len(images)),
                })
                log(f"returned {len(data)} bytes for {name}.usdz")
            except subprocess.TimeoutExpired:
                self._send(504, b"reconstruction timed out on Mac", "text/plain")
            except Exception as e:
                self._send(500, f"server error: {e}".encode(), "text/plain")
            finally:
                shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    if not CLI.exists():
        sys.exit(f"missing {CLI}")
    log(f"listening on 0.0.0.0:{PORT} (CLI={CLI})")
    ThreadingHTTPServer(("0.0.0.0", PORT), Handler).serve_forever()
