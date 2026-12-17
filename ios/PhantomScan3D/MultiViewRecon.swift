import Foundation
import CoreML
import CoreVideo
import CoreGraphics
import ImageIO
import SceneKit
import UIKit
import Vision
import simd

/// Multi-view on-device fast path: ARKit poses (poses.json) + per-frame Depth Anything V2
/// depth maps fused into a voxel-coloured point cloud and a SceneKit mesh (.scn).
final class MultiViewRecon: ObservableObject {
    static let shared = MultiViewRecon()
    private let mw = 518, mh = 392

    @Published var isBusy = false
    @Published var status = ""
    @Published var elapsed: Double = 0
    @Published var lastModelName: String?
    @Published var error: String?

    struct PoseEntry: Decodable {
        let file: String
        let translation: [Float]
        let quat: [Float]
        let intrinsics: [[Float]]
    }

    func reconstruct(folder: URL, sessionID: String, maxFrames: Int = 36, step: Int = 6, completion: @escaping (Result<String, Error>) -> Void) {
        guard !isBusy else { return }
        DispatchQueue.main.async { self.isBusy = true; self.error = nil; self.lastModelName = nil; self.status = "Loading poses…"; self.elapsed = 0 }
        DispatchQueue.global(qos: .userInitiated).async {
            let t0 = Date()
            do {
                let posesURL = folder.appendingPathComponent("poses.json")
                guard FileManager.default.fileExists(atPath: posesURL.path) else { throw MVError.noPoses }
                let poses = try JSONDecoder().decode([PoseEntry].self, from: Data(contentsOf: posesURL))
                guard !poses.isEmpty else { throw MVError.noPoses }
                let model = try FastRecon.shared.loadModelIfNeeded()
                let use: [PoseEntry]
                if maxFrames > 0 && maxFrames < poses.count {
                    let strideF = Double(poses.count) / Double(maxFrames)
                    use = (0..<maxFrames).map { poses[min(poses.count - 1, Int(Double($0) * strideF))] }
                } else {
                    use = poses
                }
                let voxelSize: Float = 0.004
                struct K: Hashable { let x: Int32; let y: Int32; let z: Int32 }
                var voxels: [K: (p: SIMD3<Float>, c: SIMD3<Float>, n: Float)] = [:]

                for (fi, pose) in use.enumerated() {
                    DispatchQueue.main.async { self.status = "Fusing frame \(fi + 1)/\(use.count)…" }
                    let url = folder.appendingPathComponent("images", isDirectory: true).appendingPathComponent(pose.file)
                    guard let cg = Self.loadCG(url) else { continue }
                    guard let (depth, mask, rgb) = self.process(cg, model: model) else { continue }
                    var vals: [Float] = []
                    for i in 0..<(self.mw * self.mh) where mask[i] > 0.35 { vals.append(depth[i]) }
                    if vals.isEmpty { continue }
                    vals.sort()
                    let lo = vals[Int(Double(vals.count) * 0.05)]
                    let hi = vals[Int(Double(vals.count) * 0.95)]
                    let range = max(Float(1e-6), hi - lo)
                    let R = Self.quatMat(pose.quat)
                    let t = SIMD3<Float>(pose.translation[0], pose.translation[1], pose.translation[2])
                    let camDist = max(0.05, simd_length(t))
                    let intr = pose.intrinsics
                    let fx: Float = intr.count > 0 ? intr[0][0] : 3000
                    let fy: Float = intr.count > 1 ? intr[1][1] : 3000
                    let cx: Float = intr.count > 2 ? intr[2][0] : Float(cg.width) / 2
                    let cy: Float = intr.count > 2 ? intr[2][1] : Float(cg.height) / 2
                    let w = self.mw, h = self.mh
                    let scale = max(CGFloat(w) / CGFloat(cg.width), CGFloat(h) / CGFloat(cg.height))
                    let offX = (CGFloat(w) - CGFloat(cg.width) * scale) / 2
                    let offY = (CGFloat(h) - CGFloat(cg.height) * scale) / 2
                    let span: Float = 0.06
                    for y in stride(from: 0, to: h, by: step) {
                        for x in stride(from: 0, to: w, by: step) {
                            let i = y * w + x
                            if mask[i] <= 0.35 { continue }
                            let d = depth[i]
                            guard d.isFinite else { continue }
                            let tN = min(1, max(0, (d - lo) / range))
                            let z = camDist * ((1 + span) - 2 * span * tN)
                            let u = CGFloat(x) + 0.5, v = CGFloat(y) + 0.5
                            let sx = (u - offX) / scale
                            let sy = (v - offY) / scale
                            let px = (Float(sx) - cx) / fx * z
                            let py = (Float(sy) - cy) / fy * z
                            let P = R * SIMD3<Float>(px, py, -z) + t
                            let key = K(x: Int32(floor(P.x / voxelSize)), y: Int32(floor(P.y / voxelSize)), z: Int32(floor(P.z / voxelSize)))
                            let o = i * 4
                            let col = SIMD3<Float>(Float(rgb[o]) / 255, Float(rgb[o + 1]) / 255, Float(rgb[o + 2]) / 255)
                            if var ex = voxels[key] { ex.p += P; ex.c += col; ex.n += 1; voxels[key] = ex }
                            else { voxels[key] = (P, col, 1) }
                        }
                    }
                }
                guard !voxels.isEmpty else { throw MVError.noPoints }
                let pts = voxels.values.map { (p: $0.p / $0.n, c: $0.c / $0.n) }
                let scene = Self.makePointScene(pts: pts)
                let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                let dir = docs.appendingPathComponent("models", isDirectory: true)
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let name = Self.clean(sessionID) + "_mv"
                let dst = dir.appendingPathComponent("\(name).scn")
                let ok = scene.write(to: dst, options: nil, delegate: nil, progressHandler: nil)
                guard ok else { throw MVError.write }
                let dt = Date().timeIntervalSince(t0)
                DispatchQueue.main.async {
                    self.isBusy = false; self.elapsed = dt; self.lastModelName = name
                    self.status = String(format: "Multi-view 3D saved in %.2f s (%d voxels)", dt, pts.count)
                    completion(.success(name))
                }
            } catch {
                DispatchQueue.main.async {
                    self.isBusy = false
                    self.error = (error as? MVError)?.desc ?? error.localizedDescription
                    self.status = ""
                    completion(.failure(error))
                }
            }
        }
    }

    private static func clean(_ raw: String) -> String {
        String(raw.map { ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") ? String($0) : "_" }.joined().prefix(60))
    }

    private static func loadCG(_ url: URL) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        // Decode a ~1k-pixel thumbnail instead of the full 12 MP image: the depth model only needs 518x392.
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 1036,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        if let th = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) { return th }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }

    private static func quatMat(_ q: [Float]) -> simd_float3x3 {
        let w = q[0], x = q[1], y = q[2], z = q[3]
        return simd_float3x3(columns: (
            SIMD3<Float>(1 - 2*(y*y + z*z), 2*(x*y + z*w), 2*(x*z - y*w)),
            SIMD3<Float>(2*(x*y - z*w), 1 - 2*(x*x + z*z), 2*(y*z + x*w)),
            SIMD3<Float>(2*(x*z + y*w), 2*(y*z - x*w), 1 - 2*(x*x + y*y))
        ))
    }

    private func process(_ cg: CGImage, model: MLModel) -> (depth: [Float], mask: [Float], rgb: [UInt8])? {
        let w = mw, h = mh
        var pb: CVPixelBuffer?
        let attrs: [CFString: Any] = [kCVPixelBufferIOSurfacePropertiesKey: [:]]
        guard CVPixelBufferCreate(kCFAllocatorDefault, w, h, kCVPixelFormatType_32BGRA, attrs as CFDictionary, &pb) == kCVReturnSuccess, let pb else { return nil }
        CVPixelBufferLockBaseAddress(pb, []); defer { CVPixelBufferUnlockBaseAddress(pb, []) }
        guard let base = CVPixelBufferGetBaseAddress(pb) else { return nil }
        guard let ctx = CGContext(data: base, width: w, height: h, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pb), space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        let dw = CGFloat(w), dh = CGFloat(h), sw = CGFloat(cg.width), sh = CGFloat(cg.height)
        let scale = max(dw / sw, dh / sh); let nw = sw * scale, nh = sh * scale
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(x: (dw - nw) / 2, y: (dh - nh) / 2, width: nw, height: nh))
        guard let out = try? model.prediction(from: MLDictionaryFeatureProvider(dictionary: ["image": MLFeatureValue(pixelBuffer: pb)])),
              let feat = out.featureValue(for: "depth"), let db = feat.imageBufferValue else { return nil }
        CVPixelBufferLockBaseAddress(db, .readOnly); defer { CVPixelBufferUnlockBaseAddress(db, .readOnly) }
        guard let raw = CVPixelBufferGetBaseAddress(db) else { return nil }
        let ow = CVPixelBufferGetWidth(db), oh = CVPixelBufferGetHeight(db), row = CVPixelBufferGetBytesPerRow(db)
        let fmt = CVPixelBufferGetPixelFormatType(db)
        var depth = [Float](repeating: 0, count: w * h)
        for y in 0..<h {
            let py = min(oh - 1, Int((Double(y) + 0.5) / Double(h) * Double(oh)))
            for x in 0..<w {
                let px = min(ow - 1, Int((Double(x) + 0.5) / Double(w) * Double(ow)))
                let v: Float
                if fmt == kCVPixelFormatType_OneComponent16Half { v = Float(raw.assumingMemoryBound(to: Float16.self)[py * (row/2) + px]) }
                else if fmt == kCVPixelFormatType_OneComponent32Float { v = raw.assumingMemoryBound(to: Float32.self)[py * (row/4) + px] }
                else if fmt == kCVPixelFormatType_OneComponent8 { v = Float(raw.assumingMemoryBound(to: UInt8.self)[py * row + px]) / 255.0 }
                else { return nil }
                depth[y * w + x] = v
            }
        }
        var rgb = [UInt8](repeating: 0, count: w * h * 4)
        if let cctx = CGContext(data: &rgb, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
            cctx.interpolationQuality = .medium
            cctx.draw(cg, in: CGRect(x: (dw - nw) / 2, y: (dh - nh) / 2, width: nw, height: nh))
        }
        var mask = [Float](repeating: 1, count: w * h)
        var visionOK = false
        if #available(iOS 17.0, *) {
            let handler = VNImageRequestHandler(cgImage: cg, options: [:])
            let req = VNGenerateForegroundInstanceMaskRequest()
            if (try? handler.perform([req])) != nil, let obs = req.results?.first,
               let buf = try? obs.generateScaledMaskForImage(forInstances: obs.allInstances, from: handler) {
                CVPixelBufferLockBaseAddress(buf, .readOnly); defer { CVPixelBufferUnlockBaseAddress(buf, .readOnly) }
                if let rawM = CVPixelBufferGetBaseAddress(buf) {
                    let mwM = CVPixelBufferGetWidth(buf), mhM = CVPixelBufferGetHeight(buf), rowM = CVPixelBufferGetBytesPerRow(buf)
                    let fmtM = CVPixelBufferGetPixelFormatType(buf)
                    var any = 0
                    for y in 0..<h {
                        let py = min(mhM - 1, Int((Double(y) + 0.5) / Double(h) * Double(mhM)))
                        for x in 0..<w {
                            let px = min(mwM - 1, Int((Double(x) + 0.5) / Double(w) * Double(mwM)))
                            let v: Float
                            if fmtM == kCVPixelFormatType_OneComponent32Float { v = rawM.assumingMemoryBound(to: Float32.self)[py * (rowM/4) + px] }
                            else if fmtM == kCVPixelFormatType_OneComponent16Half { v = Float(rawM.assumingMemoryBound(to: Float16.self)[py * (rowM/2) + px]) }
                            else { v = 0 }
                            mask[y * w + x] = v
                            if v > 0.35 { any += 1 }
                        }
                    }
                    if any >= w * h / 50 { visionOK = true }
                    else { mask = [Float](repeating: 1, count: w * h) }
                }
            }
        }
        if !visionOK {
            // fallback: flood-fill background from image border using corner colour
            var cr: Float = 0, cg: Float = 0, cb: Float = 0, n: Float = 0
            for yy in [0, 1, h-2, h-1] { for xx in [0, 1, w-2, w-1] {
                let o = (yy * w + xx) * 4
                cr += Float(rgb[o]) / 255; cg += Float(rgb[o+1]) / 255; cb += Float(rgb[o+2]) / 255; n += 1
            }}
            cr /= n; cg /= n; cb /= n
            func isBg(_ i: Int) -> Bool {
                let o = i * 4
                return abs(Float(rgb[o])/255 - cr) + abs(Float(rgb[o+1])/255 - cg) + abs(Float(rgb[o+2])/255 - cb) < 0.60
            }
            var vis = [Bool](repeating: false, count: w * h)
            var q = [Int](); q.reserveCapacity(w * h)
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
            for i in 0..<(w * h) { mask[i] = vis[i] ? 0 : 1 }
        }
        return (depth, mask, rgb)
    }

    private static func makePointScene(pts: [(p: SIMD3<Float>, c: SIMD3<Float>)]) -> SCNScene {
        let scene = SCNScene()
        // group points into 32 colour bins; each bin is one node with small octahedra and one material
        var bins: [Int: [SIMD3<Float>]] = [:]
        for pt in pts {
            let r = Int(min(3, max(0, pt.c.x * 4))), g = Int(min(3, max(0, pt.c.y * 4))), b = Int(min(3, max(0, pt.c.z * 4)))
            bins[r * 16 + g * 4 + b, default: []].append(pt.p)
        }
        // scene scale: points are metric-ish; scale to a comfortable viewer size
        let all = pts.map { $0.p }
        guard let mn = all.min(by: { $0.x < $1.x }) else { return scene }
        _ = mn
        let s: Float = 0.0012
        for (bin, points) in bins {
            var verts: [SCNVector3] = []; var idx: [Int32] = []
            verts.reserveCapacity(points.count * 4)
            for p in points {
                // octahedron 6 verts, 8 tris
                let base = Int32(verts.count)
                verts.append(SCNVector3(p.x, p.y + s, p.z)); verts.append(SCNVector3(p.x + s, p.y, p.z))
                verts.append(SCNVector3(p.x, p.y, p.z + s)); verts.append(SCNVector3(p.x - s, p.y, p.z))
                verts.append(SCNVector3(p.x, p.y, p.z - s)); verts.append(SCNVector3(p.x, p.y - s, p.z))
                idx.append(contentsOf: [base, base+1, base+2, base, base+2, base+3, base, base+3, base+4, base, base+4, base+1,
                                        base+5, base+2, base+1, base+5, base+3, base+2, base+5, base+4, base+3, base+5, base+1, base+4])
            }
            let vData = verts.withUnsafeBufferPointer { Data(buffer: $0) }
            let vSrc = SCNGeometrySource(data: vData, semantic: .vertex, vectorCount: verts.count, usesFloatComponents: true, componentsPerVector: 3, bytesPerComponent: MemoryLayout<Float>.size, dataOffset: 0, dataStride: MemoryLayout<SCNVector3>.stride)
            let el = SCNGeometryElement(indices: idx, primitiveType: .triangles)
            let geo = SCNGeometry(sources: [vSrc], elements: [el])
            let mat = SCNMaterial(); mat.lightingModel = .constant
            let r = Float((bin / 16) & 3) / 3, g = Float((bin / 4) & 3) / 3, b = Float(bin & 3) / 3
            mat.diffuse.contents = UIColor(red: CGFloat(min(1, 0.15 + r * 0.8)), green: CGFloat(min(1, 0.15 + g * 0.8)), blue: CGFloat(min(1, 0.15 + b * 0.8)), alpha: 1)
            mat.isDoubleSided = true
            geo.materials = [mat]
            scene.rootNode.addChildNode(SCNNode(geometry: geo))
        }
        // bounds-based camera
        var lo = SIMD3<Float>(1e9, 1e9, 1e9), hi = SIMD3<Float>(-1e9, -1e9, -1e9)
        for p in all { lo = simd_min(lo, p); hi = simd_max(hi, p) }
        let center = SCNVector3((lo.x + hi.x) / 2, (lo.y + hi.y) / 2, (lo.z + hi.z) / 2)
        let radius = max(0.02, 0.5 * simd_length(hi - lo))
        let cam = SCNCamera(); cam.fieldOfView = 42; cam.zNear = Double(radius * 0.05); cam.zFar = Double(radius * 30)
        let camNode = SCNNode(); camNode.camera = cam
        camNode.position = SCNVector3(center.x + radius * 1.4, center.y + radius * 1.1, center.z + radius * 2.9)
        camNode.look(at: center)
        scene.rootNode.addChildNode(camNode)
        let amb = SCNNode(); amb.light = SCNLight(); amb.light?.type = .ambient; amb.light?.intensity = 900; scene.rootNode.addChildNode(amb)
        return scene
    }
}

enum MVError: Error {
    case noPoses, noPoints, write
    var desc: String {
        switch self {
        case .noPoses: return "No poses.json in this capture (capture must use ARKit mode)."
        case .noPoints: return "Fusion produced no points."
        case .write: return "Could not write the fused model file."
        }
    }
}
