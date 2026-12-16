# PhantomScan 3D

**LiDAR-free object and room scanning on an iPhone: phone capture → textured 3D mesh → interactive viewer.**

Murod Olimjonov · 230782 · CS1-23 · 4-COV-10-413 · Fall 2026–2027.

PhantomScan 3D is a WeScan-style 3D scanner built around a non-LiDAR iPhone 17. The app captures overlapping photos (object orbit or room walk). A macOS tool built on Apple RealityKit Object Capture (`PhotogrammetrySession`) reconstructs a textured **USDZ** mesh and a **GLB** viewer copy. Models are viewed in 3D in the browser (`web/viewer.html`) and on the phone inside the app (SceneKit viewer with auto-rotate, wireframe and AR Quick Look).

Nothing is uploaded to a proprietary cloud. There is no LiDAR and no neural depth model.

## What is real and what is not

- **Real evidence**: a public 36-photo real object set (Apple's Object Capture sample `Rock36Images`, iPhone 12 Pro Max, 3 elevation passes × 12 HEIC) is reconstructed with our CLI. Four models are evaluated: 12, 24, 36 photos (medium detail), 36 photos (full detail), plus a depth-free JPEG version. Numbers: `data/results.json`, figures: `out/figures/`.
- **Phone app**: built and installed on `svin` (iPhone 17, no LiDAR), bundle `com.cvfinals.stream3dcapture` (display name PhantomScan 3D). Sample models `rock_medium.usdz` and `rock_full.usdz` are in its `Documents/models/`; the Scan tab captures object/room JPEG sets.
- **Not yet measured**: a tape-measured, phone-captured object set (the morning pilot). It is reported separately when collected and is never mixed into the Rock36 table.

## Pipeline

```
iPhone PhantomScan 3D (Scan tab)
  36 photos (Object orbit) or 48 photos (Room walk) → Documents/captures3d/<session>/images/*.jpg + capture.json
        │  devicectl copy from
        ▼
Mac
  tools/pull_captures.sh [session-id]
  tools/process_capture.sh <capture-folder-or-images-dir> <model-name> [detail=medium|full] [longest-dimension-metres]
      1. bin/phantommesh  → out/models/<model>.usdz       (Apple Object Capture, RealityKit)
      2. tools/usdz_to_glb.py (Blender headless) → web/models/<model>.glb
        │  devicectl copy to (optional, for phone viewing)
        ▼
Viewers
  web/viewer.html?src=./models/<model>.glb    (model-viewer, WebGL, drag/zoom/wireframe)
  iPhone Models tab → SceneKit 3D viewer (auto-rotate, wireframe) + AR Quick Look
```

## Reproduce the Rock36 evidence (no phone needed)

```bash
# 1. get the 36 real HEIC photos (Apple sample, mirrored)
tools/fetch_sample.sh                      # downloads Rock36Images.zip (~68 MB) and builds rock12 / rock24 / rock36

# 2. reconstruct (medium ≈ 1–1.5 min per model, full ≈ 5 min)
bin/phantommesh data/samples/rock12 out/models/rock12_medium.usdz medium unordered normal
bin/phantommesh data/samples/rock24 out/models/rock24_medium.usdz medium unordered normal
bin/phantommesh data/samples/rock36 out/models/rock_medium.usdz medium unordered normal
bin/phantommesh data/samples/rock36 out/models/rock_full.usdz full unordered normal

# 3. convert USDZ -> GLB for the web viewer
for m in rock12_medium rock24_medium rock_medium rock_full; do
  blender -b -P tools/usdz_to_glb.py -- out/models/$m.usdz web/models/$m.glb
done

# 4. quantitative evaluation (Blender + numpy)
blender -b -P tools/eval_models.py -- out/models/rock_medium.usdz \
  out/models/rock12_medium.usdz out/models/rock24_medium.usdz out/models/rock_medium.usdz out/models/rock_full.usdz \
  --out data/model_eval.json

# 5. viewer
python3 -m http.server 8138 -d web
# open http://127.0.0.1:8138/viewer.html
```

The prebuilt `bin/phantommesh` is included; rebuild with `tools/build_phantommesh.sh` if needed (Xcode 27.3, Swift compiler, RealityKit + Metal).

## Phone capture and return to the phone

```bash
# pull all phone captures to data/phone_captures
tools/pull_captures.sh
# or one session
tools/pull_captures.sh 20261217-081530_object

# reconstruct + convert; optional 4th argument restores metric scale from one measured length (metres)
tools/process_capture.sh data/phone_captures/captures3d/20261217-081530_object my_object medium 0.220

# push USDZ back so it appears in the phone Models tab
xcrun devicectl device copy to --device svin \
  --source out/models/my_object.usdz \
  --domain-type appDataContainer --domain-identifier com.cvfinals.stream3dcapture \
  --destination Documents/models/my_object.usdz
```

In the app: **Scan** tab → choose OBJECT (36 photos, 0.68 s apart) or ROOM (48 photos, 0.85 s apart) → **START CAPTURE** → orbit/walk slowly → automatic stop (or STOP & SAVE) → photos in `Documents/captures3d/<session>/`. The **Models** tab lists `Documents/models/*.usdz`, opens an inline SceneKit 3D viewer (drag = orbit, pinch = zoom, auto-rotate/wireframe toggles, AR Quick Look) and has an IMPORT button.

## Key results (Rock36 real photo set)

| Model | Photos | Detail | Time | USDZ | Triangles | Chamfer (% diag) | Extent error |
|---|---:|---|---:|---:|---:|---:|---:|
| rock12_medium | 12 | medium | 71.0 s | 29.1 MB | 50k | 1.29% | 0.15% |
| rock24_medium | 24 | medium | 80.7 s | 31.5 MB | 50k | 0.60% | 0.13% |
| rock_medium (ref) | 36 | medium | 92.1 s | 31.4 MB | 50k | 0.00% | 0.00% |
| rock_full | 36 | full | ~5 min | 72.8 MB | 100k | 0.59% | 0.16% |
| rock36_jpeg_medium | 36 | medium | 83.1 s | 31.9 MB | 50k | 0.58% | 0.15% |

- Chamfer is symmetric nearest-surface point distance to the 36-photo medium reference, after centring and scaling by bounding-box diagonal.
- **Diminishing returns**: 24 photos are within 0.60% of diagonal; 12 photos double that gap (1.29%) and look rougher under the rim.
- **Full detail** doubles triangles and 2.3× USDZ size for 0.59% geometric difference to medium; useful for close-up texture, not for shape.
- **Depth-free JPEG** (what a non-LiDAR iPhone app produces) preserves shape (0.58% Chamfer) but has arbitrary absolute scale: bbox 0.428 × 0.258 × 0.163 vs metric 0.220 × 0.133 × 0.085 (1.94× too large). One measured length (0.220 m) rescales the GLB to 0.220 × 0.133 × 0.084 m.
- The Rock36 HEICs come from an iPhone 12 Pro Max and carry embedded depth, which is why the reference model is metric. Our non-LiDAR phone captures JPEGs with no depth, so metric scale needs the optional measured-length argument.

## Second real photo set (visual validation, not in the Rock36 table)

To check that the pipeline is not rock-specific, `web/viewer.html` also ships **DICE 32**: 32 CC-BY photos of a painted dice from the *Photogrammetry Test Sets* collection (GitLab `photogrammetry-test-sets/dice-turntable-strong-lights-heavily-textured-w-watercolors`, CC-BY 4.0). It reconstructs in **64.5 s** at medium detail to **22.2 MB USDZ / 21.7 MB GLB, 50k triangles**, bbox 0.189 × 0.191 × 0.149 (arbitrary units: these photos have no depth, so the scale is not metric). It was reconstructed with the same `bin/phantommesh … medium` command and is shown as the **DICE 32** button in the viewer. It is a low-resolution photo set, so its texture is softer than Rock36; it is included as a second-object sanity check, not as an additional quantitative row.

## Repo map

```
ios/PhantomScan3D/      SwiftUI app: Scan (AVFoundation auto capture) + Models (SceneKit/Quick Look viewer)
tools/
  photogrammetry_cli.swift  Apple RealityKit Object Capture CLI source
  build_phantommesh.sh      compile CLI -> bin/phantommesh
  usdz_to_glb.py            Blender USDZ -> GLB, optional metric rescale
  eval_models.py            Blender geometry metrics (Chamfer, extents)
  pull_captures.sh          devicectl pull from phone
  process_capture.sh        pull-style end-to-end Mac pipeline
  fetch_sample.sh           download Rock36 sample and make 12/24/36 subsets
  make_figures.py           figures for paper/poster
web/                    viewer.html (model-viewer 4.1), models/*.glb, vendor/model-viewer.min.js
data/                   results.json, model_eval*.json, samples/ (not committed images)
out/                    models/, figures/, PDFs, demo video
docs/                   paper.html, poster.html, TOOLS.md, DEFENCE_QA.md, PITCH_8MIN.md, CAPTURE_GUIDE.md
```

## Credits and licences

- PhantomScan 3D original code: MIT (see `LICENSE`).
- Apple RealityKit Object Capture / PhotogrammetrySession is used through the macOS SDK; the `Rock36Images` sample photo set and derived models are Apple's sample data, used here for academic evaluation with attribution; source: Apple "Creating a Photogrammetry Command-Line App" sample code, mirrored at `sunyazhou13/RealityKitDemo`.
- `model-viewer` 4.1.0: Apache-2.0 (Google); Blender: GPL (used as a local tool); no code from weScan or Gemini Neon's earlier experiment is used.
- AI assistance was used to help build, run and document the project; all sources, numbers and code paths were checked; the author remains responsible for the submission.
