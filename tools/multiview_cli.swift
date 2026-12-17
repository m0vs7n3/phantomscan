// PhantomScan multi-view fusion CLI (macOS test harness for the on-device algorithm).
// Usage: multiview_cli <images-dir> <poses.json> <model.mlmodelc> <out.ply> [step=4] [maxFrames=0]
// Fuses Depth Anything V2 (CoreML) depth maps with camera poses + intrinsics into a coloured point cloud.
import Foundation
import CoreML
import CoreVideo
import CoreGraphics
import ImageIO
import Vision

struct PoseRec: Decodable {
    let index: Int
    let file: String
    let translation: [Float]
    let quat: [Float]
    let intrinsics: [[Float]]
}

let args = CommandLine.arguments
guard args.count >= 5 else { print("usage: multiview_cli <images-dir> <poses.json> <model.mlmodelc> <out.ply> [step=4] [maxFrames=0]"); exit(1) }
let imagesDir = URL(fileURLWithPath: args[1])
let posesURL = URL(fileURLWithPath: args[2])
let modelURL = URL(fileURLWithPath: args[3])
let outURL = URL(fileURLWithPath: args[4])
let step = args.count > 5 ? max(1, Int(args[5]) ?? 4) : 4
let maxFrames = args.count > 6 ? (Int(args[6]) ?? 0) : 0

let poses = try JSONDecoder().decode([PoseRec].self, from: Data(contentsOf: posesURL))
let cfg = MLModelConfiguration(); cfg.computeUnits = .all
let model = try MLModel(contentsOf: modelURL, configuration: cfg)

let mw = 518, mh = 392
func quatToMat(_ q: [Float]) -> simd_float3x3 {
    let w = q[0], x = q[1], y = q[2], z = q[3]
    return simd_float3x3(columns: (
        SIMD3<Float>(1 - 2*(y*y + z*z), 2*(x*y + z*w), 2*(x*z - y*w)),
        SIMD3<Float>(2*(x*y - z*w), 1 - 2*(x*x + z*z), 2*(y*z + x*w)),
        SIMD3<Float>(2*(x*z + y*w), 2*(y*z - x*w), 1 - 2*(x*x + y*y))
    ))
}

struct Raster {
    let depth: [Float]          // mw x mh, larger = closer (Depth Anything relative inverse depth)
    let mask: [Float]?          // mw x mh, 1=object
    let rgb: [UInt8]            // mw x mh x 4 (RGBA)
    let srcW: Int, srcH: Int, fx: Float, fy: Float, cx: Float, cy: Float
    let cropScale: Float, cropOffX: Float, cropOffY: Float
}

func loadCG(_ url: URL) -> CGImage? {
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(src, 0, nil)
}

func aspectFillRect(srcW: Int, srcH: Int, dstW: Int, dstH: Int) -> (scale: CGFloat, offX: CGFloat, offY: CGFloat) {
    let dw = CGFloat(dstW), dh = CGFloat(dstH)
    let sw = CGFloat(srcW), sh = CGFloat(srcH)
    let scale = max(dw / sw, dh / sh)
    return (scale, (dw - sw * scale) / 2, (dh - sh * scale) / 2)
}

func runVisionMask(_ cg: CGImage, w: Int, h: Int) -> (mask: [Float], srcW: Int, srcH: Int)? {
    guard #available(macOS 14.0, *) else { return nil }
    let handler = VNImageRequestHandler(cgImage: cg, options: [:])
    let req = VNGenerateForegroundInstanceMaskRequest()
    do {
        try handler.perform([req])
        guard let obs = req.results?.first else { return nil }
        let buf = try obs.generateScaledMaskForImage(forInstances: obs.allInstances, from: handler)
        CVPixelBufferLockBaseAddress(buf, .readOnly); defer { CVPixelBufferUnlockBaseAddress(buf, .readOnly) }
        let bw = CVPixelBufferGetWidth(buf), bh = CVPixelBufferGetHeight(buf)
        let row = CVPixelBufferGetBytesPerRow(buf)
        guard let raw = CVPixelBufferGetBaseAddress(buf) else { return nil }
        let fmt = CVPixelBufferGetPixelFormatType(buf)
        var out = [Float](repeating: 0, count: w * h)
        for y in 0..<h {
            let sy = min(bh - 1, max(0, Int((Double(y) + 0.5) / Double(h) * Double(bh))))
            for x in 0..<w {
                let sx = min(bw - 1, max(0, Int((Double(x) + 0.5) / Double(w) * Double(bw))))
                let v: Float
                if fmt == kCVPixelFormatType_OneComponent32Float { v = raw.assumingMemoryBound(to: Float32.self)[sy * (row/4) + sx] }
                else if fmt == kCVPixelFormatType_OneComponent16Half { v = Float(raw.assumingMemoryBound(to: Float16.self)[sy * (row/2) + sx]) }
                else if fmt == kCVPixelFormatType_OneComponent8 { v = Float(raw.assumingMemoryBound(to: UInt8.self)[sy * row + sx]) / 255.0 }
                else { return nil }
                out[y * w + x] = v
            }
        }
        return (out, bw, bh)
    } catch { return nil }
}

func processFrame(_ cg: CGImage) -> Raster? {
    let w = mw, h = mh
    let sw = cg.width, sh = cg.height
    var pb: CVPixelBuffer?
    let attrs: [CFString: Any] = [kCVPixelBufferIOSurfacePropertiesKey: [:]]
    guard CVPixelBufferCreate(kCFAllocatorDefault, w, h, kCVPixelFormatType_32BGRA, attrs as CFDictionary, &pb) == kCVReturnSuccess, let pb else { return nil }
    CVPixelBufferLockBaseAddress(pb, []); defer { CVPixelBufferUnlockBaseAddress(pb, []) }
    guard let base = CVPixelBufferGetBaseAddress(pb) else { return nil }
    let bpr = CVPixelBufferGetBytesPerRow(pb)
    guard let ctx = CGContext(data: base, width: w, height: h, bitsPerComponent: 8, bytesPerRow: bpr, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
    let af = aspectFillRect(srcW: sw, srcH: sh, dstW: w, dstH: h)
    ctx.interpolationQuality = .high
    ctx.draw(cg, in: CGRect(x: af.offX, y: af.offY, width: CGFloat(sw) * af.scale, height: CGFloat(sh) * af.scale))

    guard let out = try? model.prediction(from: MLDictionaryFeatureProvider(dictionary: ["image": MLFeatureValue(pixelBuffer: pb)])),
          let feat = out.featureValue(for: "depth"), let db = feat.imageBufferValue else { return nil }
    CVPixelBufferLockBaseAddress(db, .readOnly); defer { CVPixelBufferUnlockBaseAddress(db, .readOnly) }
    guard let raw = CVPixelBufferGetBaseAddress(db) else { return nil }
    let dw = CVPixelBufferGetWidth(db), dh = CVPixelBufferGetHeight(db)
    let row = CVPixelBufferGetBytesPerRow(db)
    let fmt = CVPixelBufferGetPixelFormatType(db)
    var depth = [Float](repeating: 0, count: w * h)
    for y in 0..<h {
        let py = min(dh - 1, Int((Double(y) + 0.5) / Double(h) * Double(dh)))
        for x in 0..<w {
            let px = min(dw - 1, Int((Double(x) + 0.5) / Double(w) * Double(dw)))
            let v: Float
            if fmt == kCVPixelFormatType_OneComponent16Half { v = Float(raw.assumingMemoryBound(to: Float16.self)[py * (row/2) + px]) }
            else if fmt == kCVPixelFormatType_OneComponent32Float { v = raw.assumingMemoryBound(to: Float32.self)[py * (row/4) + px] }
            else if fmt == kCVPixelFormatType_OneComponent8 { v = Float(raw.assumingMemoryBound(to: UInt8.self)[py * row + px]) / 255.0 }
            else { return nil }
            depth[y * w + x] = v
        }
    }

    // colour buffer at depth grid
    var rgb = [UInt8](repeating: 0, count: w * h * 4)
    if let cctx = CGContext(data: &rgb, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
        cctx.interpolationQuality = .medium
        cctx.draw(cg, in: CGRect(x: af.offX, y: af.offY, width: CGFloat(sw) * af.scale, height: CGFloat(sh) * af.scale))
    }

    // Vision mask already sampled at depth-grid resolution (w x h)
    var maskOut: [Float]? = nil
    if let vm = runVisionMask(cg, w: w, h: h) {
        let any = vm.mask.reduce(0) { $0 + ($1 > 0.35 ? 1 : 0) }
        if any > w * h / 50 { maskOut = vm.mask }
    }
    if maskOut == nil {
        // simple colour flood fill fallback using background corners of rgb buffer
        var cr: Float = 0, cg2: Float = 0, cb: Float = 0, n: Float = 0
        for yy in [0, 1, h-2, h-1] { for xx in [0, 1, w-2, w-1] {
            let o = (yy * w + xx) * 4; cr += Float(rgb[o]) / 255; cg2 += Float(rgb[o+1]) / 255; cb += Float(rgb[o+2]) / 255; n += 1
        }}
        cr /= n; cg2 /= n; cb /= n
        let th: Float = 0.60
        func isBg(_ i: Int) -> Bool { let o = i*4; return abs(Float(rgb[o])/255 - cr) + abs(Float(rgb[o+1])/255 - cg2) + abs(Float(rgb[o+2])/255 - cb) < th }
        var vis = [Bool](repeating: false, count: w * h); var q = [Int]()
        for x in 0..<w { for y in [0, h-1] { let i = y*w+x; if !vis[i] && isBg(i) { vis[i] = true; q.append(i) } } }
        for y in 0..<h { for x in [0, w-1] { let i = y*w+x; if !vis[i] && isBg(i) { vis[i] = true; q.append(i) } } }
        var head = 0
        while head < q.count {
            let i = q[head]; head += 1; let x = i % w, y = i / w
            if x > 0 { let j = i-1; if !vis[j] && isBg(j) { vis[j] = true; q.append(j) } }
            if x < w-1 { let j = i+1; if !vis[j] && isBg(j) { vis[j] = true; q.append(j) } }
            if y > 0 { let j = i-w; if !vis[j] && isBg(j) { vis[j] = true; q.append(j) } }
            if y < h-1 { let j = i+w; if !vis[j] && isBg(j) { vis[j] = true; q.append(j) } }
        }
        maskOut = (0..<(w*h)).map { vis[$0] ? 0.0 : 1.0 }
    }
    _ = sw
    return Raster(depth: depth, mask: maskOut, rgb: rgb, srcW: sw, srcH: sh, fx: 0, fy: 0, cx: 0, cy: 0, cropScale: 0, cropOffX: 0, cropOffY: 0)
}

// Fuse
let t0 = Date()
var posesToUse = poses
if maxFrames > 0 { posesToUse = Array(poses.prefix(maxFrames)) }
let voxelSize: Float = 0.004  // 4 mm
struct VKey: Hashable { let x: Int32; let y: Int32; let z: Int32 }
var voxels: [VKey: (p: SIMD3<Float>, c: SIMD3<Float>, n: Float)] = [:]

for (fi, pose) in posesToUse.enumerated() {
    let url = imagesDir.appendingPathComponent(pose.file)
    guard let cg = loadCG(url) else { continue }
    guard let r = processFrame(cg) else { continue }
    let w = mw, h = mh
    let sw = CGFloat(r.srcW), sh = CGFloat(r.srcH)
    let af = aspectFillRect(srcW: r.srcW, srcH: r.srcH, dstW: w, dstH: h)
    // object depth stats
    var vals: [Float] = []
    for i in 0..<(w*h) { if let m = r.mask, m[i] > 0.35 { vals.append(r.depth[i]) } }
    if vals.isEmpty { vals = r.depth.filter { $0.isFinite } }
    vals.sort()
    guard !vals.isEmpty else { continue }
    let lo = vals[Int(Double(vals.count) * 0.05)]
    let hi = vals[Int(Double(vals.count) * 0.95)]
    let range = max(Float(1e-6), hi - lo)
    let R = quatToMat(pose.quat)
    let t = SIMD3<Float>(pose.translation[0], pose.translation[1], pose.translation[2])
    let camDist = max(0.05, simd_length(t))
    // intrinsics matrix from JSON is column-major columns: col0=(fx,0,0), col1=(0,fy,0), col2=(cx,cy,1)
    let intr = pose.intrinsics
    let fx: Float = intr.count > 0 ? intr[0][0] : 3000
    let fy: Float = intr.count > 1 ? intr[1][1] : 3000
    let cx: Float = intr.count > 2 ? intr[2][0] : Float(r.srcW) / 2
    let cy: Float = intr.count > 2 ? intr[2][1] : Float(r.srcH) / 2

    for y in stride(from: 0, to: h, by: step) {
        for x in stride(from: 0, to: w, by: step) {
            let i = y * w + x
            if let m = r.mask, m[i] <= 0.35 { continue }
            let d = r.depth[i]
            guard d.isFinite else { continue }
            let tN = min(1, max(0, (d - lo) / range))   // larger = closer
            let z = camDist * (1.06 - 0.12 * tN)        // relative depth around camera distance
            // map depth pixel to source pixel
            let u = (CGFloat(x) + 0.5) / CGFloat(w) * CGFloat(w)
            let v = (CGFloat(y) + 0.5) / CGFloat(h) * CGFloat(h)
            let sx = (u - af.offX) / af.scale
            let sy = (v - af.offY) / af.scale
            let px = (Float(sx) - cx) / fx * z
            let py = (Float(sy) - cy) / fy * z
            let pLocal = SIMD3<Float>(px, py, -z)
            let P = R * pLocal + t
            let key = VKey(x: Int32(floor(P.x / voxelSize)), y: Int32(floor(P.y / voxelSize)), z: Int32(floor(P.z / voxelSize)))
            let o = (min(h-1, y) * w + min(w-1, x)) * 4
            let col = SIMD3<Float>(Float(r.rgb[o]) / 255, Float(r.rgb[o+1]) / 255, Float(r.rgb[o+2]) / 255)
            if var ex = voxels[key] {
                ex.p = ex.p + P; ex.c = ex.c + col; ex.n += 1
                voxels[key] = ex
            } else {
                voxels[key] = (P, col, 1)
            }
        }
    }
    _ = fi
}
let elapsed = Date().timeIntervalSince(t0)
print(String(format: "FUSED frames=%d voxels=%d elapsed=%.2fs step=%d", posesToUse.count, voxels.count, elapsed, step))

// write PLY with vertex colors
var out = "ply\nformat ascii 1.0\nelement vertex \(voxels.count)\nproperty float x\nproperty float y\nproperty float z\nproperty uchar red\nproperty uchar green\nproperty uchar blue\nend_header\n"
for (_, v) in voxels {
    let p = v.p / v.n
    let c = v.c / v.n
    out += String(format: "%.5f %.5f %.5f %d %d %d\n", p.x, p.y, p.z, Int(min(255, max(0, c.x * 255))), Int(min(255, max(0, c.y * 255))), Int(min(255, max(0, c.z * 255))))
}
try out.write(to: outURL, atomically: true, encoding: .utf8)
print("WROTE", outURL.path)
