# What weScan.io uses, and what was recreated locally

Checked 17 Dec 2026.

## What weScan is (public evidence)

- **Company**: weScan B.V., Amsterdam; product of 3DUniversum (co-founders Theo Gevers and Sezer Karaoglu, University of Amsterdam computer-vision lab; 29 employees, mostly Turkey/Netherlands). Source: LinkedIn company pages, 3DUniversum/weScan posts.
- **LiDAR path**: iPhone/iPad Pro LiDAR; App Store 1.0.5; accuracy page reports **1.5 cm median** difference vs Bluetooth laser measurements over 126,893 readings on 235,355 properties. LiDAR is the main advertised capture path.
- **"Video, no LiDAR depth" claim**: accuracy page reports **3.0 cm median** over 1,000 floors / 2,757 laser readings, "none used to train the model", "Our own 3D AI model rebuilds the rooms from phone video alone." **But footnote 03 states: "The video model is new. It was tested with camera tracking from LiDAR iPhones; phones without LiDAR have not been tested yet."** App Store description says on a device without LiDAR the app records with the rear camera and gives a **floor plan only**.
- **Additional statements**: "Our AI-based 3D reconstruction runs live on your phone, also without LiDAR" (FAQ) and LinkedIn: "Upload and unlock extra fascinating features... AI-powered advanced 3D technology" via servers. So the product mixes on-device capture/processing with server-side AI and human plan checking; the exact production model/weights are proprietary and not published.
- **No public code, weights, white paper details or architecture** disclose the model. It is trained on their own ~235k-property laser ground-truth dataset (142× larger than ARKitScenes). We cannot copy that data or model; any recreation is a clean-room approximation.

## What was built to approximate the speed claim on a non-LiDAR iPhone

Because Apple's on-device `PhotogrammetrySession` is **not supported** on the user's iPhone 17 (`PhotogrammetrySession.isSupported = false`, probed via launch arg `-probe`), the app now has two buttons after capture:

1. **FAST 3D · ON DEVICE · UNDER 10 s** — pure on-device:
   - CoreML **Depth Anything V2 Small F16** (Apple's official CoreML package, 48 MB, Apache-2.0; 518×392 input; ~28 ms inference on this Mac) predicts relative depth from the centre captured photo.
   - Vision foreground mask (`VNGenerateForegroundInstanceMaskRequest`, iOS 17+) isolates the object; in Simulator where Vision fails, a corner-colour flood-fill fallback cuts the background.
   - The app back-projects the 259×196 depth grid to a textured triangle mesh in SceneKit, writes `<session>_fast.scn` (~1 MB) into `Documents/models` and opens it in the built-in 3D viewer.
   - **Measured locally (iPhone 18 Pro Simulator on the Mac, 36 real Rock36 JPEGs): 2.33 s wall-clock** end-to-end (model load + CoreML depth + Vision/fallback mask + mesh + SCN write), saved as `testsession_fast.scn`. This is under 10 s locally. On the A19 iPhone the CoreML part should be similar or faster; the simulator uses the Mac CPU/GPU.
   - Limitation: this is a **single-photo 2.5D relief cutout**, not a 360 multi-view surface. Its depth is relative (arbitrary units) and the back is not modelled. It gives the instant "3D in hand" feel but not metrological accuracy.

2. **HIGH-DETAIL · MAC PHOTOGRAMMETRY · ~90 s** — existing `phantommesh` pipeline (Apple RealityKit Object Capture via local server; 24 photos → 31.6 MB textured USDZ in 54–80 s; Chamfer 0.60% vs 36-photo reference; metric scale via one measured length). This remains the accurate path.

## Honest scorecard vs weScan

| Claim | weScan | PhantomScan 3D | Verdict |
|---|---|---|---|
| On-device live 3D on non-LiDAR phone | Claimed live AI on phone; non-LiDAR test not published; app stores say floor-plan only without LiDAR | Fast 3D on device 2.33 s local simulator, textured cutout `.scn`; not 360 surface | Speed matched in simulator; accuracy/coverage not matched |
| 3 cm median metric accuracy without LiDAR | Proprietary, LiDAR-trained/validated pipeline on 1,000 floors | Not claimed; single-photo depth is relative scale; photogrammetry path calibrated by one ruler length | Not matched; cannot be honestly claimed from one photo |
| Rich 3D floor plan / CAD / BIM | Yes (DWG/DXF/IFC/SKP/OBJ) | Fast: `.scn` in-app cutout; HQ: USDZ/GLB mesh only | Not matched |
| Speed vs quality | Live 3D on device + human check next day | 2.3 s local fast preview + ~1.5 min Mac HQ | Two-tier compromise |
| Data/weights | 235k laser-scanned properties, internal 3D AI | Public Apple Depth Anything V2 Small + Apple Object Capture + our code | Clean-room approximation |

## Bottom line

WeScan's exact result (3 cm accuracy from video without LiDAR, live on phone, at scale) depends on proprietary models trained on 235,355 laser-measured properties and, by their own footnote, has not been demonstrated on non-LiDAR phones. Recreating that accuracy in one night with public weights is not possible. What we did reproduce locally is the **speed feel**: 2.33 s on-device fast textured 3D cutout from a capture, plus the accurate Mac photogrammetry path when quality matters. Use both honestly in the defence.


## Multi-view on-device fast path — benchmark (local, verified)

Built after the first single-photo approximation failed the power/accuracy review:

- `tools/multiview_cli.swift` (macOS harness, same algorithm as `ios/PhantomScan3D/MultiViewRecon.swift`):
  real camera poses + intrinsics from Apple `PhotogrammetrySession.Request.poses` (extracted for all 36 Rock36 photos), per-frame Depth Anything V2 Small CoreML depth, Vision foreground mask, back-projection, 4 mm voxel fusion.
- `ios/PhantomScan3D/ARCaptureController.swift`: capture is now ARKit VIO; every photo saves its camera transform + intrinsics to `poses.json` alongside `images/`. After capture the Scan tab shows **MULTI-VIEW 3D · ON DEVICE · UNDER 10 s** (9 evenly spaced frames, step 10), plus the single-photo FAST 3D and Mac HQ options.
- `ios/PhantomScan3D/MultiViewRecon.swift`: runs the same fusion on-device with CoreML + Vision, saves `<session>_mv.scn` coloured voxel-point mesh to `Models`.

### Measured results (Rock36, reference = `rock_medium.usdz`, 36-photo medium)

| Frames | Runtime Mac CLI | Points | BBox sorted (m) | Raw Chamfer | Normalised Chamfer | Outliers >5% diag |
|---:|---:|---:|---|---:|---:|---:|
| 9 | 2.32 s | 8,510 | 0.234 × 0.174 × 0.167 | 1.45 cm | 3.73% diag | 40.3% |
| 12 | 2.91 s | 10,993 | 0.234 × 0.188 × 0.173 | 1.48 cm | 3.67% diag | 39.5% |
| 24 | 5.75 s | 19,123 | 0.234 × 0.212 × 0.194 | 1.64 cm | 3.84% diag | 41.2% |
| 36 | 8.51 s | 24,496 | 0.234 × 0.212 × 0.194 | 1.56 cm | 3.77% diag | 41.4% |

Reference bbox sorted 0.220 × 0.133 × 0.084 m. Apple photogrammetry baseline: 0.60% diag Chamfer at 80.7 s (24 photos).

- **Speed**: Mac native CLI fuses **36 frames in 8.51 s** (under 10 s); 9 frames in 2.32 s.
- **Simulator on-device path** (iPhone 18 Pro Simulator on Mac, CoreML + Vision-fallback + SceneKit point mesh): 9 frames = **9.18 s**, output `testsession_mv.scn` 186 KB; rendered in the in-app 3D viewer as a coloured point cloud.
- **Accuracy**: raw Chamfer to the Apple reference is **~1.5 cm**; normalised shape error **3.7–3.8% of bbox diagonal** (vs 0.60% for Apple's 80 s photogrammetry). The cloud is inflated (bbox thicker than reference) and includes ~40% outlier voxels beyond 5% diagonal, mainly background fringe from per-frame depth scale. This is approximate multi-view geometry, not 3 mm metrology.
- **Second object**: Dice32 (32 CC-BY photos, poses extracted the same way) fused 9 frames in 0.99 s, raw cloud, normalised Chamfer 6.67% diag against the dice medium reference.
- **What this means vs weScan**: speed target met locally (under 10 s on-device fusion; 2.3 s for 9 frames native); accuracy is order 1.5 cm raw on a best-case textured rock vs WeScan's claimed 3 cm room accuracy (not verified by us), but our clouds are inflated/outlier-heavy and have not been measured in rooms or against laser tape. Do not claim 3 cm equivalence.
