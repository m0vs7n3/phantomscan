# PhantomScan 3D · defence Q&A

Rule: name the data before the number. Rock36 = 36 real HEIC photos from Apple's Object Capture sample set (iPhone 12 Pro Max, 3 elevations × 12, embedded depth). Phone-captured object results are reported separately when available.

## A. Research question and gap

**1. What is the project in one sentence?**
PhantomScan 3D turns a non-LiDAR iPhone into a 3D object scanner: the phone captures a guided photo orbit, a Mac tool built on Apple Object Capture reconstructs a textured USDZ/GLB mesh, and the result is viewed in 3D in the browser and on the phone.

**2. What is the research question?**
For a textured tabletop object, can a non-LiDAR iPhone photo workflow reconstruct a usable textured 3D model, and how do the number of photos, the detail setting and the loss of depth affect geometric fidelity, completeness and cost?

**3. What is the hypothesis?**
More overlapping photos improve fidelity with diminishing returns: 24 photos (two elevation passes) approach the 36-photo reference within about 1% of bounding-box diagonal Chamfer, while 12 photos (one pass) leave a larger gap and rougher geometry. Full detail doubles triangles for little geometric gain. Depth-free JPEG preserves shape but loses absolute scale by a constant factor, recoverable from one measured length.

**4. What is the gap? Why not just use weScan/Polycam?**
Commercial apps and Apple's on-device Object Capture depend on LiDAR-capable Pro devices for their best or only on-device path. weScan's 3.0 cm "video, no LiDAR depth" claim was tested with camera tracking from LiDAR iPhones by its own footnote; non-LiDAR phones were untested. Apple's docs say Object Capture capture/reconstruction on iOS requires a LiDAR scanner; Mac reconstruction works from photos. We build and evaluate the non-LiDAR phone-to-Mac-to-phone route with a reproducible pipeline and an ablation.

**5. Why is this category D?**
Input is RGB photos, output is metric-scaled 3D triangle geometry and textures, and evaluation is 3D shape distance (Chamfer), extent proportions, triangle/texture budget and runtime. The app is the instrument.

**6. What is the contribution?**
(1) PhantomScan 3D iOS app: guided automatic photo capture for objects (36) and rooms (48), plus an inline SceneKit 3D model viewer. (2) `phantommesh`, a macOS CLI around RealityKit PhotogrammetrySession, and a USDZ→GLB + metric-rescale pipeline. (3) A real-photo ablation on Rock36 quantifying 12/24/36-photo and medium/full trade-offs. (4) A depth-free JPEG test showing a 1.94× scale error and its one-measurement fix.

**7. What changed from the midterm/earlier floor-plan attempt?**
Earlier work only produced a 2D floor plan from ARKit planes, which did not satisfy the 3D object requirement. The endoscope track and LingBot-Map runtime were also dropped (no endoscope; GPU-only). PhantomScan 3D replaces that with a full textured 3D object pipeline.

## B. Capture and pipeline

**8. Walk me through the pipeline.**
Scan tab (AVFoundation) → 36 JPEGs (object) or 48 (room) in `Documents/captures3d/<session>/images` + `capture.json` → `devicectl` pull → `bin/phantommesh` (Apple Object Capture) → `out/models/<name>.usdz` → Blender `usdz_to_glb.py` → `web/models/<name>.glb` → browser `model-viewer` and phone SceneKit viewer / AR Quick Look.

**9. How does the phone capture work?**
AVCaptureSession with the rear wide camera and AVCapturePhotoOutput. A Timer fires every 0.68 s (object) or 0.85 s (room); each capture is a high-quality JPEG. `awaitingPhoto` prevents overlapping captures. At 36/48 photos it stops and writes `capture.json`. The ring shows progress.

**10. Why 36 photos at 0.68 s?**
One full orbit is 24.5 s at a slow walking pace; 36 photos gives roughly 10° between views with a 64 mm-equivalent lens, so neighbouring frames overlap strongly. Apple's own sample uses 36 photos in 3 elevation passes of 12. Our ablation shows 24 is the efficiency sweet spot.

**11. Can you capture more than 36?**
Run another capture session tilted slightly up or down, or modify `CaptureMode.target`/`interval`. Separate sessions are stored independently; reconstruction currently uses one session folder at a time.

**12. Why does reconstruction run on a Mac?**
Apple's on-device iOS Object Capture requires a LiDAR scanner; the iPhone 17 has none. RealityKit's `PhotogrammetrySession` on macOS reconstructs from ordinary images. The phone still does capture and 3D viewing, and no proprietary cloud is used.

**13. What exactly does `phantommesh` do?**
It wraps `PhotogrammetrySession(input: imagesFolder)`, requests `.modelFile(url, detail: ...)` with `.unordered` sample ordering and normal feature sensitivity, prints progress, and waits for `.processingComplete`. Default detail is medium; full/preview/reduced/raw are accepted.

**14. What does `usdz_to_glb.py` do?**
Blender headless imports the USDZ, optionally uniformly rescales the scene so its longest bounding-box dimension equals a supplied measurement in metres, and exports GLB for the web viewer. For the depth-free JPEG model, passing 0.220 m changed the box from 0.428 × 0.258 × 0.163 to 0.220 × 0.133 × 0.084 m.

**15. How do you view the result in 3D?**
Browser: `web/viewer.html` with model-viewer 4.1 — drag orbit, scroll zoom, shift-drag pan, auto-rotate, wireframe, model buttons and local file import. Phone: Models tab lists `Documents/models/*.usdz`; tapping opens a SceneKit viewer with orbit camera, pinch zoom, auto-rotate and wireframe, plus AR Quick Look. Models are pushed back with `devicectl`.

**16. Does the phone viewer work?**
Yes. It was compiled for the simulator and test-rendered there (SceneKit loading `rock_medium.usdz` from `Documents/models`); the same USDZ files were pushed to `svin`. The app is installed on `svin` as PhantomScan 3D (bundle `com.cvfinals.stream3dcapture`, spare already-registered App ID because the free team hit its 10-ID limit).

## C. Data, metrics and results

**17. What is Rock36?**
Apple's Object Capture sample photo set: 36 HEIC images of a rock, taken with an iPhone 12 Pro Max, 12 photos per elevation pass (A, B, C), with embedded depth metadata. It is public sample data for Object Capture; mirrored in `sunyazhou13/RealityKitDemo`. We use it for real-photo evaluation with attribution.

**18. Why is the HEIC bbox metric? Does depth matter?**
`exiftool` shows the HEICs contain "Depth Data Version" and an auxiliary depth image. Object Capture uses embedded depth for scale, so the HEIC reconstruction is in metres (~0.220 × 0.133 × 0.085 m rock). The phone app captures JPEGs with no depth, so its raw reconstruction has arbitrary scale.

**19. What is Chamfer distance here and why % of diagonal?**
We sample 6,000 area-weighted surface points per mesh, centre each shape and divide by its bounding-box diagonal, then compute symmetric mean nearest-neighbour distance. Reporting as % of diagonal makes shapes of arbitrary scale comparable. Zero means identical sampled surface to the 36-photo medium reference.

**20. What is extent error?**
Mean absolute difference of the sorted, diagonal-normalised bounding-box extents vs the reference, in percent. It captures gross shape proportions, not surface detail. 0.13–0.16% means proportions are very stable.

**21. Main numbers?**
Medium detail, 50k triangles: 12 photos = 71.0 s, 29.1 MB USDZ, 1.29% Chamfer, 0.15% extent error. 24 photos = 80.7 s, 31.5 MB, 0.60%, 0.13%. 36 photos = reference, 92.1 s, 31.4 MB. Full detail 36 = 72.8 MB, 100k triangles, 0.59% Chamfer to medium, 0.16% extent error. JPEG 36 (no depth) = 83.1 s, 31.9 MB, 0.58% Chamfer, 0.15% extent error, but bbox 1.944× too large.

**22. Why did 12 photos still get only 1.29%?**
The rock is textured and each pass goes around all azimuths at one elevation. One pass captures most side surfaces; the error is concentrated in the underside/rim silhouette and roughness. It is a fair "good case" for 12 photos, not a claim that 12 always works. On a more complex or low-texture object we expect earlier failure.

**23. What is the failure case?**
The 12-photo model is the weakest visually: rougher underside/edges and 2.1× the Chamfer of 24 photos. Also any shiny, transparent, very thin or textureless object, or motion blur, breaks feature matching. And depth-free JPEG has no absolute scale — off by 1.94× before calibration.

**24. Is the benchmark fair across photo counts?**
Yes: same camera, same script, same detail (medium), same hardware, reference = 36-photo medium; 12/24 are strict subsets of the 36 photos. For full detail, triangle cap is 100k vs 50k, so it is a quality/cost comparison, not iso-triangle.

**25. Why is 36-photo full only 0.59% different from medium if it has twice the triangles?**
The extra triangles refine surface micro-geometry and the third texture map (normal/ambient detail); global shape is already converged at medium. That is why medium is the default; full is for close-up texture, not shape.

**26. Sample size / statistics?**
One object, five reconstructions (12, 24, 36 medium, 36 full, 36 JPEG). Descriptive single-case ablation; no significance claim. More objects and repeated captures are the next step, including the phone pilot.

**27. Runtime fairness?**
12/24/36 medium were timed sequentially on the same Mac (70.95 s, 80.73 s, 92.08 s); JPEG 83.10 s. Full-detail was run once but not timed precisely (~5 min), so it is marked n/m in timing claims. Medium is the default for demos.

**28. What does the depth-free test prove?**
Converting the 36 HEICs to JPEG 92 quality and reconstructing gives the same shape (0.58% Chamfer; 0.15% extent error) but a bounding box 1.944× larger. Scale is unobservable from images alone. With one measured longest dimension (0.220 m), the Blender rescale produced 0.220 × 0.133 × 0.084 m, matching the metric reference. So metric scale costs one ruler measurement on a non-LiDAR iPhone.

## D. Tools and positioning

**29. Why not LingBot-Map / VGGT / DUSt3R?**
LingBot-Map is a CUDA/FlashInfer streaming transformer (~20 FPS at 518×378 on GPU; Map 2.0 base weights 4.63 GB, CC BY-NC 4.0, GCR checkpoint not public). VGGT (CVPR 2025) and DUSt3R (CVPR 2024) are offline GPU models. None is a phone capture-to-viewer product today; they are future offline refinement or reconstruction references.

**30. Why not COLMAP?**
COLMAP is excellent offline SfM/MVS but needs a workstation, tuning, and has no built-in phone capture/viewer. Apple Object Capture is already installed with the OS, handles unordered photos, produces a textured mesh, and runs in ~1–2 min at medium on this Mac. COLMAP remains the open alternative for custom pipelines.

**31. Why not 3D Gaussian Splatting (Brush, gsplat, Nerfstudio)?**
3DGS is a rendering representation, not a capture system; training is offline and needs posed images (COLMAP/Nerfstudio). It excels at novel-view rendering, while our deliverable is a triangle mesh (USDZ/GLB) that opens in Quick Look, SceneKit, web viewers and CAD/3D-print tools. A Gauss-splat viewer (Brush/SuperSplat) is optional future eye-candy.

**32. What about ARKit room scanning / floor plan?**
ARKit without LiDAR gives only sparse planes; the earlier PhantomMap floor-plan prototype used those to draw a 2D plan. It is retired from this deliverable. Room mode here uses the same photogrammetry pipeline on 48 room photos to produce a textured 3D room mesh, subject to texture/lighting.

**33. Is the Apple API doing all the work?**
Apple provides the reconstruction engine, just as COLMAP or VGGT would. The project's work is the phone capture app, end-to-end automation, metric rescale from one measurement, interactive viewers on two platforms, and the quantitative ablation that answers when 24 photos are enough and why depth matters.

**34. Licences?**
Original code MIT. Apple frameworks used via SDK; Rock36 sample photos/models are Apple sample data used for academic evaluation with attribution. model-viewer Apache-2.0, Blender GPL (local tool), no weScan or leftover Gemini Neon code used.

## E. Demo and limitations

**35. Show the demo in 60 seconds.**
Browser viewer: drag-orbit the rock, scroll zoom, WIREFRAME, switch ROCK 24 / ROCK 12. Phone Models tab: tap rock_medium.usdz, drag-orbit, WIREFRAME, AR QUICK LOOK. If a morning phone scan exists, show that object and note the measured longest dimension.

**36. What if live demo fails?**
Play `out/PhantomScan_Demo_Backup.mp4` (screen recording of viewer and app render) and say "the model files are real; here is the recording made from the same outputs". On phone, if the app was deleted, use the browser viewer only.

**37. What is the biggest limitation?**
Quantitative evidence is one real object (Rock36), not a multi-object phone-captured benchmark; the Rock36 HEICs have depth, whereas the non-LiDAR app outputs JPEGs (scale needs one measurement); reconstruction is on a Mac, not on-device; shiny/transparent/textureless objects fail. The phone-captured object pilot is separate and reported when collected.

**38. Two-week next steps?**
Collect 10–15 phone-captured objects across textures/lighting with tape-measured longest dimensions; compare 18/24/36/48-photo protocols; add automatic scale via a known marker or ARKit VIO alignment; segment/background masking for cluttered tables; try 3DGS for rendering and compare with the mesh; explore VGGT/LingBot offline upper bounds.
