# PhantomScan 3D tool landscape (checked 17 Dec 2026)

The tool list circulating online mixes capture, offline reconstruction, Gaussian-splat training, meshing, viewers and aerial photogrammetry. None of them is a complete non-LiDAR phone-to-3D product by itself. This table separates what each does and what PhantomScan 3D uses.

| # | Tool | What it is | Live on non-LiDAR phone? | Licence / notes | Role in PhantomScan 3D |
|---|---|---|---|---|---|
| 01 | **Brush** (ArthurBrussee/brush) | Rust 3D Gaussian Splatting engine on WebGPU/Burn; trains from COLMAP/Nerfstudio data, views `.ply` splats on macOS/Windows/Linux, Android and browser (Chrome/Edge). | No. Trainer/viewer, not a capture or tracking stack; iOS not listed. | Apache-2.0 | Not used. Optional future 3DGS viewer; our meshes are real triangle meshes (USDZ/GLB). |
| 02 | **VGGT** (facebookresearch/vggt) | CVPR 2025 Best Paper. Feed-forward transformer predicting cameras, depth, point maps and tracks from views in seconds. | No. 1B-param PyTorch/CUDA. | Commercial-friendly code since Jul 2025; original checkpoint non-commercial; separate commercial checkpoint. | Related work / future offline refinement. |
| 03 | **COLMAP** | Standard SfM + MVS pipeline (CLI + GUI) from unordered images. | No. Offline batch optimisation; no built-in metric scale. | New BSD | Open alternative to Apple Object Capture; not used in the app. |
| 04 | **DUSt3R** (naver/dust3r) | CVPR 2024 pairwise point-map transformer for uncalibrated images + global alignment. | No. Offline GPU, no intrinsics needed. | CC BY-NC-SA 4.0 | Related work; not used. |
| 05 | **Nerfstudio** | Modular NeRF/3DGS training framework (`splatfacto`), data parsers, viewer. | No. GPU workstation. | Apache-2.0 | Not used. |
| 06 | **gsplat** (nerfstudio-project/gsplat) | Fast CUDA Gaussian rasteriser/library; lower VRAM than original 3DGS. | No. CUDA. | Apache-2.0 | Not used. |
| 07 | **SuGaR** (Anttwo/SuGaR) | CVPR 2024 surface-aligned 3DGS + Poisson mesh extraction + Blender add-on. | No. Offline CUDA training. | Custom research-oriented licence; check LICENSE. | Not used; shows splat-to-mesh conversion. |
| 08 | **2D Gaussian Splatting** (hbb1/2d-gaussian-splatting) | SIGGRAPH 2024 2D surfels + TSDF mesh extraction. | No. Offline CUDA. | Custom research-oriented licence; check LICENSE. | Not used. |
| 09 | **SuperSplat** (playcanvas/supersplat) | Browser 3DGS editor: crop, prune floaters, inspect, export `.ply`. | No. Desktop browser editor. | MIT | Not used; splat cleanup tool. |
| 10 | **Meshroom** (AliceVision) | Node-based photogrammetry GUI from images to textured mesh. | No. Offline workstation. | MPL-2.0 | Alternative offline photogrammetry. |
| 11 | **OpenDroneMap / ODM** | Headless aerial/drone photogrammetry CLI: point clouds, meshes, elevation maps. | No. Server/desktop batch. | AGPL-3.0 | Not used; aerial mapping. |
| + | **LingBot-Map** | ECCV 2026 Oral streaming transformer: anchor + pose window + trajectory memory; ~20 FPS at 518×378 on CUDA/FlashInfer; no explicit loop closure. Map 2.0 base weights 4.63 GB, BF16 CUDA, PyTorch 2.8+, GCR checkpoint not public. | No. GPU server. | Map 1.0 Apache-2.0; Map 2.0 code/weights CC BY-NC 4.0; third-party DINOv3/FAIR terms. | Related work; midterm backend retired from final phone workflow. |
| + | **MoGe-2** | NeurIPS 2025 monocular metric geometry model (metric point maps, normals, mask; original MoGe CVPR 2025). CoreML ports ~184–200 MB. | Yes as candidate add-on; not used in v2. | Model MIT (microsoft/MoGe); ports vary. | Closest non-LiDAR research (Rashid 2026) uses it; reports 9% frame-to-frame scale change. Future dense-depth prior. |
| + | **Apple Object Capture / PhotogrammetrySession** | RealityKit photogrammetry: folder of photos → textured USDZ; detail levels preview/reduced/medium/full/raw. On-device iOS capture/reconstruction requires LiDAR; macOS reconstruction works from photos. | Capture: no (iOS requires LiDAR). Reconstruction: macOS desktop. | Apple SDK framework; sample code Apple licence. | **Used**: `phantommesh` CLI calls PhotogrammetrySession on the Mac. |
| + | **AVFoundation + SceneKit + Quick Look** | Native camera capture; SceneKit interactive 3D viewer; AR Quick Look USDZ viewer. | Yes, built in. | Apple SDK. | **Used**: Scan tab capture, Models tab 3D viewer. |
| + | **model-viewer 4.1** | Google WebGL `<model-viewer>` custom element for GLB/glTF, camera controls, auto-rotate, wireframe, environment lighting. | Browser (desktop/mobile). | Apache-2.0 | **Used**: `web/viewer.html` interactive browser viewer. |
| + | **Blender 5.3** (headless) | 3D DCC; Python API used here for USDZ import → GLB export + optional metric rescale, and render/sample evaluation. | No (Mac tool). | GPL (tool not distributed with app). | **Used**: `usdz_to_glb.py`, `eval_models.py`. |
| + | **weScan** (wescan.io) | Commercial iOS scanner; accuracy page: 1.5 cm median LiDAR difference; 3.0 cm median "Video, no LiDAR depth" over 1,000 floors/2,757 readings. | Partial: footnote 03 says video model tested with camera tracking from LiDAR iPhones; non-LiDAR phones not tested. App Store: non-LiDAR records rear camera, floor plan only. | Proprietary. | Motivation/comparison only; no code, weights or assets used. |

## One-minute explanation

- **SfM/photogrammetry** (COLMAP, Meshroom, ODM, Apple Object Capture) recovers camera poses and dense geometry from overlapping images. Apple Object Capture is the engine PhantomScan uses on the Mac; on-device Apple capture/reconstruction needs LiDAR.
- **Feed-forward 3D** (VGGT, DUSt3R, LingBot-Map, MoGe-2) learns geometry priors; VGGT/DUSt3R/LingBot-Map are GPU-scale; MoGe-2 is phone-sized but scale drifts frame to frame.
- **3DGS** (Brush, gsplat, Nerfstudio, SuGaR, 2DGS, SuperSplat) is a rendering/radiance-field stack, not a metric 3D mesh scanner. Great eye-candy, different output from CAD/Quick Look/3D-print friendly meshes.
- **Our stack**: AVFoundation capture → RealityKit PhotogrammetrySession (Mac) → Blender USDZ→GLB → model-viewer + SceneKit viewer.

## Sources checked 17 Dec 2026

- Apple, *Meet Object Capture for iOS* (WWDC23, session 10191): capture/reconstruction on iOS requires iPhone 12 Pro / iPad Pro 2021 or later (LiDAR); Mac reconstruction uses the photos (and embedded depth when present).
- Apple, *PhotogrammetrySession* and *Creating a photogrammetry command-line app* documentation; Apple sample dataset `Rock36Images.zip` (mirrored at sunyazhou13/RealityKitDemo).
- weScan accuracy page https://wescan.io/en/accuracy footnote 03; App Store listing `id6815158911`.
- Rashid, *Shared Mobile AR Without Depth Sensors from Monocular Point Maps*, arXiv:2611.18679 (2026).
- LingBot-Map arXiv:2604.14141, ECCV 2026; Robbyant/lingbot-map-v2 licence notes; VGGT/DUSt3R/COLMAP/Brush/SuGaR/2DGS/Nerfstudio/gsplat/SuperSplat/Meshroom/ODM repo READMEs; MoGe-2 arXiv:2507.02546 (NeurIPS 2025); model-viewer 4.1.0 (Apache-2.0).
