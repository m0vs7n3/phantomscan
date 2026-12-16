# Final submission email draft

**To:** i.atadjanov@centralasian.uz  
**Subject:** CV Final Exam – CS1-23 – 230782 – Murod Olimjonov

---

Dear Professor Atadjanov,

Please find my Computer Vision final project submission below.

**Project:** PhantomScan 3D — Turning a Non-LiDAR iPhone into a 3D Object Scanner with Guided Photo Capture, Desktop Photogrammetry and Interactive Viewers

**GitHub repository:** https://github.com/m0vs7n3/phantomscan

**Attached / linked materials**
1. Research paper (PDF): `PhantomScan_Paper_230782.pdf`
2. A1 portrait poster (single-page PDF): `PhantomScan_Poster_A1_230782.pdf`
3. Demo: `PhantomScan_Demo.mp4` (or the backup viewer recording `PhantomScan_Demo_Backup.mp4`; also in the repository under `out/`)

**What I personally did (sole author):** I framed the research question and audited the related tools (Apple Object Capture, weScan, Rashid 2026, LingBot-Map, VGGT, COLMAP and the Gaussian-splatting stack). I built the PhantomScan 3D iOS app in SwiftUI: AVFoundation guided photo capture for objects (36 photos) and rooms (48 photos), and a SceneKit/Quick Look 3D viewer for USDZ models. I wrote the macOS `phantommesh` CLI around RealityKit's PhotogrammetrySession, the Blender USDZ→GLB and metric-rescale pipeline, the browser model-viewer page, the Blender/numpy evaluation (6,000-point surface Chamfer and extent error), and all figures, the paper and poster. I ran five reconstructions on Apple's public real Rock36 photo set: 24 photos come within 0.60% of the 36-photo reference's bounding-box diagonal, 12 photos leave a 1.29% gap, full detail doubles triangles for 0.59% geometric difference, and depth-free JPEG preserves shape but is 1.944× off in scale until one measured length (0.220 m) restores metric extents to within 1 mm. AI coding/editing assistance was used and is disclosed in the paper and poster; I checked all sources, numbers and code paths against the repository and cited pages.

**Scope note:** The earlier midterm endoscope/LingBot-Map idea and an intermediate 2D floor-plan prototype were replaced by this full 3D object pipeline. Reconstruction runs on the Mac because Apple's on-device Object Capture requires LiDAR, which my iPhone 17 lacks; the phone captures the photos and displays the reconstructed 3D models. The quantitative study uses the public Rock36 real photo set; my phone-captured object pilot is kept separate and never mixed into those numbers.

Thank you for the course and the feedback during the semester.

Best regards,  
Murod Olimjonov  
ID 230782 · CS1-23  
Computer Vision 4-COV-10-413
