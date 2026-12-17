import Foundation
import ARKit
import SceneKit
import UIKit
import SwiftUI
import CoreImage

/// ARKit VIO capture controller: saves JPEG frames plus camera pose/intrinsics per photo
/// into capture folder (images/ + poses.json) for on-device multi-view fusion.
final class ARCaptureController: NSObject, ObservableObject, ARSessionDelegate {
    @Published var authorized = false // becomes true when ARKit session is running
    @Published var permissionDenied = false
    @Published var isRunning = false
    @Published var isReady = false
    @Published var mode: CaptureMode = .object
    @Published var isCapturing = false
    @Published var photoCount = 0
    @Published var targetCount = 36
    @Published var statusMessage = "Point the camera, then start capture."
    @Published var lastSessionID = ""
    @Published var lastFolder: URL?
    @Published var justFinished = false

    let session = ARSession()
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private var timer: Timer?
    private var latestFrame: ARFrame?
    private var scanFolder: URL?
    private var scanStartedAt: Date?
    private var poses: [[String: Any]] = []

    func startSession() {
        ARCaptureController.requestCamera { granted in
            DispatchQueue.main.async {
                self.permissionDenied = !granted
                self.authorized = granted
            }
            guard granted else { return }
            let config = ARWorldTrackingConfiguration()
            config.planeDetection = []
            config.isLightEstimationEnabled = false
            self.session.delegate = self
            self.session.run(config, options: [.resetTracking, .removeExistingAnchors])
        }
    }

    static func requestCamera(_ completion: @escaping (Bool) -> Void) {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: completion(true)
        case .notDetermined: AVCaptureDevice.requestAccess(for: .video) { completion($0) }
        default: completion(false)
        }
    }

    func stopSession() {
        timer?.invalidate(); timer = nil
        session.pause()
        DispatchQueue.main.async { self.isRunning = false; self.isReady = false }
    }

    func setMode(_ m: CaptureMode) {
        guard !isCapturing else { return }
        mode = m
        targetCount = m.target
    }

    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        latestFrame = frame
        if !isReady || !isRunning {
            DispatchQueue.main.async {
                self.isReady = true
                self.isRunning = true
            }
        }
    }

    func session(_ session: ARSession, didFailWithError error: Error) {
        DispatchQueue.main.async {
            self.statusMessage = "ARKit: \(error.localizedDescription)"
            self.isReady = false
        }
    }

    func startCapture() {
        guard authorized, !isCapturing else { return }
        justFinished = false
        let fmt = DateFormatter(); fmt.dateFormat = "yyyyMMdd-HHmmss"; fmt.locale = Locale(identifier: "en_US_POSIX")
        let sid = "\(fmt.string(from: Date()))_\(mode.rawValue.lowercased())"
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let folder = docs.appendingPathComponent("captures3d", isDirectory: true).appendingPathComponent(sid, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder.appendingPathComponent("images", isDirectory: true), withIntermediateDirectories: true)
        } catch {
            statusMessage = "Could not create capture folder: \(error.localizedDescription)"
            return
        }
        scanFolder = folder
        scanStartedAt = Date()
        lastSessionID = sid
        lastFolder = folder
        poses = []
        photoCount = 0
        targetCount = mode.target
        isCapturing = true
        statusMessage = mode == .object ? "Orbit slowly around the object. Keep it centred." : "Walk slowly and pan across the room."
        timer?.invalidate()
        let t = Timer(timeInterval: mode.interval, repeats: true) { [weak self] _ in self?.captureTick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func captureTick() {
        guard isCapturing, let frame = latestFrame, let folder = scanFolder else { return }
        let pb = frame.capturedImage
        let ci = CIImage(cvPixelBuffer: pb)
        guard let cg = ciContext.createCGImage(ci, from: ci.extent) else { return }
        guard let data = UIImage(cgImage: cg).jpegData(compressionQuality: 0.92) else { return }
        let next = photoCount + 1
        let name = String(format: "%04d.jpg", next)
        let url = folder.appendingPathComponent("images", isDirectory: true).appendingPathComponent(name)
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            statusMessage = "Photo save failed: \(error.localizedDescription)"
            return
        }
        let tf = frame.camera.transform
        let rot = simd_float3x3(columns: (
            SIMD3<Float>(tf.columns.0.x, tf.columns.0.y, tf.columns.0.z),
            SIMD3<Float>(tf.columns.1.x, tf.columns.1.y, tf.columns.1.z),
            SIMD3<Float>(tf.columns.2.x, tf.columns.2.y, tf.columns.2.z)
        ))
        let q = simd_quatf(rot)
        let k = frame.camera.intrinsics
        let intr: [[Float]] = [
            [k.columns.0.x, k.columns.0.y, k.columns.0.z],
            [k.columns.1.x, k.columns.1.y, k.columns.1.z],
            [k.columns.2.x, k.columns.2.y, k.columns.2.z]
        ]
        poses.append([
            "file": name,
            "translation": [tf.columns.3.x, tf.columns.3.y, tf.columns.3.z],
            "quat": [q.real, q.imag.x, q.imag.y, q.imag.z],
            "intrinsics": intr
        ])
        photoCount = next
        if photoCount >= targetCount { finishNow() }
    }

    func stopAndSave() {
        guard isCapturing else { return }
        finishNow()
    }

    private func finishNow() {
        guard isCapturing else { return }
        isCapturing = false
        timer?.invalidate(); timer = nil
        justFinished = true
        if let folder = scanFolder {
            if let data = try? JSONSerialization.data(withJSONObject: poses, options: [.prettyPrinted, .sortedKeys]) {
                try? data.write(to: folder.appendingPathComponent("poses.json"))
            }
            let meta: [String: Any] = [
                "app": "PhantomScan 3D 2.0 (ARKit)",
                "student": "Murod Olimjonov 230782",
                "sessionID": lastSessionID,
                "mode": mode.rawValue.lowercased(),
                "targetCount": targetCount,
                "photoCount": photoCount,
                "intervalSec": mode.interval,
                "startedAt": ISO8601DateFormatter().string(from: scanStartedAt ?? Date()),
                "finishedAt": ISO8601DateFormatter().string(from: Date())
            ]
            if let data = try? JSONSerialization.data(withJSONObject: meta, options: [.prettyPrinted, .sortedKeys]) {
                try? data.write(to: folder.appendingPathComponent("capture.json"))
            }
        }
        statusMessage = photoCount == 0 ? "No photos were saved." : "Saved \(photoCount) ARKit photos + poses."
    }

    func discardLast() {
        guard !isCapturing else { return }
        timer?.invalidate(); timer = nil
        if let folder = scanFolder { try? FileManager.default.removeItem(at: folder) }
        photoCount = 0; justFinished = false; lastFolder = nil; lastSessionID = ""
        statusMessage = "Point the camera, then start capture."
    }
}

struct ARKitPreviewView: UIViewRepresentable {
    let session: ARSession
    func makeUIView(context: Context) -> ARSCNView {
        let v = ARSCNView(frame: .zero)
        v.session = session
        v.automaticallyUpdatesLighting = false
        v.antialiasingMode = .none
        v.preferredFramesPerSecond = 30
        v.backgroundColor = .black
        return v
    }
    func updateUIView(_ uiView: ARSCNView, context: Context) {
        if uiView.session !== session { uiView.session = session }
    }
}
