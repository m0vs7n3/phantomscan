import Foundation
import AVFoundation
import SwiftUI
import UIKit

enum CaptureMode: String, CaseIterable, Identifiable {
    case object = "Object"
    case room = "Room"
    var id: String { rawValue }
    var target: Int { self == .object ? 36 : 48 }
    var interval: TimeInterval { self == .object ? 0.68 : 0.85 }
    var title: String { self == .object ? "ORBIT THE OBJECT" : "WALK THE ROOM" }
    var instruction: String {
        self == .object
            ? "Hold the phone about 40–60 cm away, aim at the object, and walk a slow full circle. Keep the whole object in frame. 36 photos are taken automatically."
            : "Walk slowly around the room, panning across walls, corners and furniture. Keep moving at a steady pace. 48 photos are taken automatically."
    }
    var tip: String {
        self == .object
            ? "Good light · textured surface · slow steady orbit · no blur"
            : "Good light · pan slowly · overlap every view by about two-thirds"
    }
}

struct ModelFile: Identifiable, Hashable {
    let url: URL
    let name: String
    let bytes: Int64
    let date: Date
    var id: String { url.path }
}

final class CaptureController: NSObject, ObservableObject, AVCapturePhotoCaptureDelegate {
    @Published var authorized = false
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

    let session = AVCaptureSession()
    private let photoOutput = AVCapturePhotoOutput()
    private let sessionQueue = DispatchQueue(label: "phantomscan.camera.session")
    private let photoQueue = DispatchQueue(label: "phantomscan.camera.photo")
    private var timer: Timer?
    private var awaitingPhoto = false
    private var finishRequested = false
    private var scanFolder: URL?
    private var scanStartedAt: Date?
    private var configured = false

    func requestPermission() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            authorized = true
            configureIfNeeded()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    self.authorized = granted
                    self.permissionDenied = !granted
                    if granted { self.configureIfNeeded() }
                }
            }
        default:
            authorized = false
            permissionDenied = true
        }
    }

    func configureIfNeeded() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if !self.configured {
                self.session.beginConfiguration()
                self.session.sessionPreset = .photo
                if let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                   let input = try? AVCaptureDeviceInput(device: device),
                   self.session.canAddInput(input) {
                    self.session.addInput(input)
                    try? device.lockForConfiguration()
                    if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
                    if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
                    device.unlockForConfiguration()
                }
                if self.session.canAddOutput(self.photoOutput) {
                    self.session.addOutput(self.photoOutput)
                }
                self.photoOutput.maxPhotoQualityPrioritization = .quality
                self.session.commitConfiguration()
                self.configured = true
            }
            if !self.session.isRunning { self.session.startRunning() }
            self.publishReadiness()
        }
    }

    private func publishReadiness() {
        // Must be called on sessionQueue.
        let running = session.isRunning
        let connected = photoOutput.connection(with: .video)?.isActive == true
        DispatchQueue.main.async { [weak self] in
            self?.isRunning = running
            self?.isReady = running && connected
        }
    }

    func startSession() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if !self.session.isRunning { self.session.startRunning() }
            self.publishReadiness()
        }
    }

    func stopSession() {
        timer?.invalidate()
        timer = nil
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if self.session.isRunning { self.session.stopRunning() }
            DispatchQueue.main.async { self.isRunning = false; self.isReady = false }
        }
    }

    func setMode(_ m: CaptureMode) {
        guard !isCapturing else { return }
        mode = m
        targetCount = m.target
    }

    func startCapture() {
        guard authorized, !isCapturing else { return }
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if !self.session.isRunning { self.session.startRunning() }
            let ready = self.session.isRunning && self.photoOutput.connection(with: .video)?.isActive == true
            DispatchQueue.main.async {
                if ready { self.beginCapture() }
                else { self.statusMessage = "Camera is starting. Wait a second and tap again."; self.startSession() }
            }
        }
    }

    private func beginCapture() {
        guard authorized, !isCapturing else { return }
        justFinished = false
        let target = mode.target
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyyMMdd-HHmmss"
        fmt.locale = Locale(identifier: "en_US_POSIX")
        let sid = "\(fmt.string(from: Date()))_\(mode.rawValue.lowercased())"
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let folder = docs.appendingPathComponent("captures3d", isDirectory: true).appendingPathComponent(sid, isDirectory: true)
        let images = folder.appendingPathComponent("images", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
        } catch {
            statusMessage = "Could not create capture folder: \(error.localizedDescription)"
            return
        }
        scanFolder = folder
        scanStartedAt = Date()
        lastSessionID = sid
        lastFolder = folder
        photoCount = 0
        targetCount = target
        awaitingPhoto = false
        finishRequested = false
        isCapturing = true
        statusMessage = mode == .object ? "Orbit slowly around the object. Keep it centred." : "Walk slowly and pan across the room."
        timer?.invalidate()
        let t = Timer(timeInterval: mode.interval, repeats: true) { [weak self] _ in
            self?.timerFired()
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        timerFired()
    }

    private func timerFired() {
        guard isCapturing else { return }
        if awaitingPhoto { return }
        if finishRequested { finishNow(); return }
        capturePhoto()
    }

    private func capturePhoto() {
        guard authorized else { return }
        awaitingPhoto = true
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if !self.session.isRunning { self.session.startRunning() }
            guard self.session.isRunning,
                  let connection = self.photoOutput.connection(with: .video),
                  connection.isActive, connection.isEnabled else {
                DispatchQueue.main.async { [weak self] in
                    self?.awaitingPhoto = false
                    self?.statusMessage = "Camera not ready yet. Hold still a moment."
                }
                return
            }
            let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
            // Default max prioritization is lower; .balanced is always permitted once max is .quality.
            settings.photoQualityPrioritization = .balanced
            self.photoOutput.capturePhoto(with: settings, delegate: self)
        }
    }

    func stopAndSave() {
        guard isCapturing else { return }
        finishRequested = true
        if !awaitingPhoto { finishNow() }
    }

    private func finishNow() {
        guard isCapturing else { return }
        isCapturing = false
        timer?.invalidate()
        timer = nil
        justFinished = true
        let n = photoCount
        statusMessage = n == 0 ? "No photos were saved." : "Saved \(n) photos to Documents/captures3d/\(lastSessionID)."
        if let folder = scanFolder, let started = scanStartedAt {
            let meta: [String: Any] = [
                "app": "PhantomScan 3D 2.0",
                "student": "Murod Olimjonov 230782",
                "sessionID": lastSessionID,
                "mode": mode.rawValue.lowercased(),
                "targetCount": targetCount,
                "photoCount": n,
                "intervalSec": mode.interval,
                "startedAt": ISO8601DateFormatter().string(from: started),
                "finishedAt": ISO8601DateFormatter().string(from: Date()),
                "device": "\(UIDevice.current.model) / iOS \(UIDevice.current.systemVersion)"
            ]
            if let data = try? JSONSerialization.data(withJSONObject: meta, options: [.prettyPrinted, .sortedKeys]) {
                try? data.write(to: folder.appendingPathComponent("capture.json"))
            }
        }
    }

    func discardLast() {
        guard !isCapturing else { return }
        timer?.invalidate(); timer = nil
        if let folder = scanFolder {
            try? FileManager.default.removeItem(at: folder)
        }
        photoCount = 0
        justFinished = false
        lastFolder = nil
        lastSessionID = ""
        statusMessage = "Point the camera, then start capture."
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        guard error == nil, let data = photo.fileDataRepresentation() else {
            DispatchQueue.main.async { self.awaitingPhoto = false }
            return
        }
        DispatchQueue.main.async {
            self.awaitingPhoto = false
            guard self.isCapturing, let folder = self.scanFolder else { return }
            let next = self.photoCount + 1
            let url = folder.appendingPathComponent("images", isDirectory: true).appendingPathComponent(String(format: "%04d.jpg", next))
            do {
                try data.write(to: url, options: .atomic)
                self.photoCount = next
                if self.finishRequested || self.photoCount >= self.targetCount {
                    self.finishNow()
                }
            } catch {
                self.statusMessage = "Photo save failed: \(error.localizedDescription)"
            }
        }
    }
}

struct CameraPreviewView: UIViewRepresentable {
    let session: AVCaptureSession
    func makeUIView(context: Context) -> PreviewUIView {
        let v = PreviewUIView()
        v.backgroundColor = .black
        v.videoPreviewLayer.session = session
        v.videoPreviewLayer.videoGravity = .resizeAspectFill
        return v
    }
    func updateUIView(_ uiView: PreviewUIView, context: Context) {
        if uiView.videoPreviewLayer.session !== session {
            uiView.videoPreviewLayer.session = session
        }
    }
}

final class PreviewUIView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var videoPreviewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
}
