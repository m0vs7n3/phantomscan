#!/usr/bin/env python3
"""Figures for PhantomScan 3D paper and poster."""
import json, math, subprocess
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
FIG = ROOT / "out" / "figures"; FIG.mkdir(parents=True, exist_ok=True)
INK, PAPER, ORANGE, TEAL, MUTED, GRID = "#101820", "#F2EDE2", "#E86833", "#1C7C7A", "#6B7280", "#D9D2C3"
FONT = "Inter, Helvetica Neue, Arial, sans-serif"
MONO = "IBM Plex Mono, Menlo, monospace"
res = json.loads((ROOT / "data" / "results.json").read_text())
runs = {r["id"]: r for r in res["runs"]}

# ---------- composite render sheet (RGB on cream) ----------
def comp(path, out):
    im = Image.open(path).convert("RGBA")
    bg = Image.new("RGBA", im.size, (242, 237, 226, 255))
    bg.alpha_composite(im)
    bg.convert("RGB").save(out)

names = [("rock12_medium", "12 photos · one elevation"), ("rock24_medium", "24 photos · two elevations"),
         ("rock_medium", "36 photos · medium (reference)"), ("rock_full", "36 photos · full detail")]
tiles = []
for n, _ in names:
    src = FIG / f"render_{n}.png"
    if not src.exists():
        src = ROOT.parent / "phantomscan" / "out" / "figures" / f"render_{n}.png"
    im = Image.open(src).convert("RGBA")
    # crop to alpha bbox
    alpha = im.getchannel("A"); bbox = alpha.getbbox() or (0, 0, im.width, im.height)
    im = im.crop(bbox)
    bg = Image.new("RGBA", im.size, (247, 243, 234, 255)); bg.alpha_composite(im)
    tile = bg.convert("RGB")
    tile.thumbnail((560, 330), Image.LANCZOS)
    canvas = Image.new("RGB", (600, 380), "#F7F3EA")
    canvas.paste(tile, ((600 - tile.width) // 2, (360 - tile.height) // 2))
    tiles.append(canvas)

W, H = 1240, 840
sheet = Image.new("RGB", (W, H), PAPER); d = ImageDraw.Draw(sheet)
f_head = ImageFont.truetype("/System/Library/Fonts/Supplemental/Arial Bold.ttf", 22)
f_sub = ImageFont.truetype("/System/Library/Fonts/Menlo.ttc", 13)
f_lab = ImageFont.truetype("/System/Library/Fonts/Menlo.ttc", 12)
d.text((36, 30), "SAME REAL ROCK, FEWER PHOTOS: WHERE QUALITY AND COVERAGE CHANGE", font=f_sub, fill=ORANGE)
d.text((36, 56), "36 HEIC photos → 12 / 24 / 36 photo ablations, medium detail, identical pipeline", font=f_head, fill=INK)
for i, (tile, (nid, label)) in enumerate(zip(tiles, names)):
    x = 26 + (i % 2) * 600; y = 104 + (i // 2) * 352
    sheet.paste(tile, (x, y))
    r = runs[nid]
    metric = "REFERENCE" if r["chamfer_pct_diag"] == 0 else f"CHAMFER {r['chamfer_pct_diag']:.2f}% DIAG"
    short = label.split(" · ")[0].upper(); extra = label.split(" · ")[1].upper() if " · " in label else ""
    d.text((x + 16, y + 338), f"{short} · {extra} · {metric} · {r['triangles']//1000}K TRIS", font=f_lab, fill=INK)
    d.rectangle([x - 1, y - 1, x + 599, y + 379], outline=GRID)
sheet.save(FIG / "fig_ablation.png")
print("wrote fig_ablation.png")

# ---------- photo strip ----------
photos = ["IMG_0019_A", "IMG_0055_B", "IMG_0091_C"]
thumbs = []
for p in photos:
    src = ROOT / "data" / "samples" / "rock36" / f"{p}.HEIC"
    dst = Path("/tmp") / f"{p}.jpg"
    subprocess.run(["sips", "-s", "format", "jpeg", "-Z", "720", str(src), "--out", str(dst)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    im = Image.open(dst).convert("RGB"); im.thumbnail((420, 330), Image.LANCZOS); thumbs.append(im)
strip = Image.new("RGB", (1300, 390), "#F7F3EA"); d = ImageDraw.Draw(strip)
d.text((20, 16), "REAL INPUT: 36 HEIC PHOTOS, 3 ELEVATIONS × 12", font=f_sub, fill=ORANGE)
for i, im in enumerate(thumbs):
    x = 20 + i * 426
    strip.paste(im, (x + (400 - im.width)//2, 56 + (310 - im.height)//2))
    d.rectangle([x, 56, x + 400, 366], outline=GRID)
strip.save(FIG / "fig_photos.png")
print("wrote fig_photos.png")

# ---------- ablation chart SVG ----------
w, h = 1240, 430
g = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}" font-family="{FONT}"><rect width="{w}" height="{h}" fill="{PAPER}"/>']
g.append(f'<text x="40" y="38" font-family="{MONO}" font-size="11" font-weight="700" letter-spacing="1.6" fill="{ORANGE}">REAL PHOTO SET · ROCK · MEDIUM DETAIL · REFERENCE = 36 PHOTOS</text>')
g.append(f'<text x="40" y="72" font-size="25" font-weight="700" fill="{INK}">24 photos capture most of the shape; 12 is close but visibly rougher</text>')
# left: chamfer line
lx, ly, lw, lh = 60, 130, 500, 210
g.append(f'<text x="{lx}" y="{ly-12}" font-family="{MONO}" font-size="10.5" font-weight="700" fill="{INK}" letter-spacing="1.1">NORMALIZED CHAMFER TO 36-PHOTO REFERENCE (% OF DIAGONAL)</text>')
for i, v in enumerate([0.0, 0.5, 1.0, 1.5]):
    yy = ly + lh - lh * v / 1.5
    g.append(f'<line x1="{lx}" y1="{yy:.1f}" x2="{lx+lw}" y2="{yy:.1f}" stroke="{GRID}"/>')
    g.append(f'<text x="{lx-8}" y="{yy+4:.1f}" text-anchor="end" font-family="{MONO}" font-size="10" fill="{MUTED}">{v:.1f}%</text>')
pts = []
for i, nid in enumerate(["rock12_medium", "rock24_medium", "rock_medium"]):
    n = runs[nid]["photos"]; v = runs[nid]["chamfer_pct_diag"]
    x = lx + 50 + (n - 12) / 24 * (lw - 100)
    y = ly + lh - lh * v / 1.5
    pts.append((x, y, n, v))
g.append('<polyline points="' + " ".join(f"{x:.1f},{y:.1f}" for x, y, _, _ in pts) + f'" fill="none" stroke="{ORANGE}" stroke-width="3"/>')
for x, y, n, v in pts:
    g.append(f'<circle cx="{x:.1f}" cy="{y:.1f}" r="6" fill="{INK}"/>')
    g.append(f'<text x="{x:.1f}" y="{y-14:.1f}" text-anchor="middle" font-family="{MONO}" font-size="12" font-weight="700" fill="{INK}">{v:.2f}%</text>')
    g.append(f'<text x="{x:.1f}" y="{ly+lh+22}" text-anchor="middle" font-family="{MONO}" font-size="11" fill="{MUTED}">{n} photos</text>')
# right: runtime bars
rx, ry, rw, rh = 690, 130, 490, 210
g.append(f'<text x="{rx}" y="{ry-12}" font-family="{MONO}" font-size="10.5" font-weight="700" fill="{INK}" letter-spacing="1.1">WALL-CLOCK RECONSTRUCTION TIME (s)</text>')
for i, v in enumerate([0, 30, 60, 90]):
    yy = ry + rh - rh * v / 100
    g.append(f'<line x1="{rx}" y1="{yy:.1f}" x2="{rx+rw}" y2="{yy:.1f}" stroke="{GRID}"/>')
    g.append(f'<text x="{rx-8}" y="{yy+4:.1f}" text-anchor="end" font-family="{MONO}" font-size="10" fill="{MUTED}">{v}s</text>')
for i, nid in enumerate(["rock12_medium", "rock24_medium", "rock_medium"]):
    t = runs[nid]["runtime_s"]; n = runs[nid]["photos"]
    bh = rh * t / 100; bw = 84
    bx = rx + 55 + i * 155
    g.append(f'<rect x="{bx}" y="{ry+rh-bh:.1f}" width="{bw}" height="{bh:.1f}" fill="{INK if n!=24 else ORANGE}"/>')
    g.append(f'<text x="{bx+bw/2}" y="{ry+rh-bh-8:.1f}" text-anchor="middle" font-family="{MONO}" font-size="12" font-weight="700" fill="{INK}">{t:.1f}s</text>')
    g.append(f'<text x="{bx+bw/2}" y="{ry+rh+22}" text-anchor="middle" font-family="{MONO}" font-size="11" fill="{MUTED}">{n} photos</text>')
g.append(f'<line x1="40" y1="388" x2="{w-40}" y2="388" stroke="{INK}" stroke-opacity=".16"/>')
g.append(f'<text x="40" y="412" font-family="{MONO}" font-size="10.5" fill="{MUTED}">12→24 photos cuts Chamfer in half (1.29→0.60% diag); 24→36 adds 0.60 pp for 11.4 s more. Full detail (36 photos) doubles triangles to 100k at 72.8 MB USDZ, 0.59% Chamfer to medium.</text>')
g.append("</svg>")
(FIG / "fig_ablation.svg").write_text("".join(g))
print("wrote fig_ablation.svg")
