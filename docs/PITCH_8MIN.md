# PhantomScan 3D · 8-minute poster pitch + 7-minute questions

One-line thesis: **No LiDAR. The phone takes 36 overlapping photos; Apple Object Capture on the Mac turns them into a textured 3D mesh; the browser and the phone both let you orbit it. On a real 36-photo object set, 24 photos are already within 0.60% of the bounding-box diagonal of the 36-photo reference; 12 photos double that gap; depth-free JPEG preserves shape but loses absolute scale by 1.94×, fixed by one measured length.**

## Before you start

- Laptop: `out/PhantomScan_Poster_A1_230782.pdf` full screen; `web/viewer.html` open on `http://127.0.0.1:8138/viewer.html` (server: `python3 -m http.server 8138 -d web`) in a second tab; backup video `out/PhantomScan_Demo_Backup.mp4` paused.
- Phone `svin`: PhantomScan 3D open on **Models** tab with `rock_medium.usdz` visible (and your morning object if pushed). For live capture, use Scan tab.
- If the phone capture from the morning worked, put that object first: "this is my desk object, captured with the app this morning".
- Cheat sheet: `out/PhantomScan_Defence_CheatSheet.pdf`.

## Script

### 0:00–1:00 · Problem and question
"Phone 3D scanners usually need LiDAR, like weScan's LiDAR path or Apple's on-device Object Capture, which requires an iPhone Pro. On a non-LiDAR iPhone, ARKit gives tracking and planes but no dense depth. Our question: can a normal iPhone still be a 3D object scanner? We built PhantomScan 3D: the phone captures overlapping photos, the Mac reconstructs a textured USDZ mesh with Apple's photogrammetry, and the model is viewable in 3D in the browser and on the phone. We test how the number of photos and the loss of depth affect the result."

### 1:00–2:00 · Prior work and our difference
"Apple's Object Capture on macOS already turns photos into USDZ; on-device capture and reconstruction requires LiDAR. weScan advertises 3.0 cm for a video mode but its own footnote says that was tested with LiDAR camera tracking; non-LiDAR phones were untested. Rashid 2026 runs MoGe-2 depth on non-LiDAR iPhones but reports 9% frame-to-frame scale drift. Offline SfM like COLMAP, or VGGT and LingBot-Map on GPUs, are not a phone workflow. Our difference is an end-to-end phone-to-3D pipeline for a non-LiDAR phone, plus an ablation of the capture budget on real photos."

### 2:00–4:00 · Method (walk the pipeline figure)
"Step 1, capture: our app uses AVFoundation to take 36 JPEGs every 0.68 seconds while you orbit an object, or 48 photos every 0.85 seconds while you walk a room. Step 2, reconstruct: `phantommesh`, our Swift CLI on RealityKit's PhotogrammetrySession, runs Apple Object Capture on the Mac and produces a textured USDZ. Step 3, convert: headless Blender turns USDZ into GLB for the web; an optional measured longest dimension rescales the scene to metres because non-LiDAR JPEGs carry no depth. Step 4, view: model-viewer in the browser gives orbit, zoom and wireframe; the app's Models tab uses SceneKit for the same model on the phone, plus AR Quick Look. Everything is local."

### 4:00–6:00 · Results and failure (point to table and ablation image)
"We evaluate on Apple's real Rock36 set: 36 HEIC photos of a rock, an iPhone 12 Pro Max, three elevation passes of 12 photos, with embedded depth. All four models are 50k triangles at medium detail. 12 photos reconstruct in 71 seconds and differ from the 36-photo reference by 1.29% of the bounding-box diagonal in symmetric Chamfer distance; 24 photos drop that to 0.60% in 81 seconds; 36 photos are the reference in 92 seconds. Full detail doubles to 100k triangles and 72.8 MB but differs geometrically by only 0.59%. The failure case is 12 photos: only one elevation, a rougher underside and the doubled Chamfer gap. Then the depth test: converting all 36 HEICs to JPEG, like our non-LiDAR phone, gives 0.58% Chamfer — same shape — but its bounding box is 0.428 m instead of 0.220 m, 1.94× too large. Supplying one measured length of 0.220 m rescales it to 0.220 × 0.133 × 0.084 m, matching the metric reference 0.220 × 0.133 × 0.085."

### 6:00–7:30 · Demo (live)
"Here is the viewer." [Switch to browser viewer; drag-orbit the rock, click WIREFRAME, switch ROCK 24 / ROCK 12, then phone Models tab → rock_medium → drag, wireframe.] If a morning phone object exists, open that instead. If browser or phone fails, play the backup video and narrate the same clicks. Keep the live part under 80 seconds.

### 7:30–8:00 · Limitations and close
"Limits: one real object set in the quantitative table; the sample HEICs contain depth, while our phone captures JPEGs without depth, so absolute scale needs one measured length; transparent, shiny and textureless objects fail; the Mac does the heavy reconstruction, so this is not yet on-phone reconstruction. The takeaway: a non-LiDAR iPhone plus a disciplined photo orbit is a usable 3D object scanner, 24 photos is the sweet spot for geometry, and metric scale costs one ruler measurement."

## Seven-minute questions — quick routing

- Research / gap / hypothesis → Q1–Q7.
- Capture protocol / pipeline → Q8–Q15.
- Metrics / results / scale → Q16–Q24.
- Tools / licences / why not X → Q25–Q31.
- Demo / limitations / future → Q32–Q36.

### Five answers to memorise
1. **"Is it really 3D?"** "Yes: textured triangle meshes in USDZ/GLB; 50k triangles at medium, 100k at full; visible in the browser, SceneKit and AR Quick Look."
2. **"Why Mac and not on the phone?"** "Apple's on-device Object Capture capture/reconstruction requires LiDAR, which the iPhone 17 lacks. Photogrammetry on the Mac works from ordinary photos; the phone captures and views the 3D result."
3. **"What does 24 vs 36 photos buy?"** "24 photos are within 0.60% of diagonal Chamfer and 0.13% extent error, at 80.7 s vs 92.1 s. 12 photos are 1.29% and visually rougher. Diminishing returns after 24."
4. **"Is it metric?"** "The HEIC reference is metric because it has depth. Our JPEG capture has arbitrary scale: 1.94× too large in the test. One measured longest dimension fixes it; scaled bbox matched within 1 mm."
5. **"What is yours vs Apple's API?"** "Apple provides the photogrammetry engine. I built the iPhone capture app, the CLI wrapper, USDZ→GLB + metric rescale pipeline, the viewer, the evaluation and the ablation study."
