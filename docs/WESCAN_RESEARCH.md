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
