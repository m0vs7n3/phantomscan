import Foundation
import CoreML
import CoreVideo
import CoreGraphics
import ImageIO
import SceneKit
import UIKit
import Vision

/// On-device fast 3D preview: Depth Anything V2 Small (CoreML) on the centre photo,
/// back-projected to a photo-coloured triangle mesh and saved as a .scn model.
/// This is a single-frame 2.5D relief approximation, not multi-view photogrammetry.
final class FastRecon: ObservableObject {
    static let shared = FastRecon()
    private static let modelName = "DepthAnythingV2SmallF16"
    private static let mw = 518
    private static let mh = 392
    private static let gw = 259   // mesh columns (half resolution)
    private static let gh = 196   // mesh rows

    @Published var isBusy = false
    @Published var status = ""
    @Published var elapsed: Double = 0
    @Published var lastModelName: String?
    @Published var error: String?

    private var model: MLModel?

    func loadModelIfNeeded() throws -> MLModel {
        if let model { return model }
        let cfg = MLModelConfiguration()
        cfg.computeUnits = .all
        let b = Bundle.main
        if let compiled = b.url(forResource: Self.modelName, withExtension: "mlmodelc") {
            let m = try MLModel(contentsOf: compiled, configuration: cfg)
            model = m
            return m
        }
        if let pkg = b.url(forResource: Self.modelName, withExtension: "mlpackage") {
            let compiled = try MLModel.compileModel(at: pkg)
            let m = try MLModel(contentsOf: compiled, configuration: cfg)
            model = m
            return m
        }
        throw FastReconError.modelMissing
    }

    func reconstruct(folder: URL, sessionID: String, completion: @escaping (Result<String, Error>) -> Void) {
        guard !isBusy else { return }
        DispatchQueue.main.async {
            self.isBusy = true
            self.error = nil
            self.lastModelName = nil
            self.status = "Loading depth model…"
            self.elapsed = 0
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let t0 = Date()
            do {
                let name = Self.cleanName(sessionID.isEmpty ? "scan" : sessionID) + "_fast"
                let imagesDir = folder.appendingPathComponent("images", isDirectory: true)
                let files = try FileManager.default.contentsOfDirectory(at: imagesDir, includingPropertiesForKeys: nil)
                    .filter { ["jpg", "jpeg", "heic", "png"].contains($0.pathExtension.lowercased()) }
                    .sorted { $0.lastPathComponent < $1.lastPathComponent }
                guard !files.isEmpty else { throw FastReconError.noImages }
                // centre photo of the orbit / walk
                let pick = files[files.count / 2]
                guard let src = CGImageSourceCreateWithURL(pick as CFURL, nil),
                      let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else { throw FastReconError.badImage }

                let m = try self.loadModelIfNeeded()
                DispatchQueue.main.async { self.status = "Running depth on device…" }
                let depth = try self.runDepth(model: m, image: cg)
                DispatchQueue.main.async { self.status = "Isolating object + building 3D mesh…" }
                let mask = Self.foregroundMask(image: cg)
                let scene = Self.makeScene(depth: depth, image: cg, mask: mask)

                let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                let dir = docs.appendingPathComponent("models", isDirectory: true)
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let dst = dir.appendingPathComponent("\(name).scn")
                let ok = scene.write(to: dst, options: nil, delegate: nil, progressHandler: nil)
                guard ok, FileManager.default.fileExists(atPath: dst.path) else { throw FastReconError.writeFailed }
                let dt = Date().timeIntervalSince(t0)
                DispatchQueue.main.async {
                    self.isBusy = false
                    self.elapsed = dt
                    self.lastModelName = name
                    self.status = String(format: "On-device 3D saved in %.2f s", dt)
                    completion(.success(name))
                }
            } catch {
                DispatchQueue.main.async {
                    self.isBusy = false
                    self.error = self.describe(error)
                    self.status = ""
                    completion(.failure(error))
                }
            }
        }
    }

    private func describe(_ error: Error) -> String {
        if let e = error as? FastReconError { return e.description }
        return error.localizedDescription
    }

    static func cleanName(_ raw: String) -> String {
        let cleaned = raw.map { ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") ? String($0) : "_" }.joined()
        return String(cleaned.prefix(60))
    }

    // MARK: - CoreML

    private func runDepth(model: MLModel, image: CGImage) throws -> [Float] {
        let w = Self.mw, h = Self.mh
        var pb: CVPixelBuffer?
        let attrs: [CFString: Any] = [kCVPixelBufferIOSurfacePropertiesKey: [:]]
        guard CVPixelBufferCreate(kCFAllocatorDefault, w, h, kCVPixelFormatType_32BGRA, attrs as CFDictionary, &pb) == kCVReturnSuccess,
              let pb else { throw FastReconError.bufferFailed }
        CVPixelBufferLockBaseAddress(pb, [])
        defer { CVPixelBufferUnlockBaseAddress(pb, []) }
        guard let base = CVPixelBufferGetBaseAddress(pb) else { throw FastReconError.bufferFailed }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pb)
        guard let ctx = CGContext(data: base, width: w, height: h, bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else {
            throw FastReconError.bufferFailed
        }
        // aspect-fill draw
        let dw = CGFloat(w), dh = CGFloat(h)
        let sw = CGFloat(image.width), sh = CGFloat(image.height)
        let scale = max(dw / sw, dh / sh)
        let nw = sw * scale, nh = sh * scale
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: (dw - nw) / 2, y: (dh - nh) / 2, width: nw, height: nh))

        let out = try model.prediction(from: MLDictionaryFeatureProvider(dictionary: ["image": MLFeatureValue(pixelBuffer: pb)]))
        guard let feat = out.featureValue(for: "depth"), let depthBuffer = feat.imageBufferValue else {
            throw FastReconError.outputMissing
        }
        CVPixelBufferLockBaseAddress(depthBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(depthBuffer, .readOnly) }
        guard let raw = CVPixelBufferGetBaseAddress(depthBuffer) else { throw FastReconError.outputMissing }
        let fmt = CVPixelBufferGetPixelFormatType(depthBuffer)
        let rowBytes = CVPixelBufferGetBytesPerRow(depthBuffer)
        let ow = CVPixelBufferGetWidth(depthBuffer)
        let oh = CVPixelBufferGetHeight(depthBuffer)
        var vals = [Float](repeating: 0, count: Self.gw * Self.gh)
        let sx = Double(ow) / Double(Self.gw)
        let sy = Double(oh) / Double(Self.gh)
        for gy in 0..<Self.gh {
            let py = min(oh - 1, Int((Double(gy) + 0.5) * sy))
            for gx in 0..<Self.gw {
                let px = min(ow - 1, Int((Double(gx) + 0.5) * sx))
                let v: Float
                if fmt == kCVPixelFormatType_OneComponent16Half {
                    let p = raw.assumingMemoryBound(to: Float16.self)
                    v = Float(p[py * (rowBytes / 2) + px])
                } else if fmt == kCVPixelFormatType_OneComponent32Float {
                    let p = raw.assumingMemoryBound(to: Float32.self)
                    v = p[py * (rowBytes / 4) + px]
                } else if fmt == kCVPixelFormatType_OneComponent8 {
                    let p = raw.assumingMemoryBound(to: UInt8.self)
                    v = Float(p[py * rowBytes + px]) / 255.0
                } else {
                    throw FastReconError.outputFormat(fmt)
                }
                vals[gy * Self.gw + gx] = v
            }
        }
        return vals
    }

    // MARK: - Vision foreground

    private static func foregroundMask(image: CGImage) -> [Float]? {
        guard #available(iOS 17.0, *) else { return nil }
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        let req = VNGenerateForegroundInstanceMaskRequest()
        do {
            try handler.perform([req])
            guard let obs = req.results?.first else { return Self.colorBackgroundMask(image: image) }
            let buf = try obs.generateScaledMaskForImage(forInstances: obs.allInstances, from: handler)
            CVPixelBufferLockBaseAddress(buf, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(buf, .readOnly) }
            let mw = CVPixelBufferGetWidth(buf), mh = CVPixelBufferGetHeight(buf)
            let row = CVPixelBufferGetBytesPerRow(buf)
            guard let raw = CVPixelBufferGetBaseAddress(buf) else { return nil }
            let fmt = CVPixelBufferGetPixelFormatType(buf)
            var out = [Float](repeating: 0, count: 518 * 392)
            // sample mask at grid resolution (518x392) aspect-fill of source
            for y in 0..<392 {
                for x in 0..<518 {
                    let sx = min(mw - 1, max(0, Int((Double(x) + 0.5) / 518.0 * Double(mw))))
                    let sy = min(mh - 1, max(0, Int((Double(y) + 0.5) / 392.0 * Double(mh))))
                    let v: Float
                    if fmt == kCVPixelFormatType_OneComponent32Float {
                        v = raw.assumingMemoryBound(to: Float32.self)[sy * (row / 4) + sx]
                    } else if fmt == kCVPixelFormatType_OneComponent16Half {
                        v = Float(raw.assumingMemoryBound(to: Float16.self)[sy * (row / 2) + sx])
                    } else if fmt == kCVPixelFormatType_OneComponent8 {
                        v = Float(raw.assumingMemoryBound(to: UInt8.self)[sy * row + sx]) / 255.0
                    } else {
                        return nil
                    }
                    out[y * 518 + x] = v
                }
            }
            return out
        } catch {
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            try? "vision error: \(error)".write(to: docs.appendingPathComponent("maskdebug.txt"), atomically: true, encoding: .utf8)
            _ = docs
            return Self.colorBackgroundMask(image: image)
        }
    }

    /// Fallback when Vision's foreground model is unavailable (e.g. Simulator):
    /// flood-fill background from the border using similarity to the corner colour.
    private static func colorBackgroundMask(image: CGImage) -> [Float]? {
        let w = 518, h = 392
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let dw = CGFloat(w), dh = CGFloat(h)
        let sw = CGFloat(image.width), sh = CGFloat(image.height)
        let scale = max(dw / sw, dh / sh)
        let nw = sw * scale, nh = sh * scale
        ctx.draw(image, in: CGRect(x: (dw - nw) / 2, y: (dh - nh) / 2, width: nw, height: nh))
        // average corner colour (10x10 patches at 4 corners)
        func avgCorner(_ x0: Int, _ y0: Int) -> (Float, Float, Float) {
            var r: Float = 0, g: Float = 0, b: Float = 0, n: Float = 0
            for yy in y0..<(y0 + 10) { for xx in x0..<(x0 + 10) {
                let o = (yy * w + xx) * 4
                r += Float(px[o]); g += Float(px[o + 1]); b += Float(px[o + 2]); n += 1
            }}
            return (r / n / 255, g / n / 255, b / n / 255)
        }
        let cs = [avgCorner(0, 0), avgCorner(w - 10, 0), avgCorner(0, h - 10), avgCorner(w - 10, h - 10)]
        var cr: Float = 0, cg: Float = 0, cb: Float = 0
        for c in cs { cr += c.0; cg += c.1; cb += c.2 }
        cr /= 4; cg /= 4; cb /= 4
        // variation between corners; if huge, skip flood fill
        var varMax: Float = 0
        for c in cs { varMax = max(varMax, abs(c.0 - cr) + abs(c.1 - cg) + abs(c.2 - cb)) }
        if varMax > 0.30 { return nil }
        let thresh: Float = 0.20 * 3.0   // sum of absolute RGB differences
        func isBg(_ i: Int) -> Bool {
            let o = i * 4
            let dr = abs(Float(px[o]) / 255 - cr), dg = abs(Float(px[o + 1]) / 255 - cg), db = abs(Float(px[o + 2]) / 255 - cb)
            return dr + dg + db < thresh
        }
        var visited = [Bool](repeating: false, count: w * h)
        var queue = [Int](); queue.reserveCapacity(w * h)
        for x in 0..<w { for y in [0, h - 1] { let i = y * w + x; if !visited[i] && isBg(i) { visited[i] = true; queue.append(i) } } }
        for y in 0..<h { for x in [0, w - 1] { let i = y * w + x; if !visited[i] && isBg(i) { visited[i] = true; queue.append(i) } } }
        var head = 0
        while head < queue.count {
            let i = queue[head]; head += 1
            let x = i % w, y = i / w
            if x > 0 { let j = i - 1; if !visited[j] && isBg(j) { visited[j] = true; queue.append(j) } }
            if x < w - 1 { let j = i + 1; if !visited[j] && isBg(j) { visited[j] = true; queue.append(j) } }
            if y > 0 { let j = i - w; if !visited[j] && isBg(j) { visited[j] = true; queue.append(j) } }
            if y < h - 1 { let j = i + w; if !visited[j] && isBg(j) { visited[j] = true; queue.append(j) } }
        }
        var out = [Float](repeating: 1, count: w * h)
        for i in 0..<(w * h) { out[i] = visited[i] ? 0 : 1 }
        return out
    }

    // MARK: - Mesh

    private static func makeScene(depth: [Float], image: CGImage, mask: [Float]?) -> SCNScene {
        let gw = Self.gw, gh = Self.gh
        // The depth frame is aspect-filled to 518x392. Convert each mesh grid cell to the mask pixel
        // (mask is built at the native 518x392 frame so indices line up: mask row = depth row).
        var keep = [Bool](repeating: true, count: gw * gh)
        if let mask = mask {
            // mask was sampled on 518x392 grid; mesh grid maps 1:1 in normalized coords
            var any = 0
            for gy in 0..<gh {
                let my = min(391, Int((Double(gy) + 0.5) / Double(gh) * 392.0))
                for gx in 0..<gw {
                    let mx = min(517, Int((Double(gx) + 0.5) / Double(gw) * 518.0))
                    let on = mask[my * 518 + mx] > 0.35
                    keep[gy * gw + gx] = on
                    if on { any += 1 }
                }
            }
            if any < gw * gh / 50 { keep = [Bool](repeating: true, count: gw * gh) }
        }

        // robust depth range on kept points
        var sample: [Float] = []
        sample.reserveCapacity(gw * gh)
        for i in 0..<(gw * gh) where keep[i] {
            let v = depth[i]
            if v.isFinite { sample.append(v) }
        }
        sample.sort()
        guard !sample.isEmpty else { return SCNScene() }
        let lo = sample[Int(Double(sample.count) * 0.02)]
        let hi = sample[Int(Double(sample.count) * 0.98)]
        let range = max(Float(1e-6), hi - lo)

        var textureImage: UIImage?
        if let texCtx = CGContext(data: nil, width: gw, height: gh, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
            let dw = CGFloat(gw), dh = CGFloat(gh)
            let sw = CGFloat(image.width), sh = CGFloat(image.height)
            let scale = max(dw / sw, dh / sh)
            let nw = sw * scale, nh = sh * scale
            texCtx.interpolationQuality = .medium
            texCtx.draw(image, in: CGRect(x: (dw - nw) / 2, y: (dh - nh) / 2, width: nw, height: nh))
            if let cgTex = texCtx.makeImage() { textureImage = UIImage(cgImage: cgTex) }
        }

        // compact vertex arrays
        var gridIndex = [Int32](repeating: -1, count: gw * gh)
        var vertices: [SCNVector3] = []
        var uvs: [SIMD2<Float>] = []
        vertices.reserveCapacity(gw * gh); uvs.reserveCapacity(gw * gh)
        let aspect = Float(gw) / Float(gh)
        let zNear: Float = 0.65
        let zSpan: Float = 1.15
        for y in 0..<gh {
            let v = (Float(y) + 0.5) / Float(gh)
            for x in 0..<gw {
                let i = y * gw + x
                guard keep[i] else { continue }
                let u = (Float(x) + 0.5) / Float(gw)
                let n = min(1, max(0, (depth[i] - lo) / range))
                let z = zNear + (1 - n) * zSpan
                let px = (u - 0.5) * aspect * 0.70 * z
                let py = (0.5 - v) * 0.70 * z * 1.25
                gridIndex[i] = Int32(vertices.count)
                vertices.append(SCNVector3(px, py, -z))
                uvs.append(SIMD2<Float>(Float(x) / Float(gw - 1), 1 - Float(y) / Float(gh - 1)))
            }
        }
        guard vertices.count > 3 else { return SCNScene() }

        var indices = [Int32]()
        indices.reserveCapacity((gw - 1) * (gh - 1) * 6)
        for y in 0..<(gh - 1) {
            for x in 0..<(gw - 1) {
                let a = Int32(y * gw + x), b = a + 1, c = a + Int32(gw), d = c + 1
                let ia = gridIndex[Int(a)], ib = gridIndex[Int(b)], ic = gridIndex[Int(c)], id = gridIndex[Int(d)]
                if ia >= 0 && ib >= 0 && ic >= 0 && id >= 0 {
                    indices.append(contentsOf: [ia, ic, ib, ib, ic, id])
                }
            }
        }
        guard !indices.isEmpty else { return SCNScene() }

        var normals = [SIMD3<Float>](repeating: SIMD3<Float>(0, 0, 1), count: vertices.count)
        // approximate normals from grid neighbours where present
        for y in 0..<gh {
            for x in 0..<gw {
                let i = y * gw + x
                let vi = Int(gridIndex[i])
                guard vi >= 0 else { continue }
                let xl = x > 0 ? Int(gridIndex[i - 1]) : -1
                let xr = x < gw - 1 ? Int(gridIndex[i + 1]) : -1
                let yu = y > 0 ? Int(gridIndex[i - gw]) : -1
                let yd = y < gh - 1 ? Int(gridIndex[i + gw]) : -1
                let xa = xl >= 0 ? xl : vi, xb = xr >= 0 ? xr : vi
                let ya = yu >= 0 ? yu : vi, yb = yd >= 0 ? yd : vi
                let dx = SIMD3<Float>(vertices[xb].x - vertices[xa].x, vertices[xb].y - vertices[xa].y, vertices[xb].z - vertices[xa].z)
                let dy = SIMD3<Float>(vertices[yb].x - vertices[ya].x, vertices[yb].y - vertices[ya].y, vertices[yb].z - vertices[ya].z)
                var nrm = simd_cross(dy, dx)
                if nrm.z < 0 { nrm = -nrm }
                let len = max(1e-5, simd_length(nrm))
                normals[vi] = nrm / len
            }
        }

        let vData = vertices.withUnsafeBufferPointer { Data(buffer: $0) }
        let vSrc = SCNGeometrySource(data: vData, semantic: .vertex, vectorCount: vertices.count,
                                     usesFloatComponents: true, componentsPerVector: 3, bytesPerComponent: MemoryLayout<Float>.size,
                                     dataOffset: 0, dataStride: MemoryLayout<SCNVector3>.stride)
        let nData = normals.withUnsafeBufferPointer { Data(buffer: $0) }
        let nSrc = SCNGeometrySource(data: nData, semantic: .normal, vectorCount: normals.count,
                                     usesFloatComponents: true, componentsPerVector: 3, bytesPerComponent: MemoryLayout<Float>.size,
                                     dataOffset: 0, dataStride: MemoryLayout<SIMD3<Float>>.stride)
        let uvData = uvs.withUnsafeBufferPointer { Data(buffer: $0) }
        let uvSrc = SCNGeometrySource(data: uvData, semantic: .texcoord, vectorCount: uvs.count,
                                      usesFloatComponents: true, componentsPerVector: 2, bytesPerComponent: MemoryLayout<Float>.size,
                                      dataOffset: 0, dataStride: MemoryLayout<SIMD2<Float>>.stride)
        let element = SCNGeometryElement(indices: indices, primitiveType: .triangles)
        let geometry = SCNGeometry(sources: [vSrc, nSrc, uvSrc], elements: [element])
        let mat = SCNMaterial()
        mat.lightingModel = .constant
        mat.diffuse.contents = textureImage ?? UIColor.white
        mat.isDoubleSided = true
        geometry.materials = [mat]

        let scene = SCNScene()
        let node = SCNNode(geometry: geometry)
        scene.rootNode.addChildNode(node)
        let cam = SCNCamera()
        cam.fieldOfView = 40
        cam.zNear = 0.05
        cam.zFar = 50
        let camNode = SCNNode()
        camNode.camera = cam
        camNode.position = SCNVector3(0, 0.05, 2.8)
        camNode.look(at: SCNVector3(0, 0, -1))
        scene.rootNode.addChildNode(camNode)
        let key = SCNNode()
        key.light = SCNLight(); key.light?.type = .omni; key.light?.intensity = 1000
        key.position = SCNVector3(1.5, 1.5, 3)
        scene.rootNode.addChildNode(key)
        let amb = SCNNode()
        amb.light = SCNLight(); amb.light?.type = .ambient; amb.light?.intensity = 420
        scene.rootNode.addChildNode(amb)
        return scene
    }
}

enum FastReconError: Error, CustomStringConvertible {
    case modelMissing, noImages, badImage, bufferFailed, outputMissing, outputFormat(OSType), writeFailed
    var description: String {
        switch self {
        case .modelMissing: return "Depth model is missing from the app bundle."
        case .noImages: return "No photos found in this capture."
        case .badImage: return "Could not read the centre photo."
        case .bufferFailed: return "Could not allocate the CoreML image buffer."
        case .outputMissing: return "Depth model returned no depth map."
        case .outputFormat(let f): return "Unsupported depth format \(f)."
        case .writeFailed: return "Could not write the 3D model file."
        }
    }
}
