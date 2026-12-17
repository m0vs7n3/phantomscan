# Multi-view on-device fast path · benchmark

Reference: `out/models/rock_medium.usdz` (Apple Object Capture, 36 photos, medium).
Poses: real camera poses + intrinsics from `PhotogrammetrySession.Request.poses`.
Per-frame depth: Depth Anything V2 Small CoreML; mask: Vision foreground; 4 mm voxel fusion.

| Frames | Runtime Mac CLI (s) | Points | BBox sorted (m) | Raw Chamfer (cm) | Normalised Chamfer (% diag) | Points >5% diag from ref |
|---:|---:|---:|---|---:|---:|---:|
| 9 | 2.32 | 8510 | [0.234, 0.174, 0.167] | 1.45 | 3.73 | 40.3% |
| 12 | 2.91 | 10993 | [0.234, 0.188, 0.173] | 1.48 | 3.67 | 39.5% |
| 24 | 5.75 | 19123 | [0.234, 0.212, 0.194] | 1.64 | 3.84 | 41.2% |
| 36 | 8.51 | 24496 | [0.234, 0.212, 0.194] | 1.56 | 3.77 | 41.4% |

Reference bbox sorted: [0.22, 0.133, 0.084] m.

Apple photogrammetry (24 photos, medium): 0.60% diag Chamfer in 80.7 s; 36 photos medium: 92.1 s.
Simulator (iPhone 18 Pro, Mac-hosted) 9-frame on-device fusion: **9.18 s**.
Mac native CLI 9-frame fusion: **2.32 s**. 36-frame fusion: 8.51 s (under 10 s on Mac).
