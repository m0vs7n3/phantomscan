import SwiftUI

struct CaptureScreen: View {
    let active: Bool
    @StateObject private var cam = ARCaptureController()
    @ObservedObject private var recon = ReconClient.shared
    @ObservedObject private var fast = FastRecon.shared
    @ObservedObject private var mv = MultiViewRecon.shared

    var body: some View {
        ZStack {
            PS.night.ignoresSafeArea()
            if cam.authorized {
                ARKitPreviewView(session: cam.session).ignoresSafeArea()
            }
            LinearGradient(colors: [Color.black.opacity(0.72), Color.black.opacity(0.08), Color.black.opacity(0.55), Color.black.opacity(0.86)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            VStack(spacing: 0) {
                header
                modePicker
                Spacer(minLength: 0)
                if cam.authorized {
                    ReticleView(mode: cam.mode, active: cam.isCapturing, progress: progress)
                        .frame(maxWidth: 360)
                        .padding(.horizontal, 30)
                }
                Spacer(minLength: 0)
                bottomPanel
            }

            if cam.permissionDenied || !cam.authorized {
                permissionCard
            }
        }
        .onAppear {
            if active { cam.startSession() }
        }
        .onChange(of: active) { _, on in
            if on { cam.startSession() } else { cam.stopSession() }
        }
        .onDisappear { cam.stopSession() }
        .onChange(of: cam.isCapturing) { _, capturing in
            if capturing { recon.lastSavedName = nil; recon.error = nil; fast.lastModelName = nil; fast.error = nil; mv.lastModelName = nil; mv.error = nil }
        }
    }

    private var progress: Double {
        guard cam.targetCount > 0 else { return 0 }
        return min(1, Double(cam.photoCount) / Double(cam.targetCount))
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text("PHANTOMSCAN 3D")
                    .font(.system(size: 21, weight: .black, design: .monospaced))
                    .foregroundStyle(PS.paper)
                    .tracking(1.2)
                Text("LiDAR-free object & room capture · 230782")
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(PS.paper.opacity(0.68))
            }
            Spacer()
            HStack(spacing: 6) {
                Circle().fill(cam.isCapturing ? PS.orange : (cam.isReady ? Color(hex: 0x4ADE80) : Color(hex: 0xF5A524))).frame(width: 7, height: 7)
                Text(cam.isCapturing ? "CAPTURING" : (cam.isReady ? "CAMERA READY" : "STARTING CAMERA"))
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(PS.paper)
                    .tracking(0.8)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color.black.opacity(0.45))
            .overlay(Rectangle().stroke(PS.paper.opacity(0.2), lineWidth: 1))
        }
        .padding(.horizontal, 18)
        .padding(.top, 10)
    }

    private var modePicker: some View {
        HStack(spacing: 1) {
            ForEach(CaptureMode.allCases) { m in
                Button {
                    cam.setMode(m)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(m == .object ? "OBJECT" : "ROOM")
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .tracking(1.2)
                        Text(m == .object ? "orbit one thing" : "walk a space")
                            .font(.system(size: 10.5, weight: .medium))
                            .opacity(0.72)
                    }
                    .foregroundStyle(cam.mode == m ? PS.ink : PS.paper.opacity(0.72))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(cam.mode == m ? PS.paper : Color.black.opacity(0.38))
                }
                .disabled(cam.isCapturing)
            }
        }
        .overlay(Rectangle().stroke(PS.paper.opacity(0.2), lineWidth: 1))
        .padding(.horizontal, 18)
        .padding(.top, 14)
        .opacity(cam.isCapturing ? 0.55 : 1)
    }

    private var bottomPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle().fill(PS.orange).frame(height: 3)
            HStack(alignment: .firstTextBaseline) {
                Text(cam.justFinished ? "CAPTURE SAVED" : cam.mode.title)
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundStyle(PS.orange)
                    .tracking(1.1)
                Spacer()
                Text(String(format: "%02d / %02d", cam.photoCount, cam.targetCount))
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .foregroundStyle(PS.paper)
            }
            .padding(.top, 12)

            if cam.justFinished {
                savedView
            } else {
                Text(cam.mode.instruction)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(PS.paper.opacity(0.85))
                    .lineSpacing(2)
                    .padding(.top, 6)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(PS.paper.opacity(0.14)).frame(height: 4)
                        Rectangle().fill(PS.orange).frame(width: max(4, geo.size.width * progress), height: 4)
                    }
                }
                .frame(height: 4)
                .padding(.top, 10)
                HStack {
                    Text(cam.mode.tip)
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(PS.paper.opacity(0.52))
                    Spacer()
                }
                .padding(.top, 7)
                Text(cam.statusMessage)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(PS.paper.opacity(0.72))
                    .padding(.top, 6)
                    .lineLimit(2)

                Button {
                    if cam.isCapturing { cam.stopAndSave() } else { cam.startCapture() }
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: cam.isCapturing ? "stop.fill" : "camera.fill")
                        Text(cam.isCapturing ? "STOP & SAVE  ·  \(cam.photoCount) PHOTOS" : "START CAPTURE  ·  \(cam.mode.target) PHOTOS")
                    }
                    .font(.system(size: 14, weight: .bold, design: .monospaced))
                    .foregroundStyle(cam.isCapturing ? PS.paper : Color(hex: 0x160A05))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(cam.isCapturing ? Color(hex: 0x2A333D) : PS.orange)
                    .overlay(Rectangle().stroke(cam.isCapturing ? PS.paper.opacity(0.22) : Color.clear, lineWidth: 1))
                }
                .padding(.top, 12)
                .padding(.bottom, 8)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 4)
        .background(Color(hex: 0x0A1017).opacity(0.93))
        .overlay(alignment: .top) { Rectangle().fill(PS.paper.opacity(0.12)).frame(height: 1) }
    }

    private var savedView: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("\(cam.photoCount) photos are in Documents/captures3d/\(cam.lastSessionID).")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(PS.paper.opacity(0.8))

            if fast.isBusy {
                HStack(spacing: 10) {
                    ProgressView().tint(Color(hex: 0x4ADE80))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("FAST 3D · ON DEVICE")
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(Color(hex: 0x4ADE80))
                        Text(fast.status.isEmpty ? "Running CoreML depth…" : fast.status)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(PS.paper.opacity(0.8))
                    }
                }
                .padding(.vertical, 4)
            } else if let fname = fast.lastModelName {
                Text(String(format: "ON-DEVICE 3D SAVED IN %.2f s · %@.scn", fast.elapsed, fname))
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color(hex: 0x4ADE80))
                    .lineLimit(2)
            }

            if mv.isBusy {
                HStack(spacing: 10) {
                    ProgressView().tint(Color(hex: 0x4ADE80))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("MULTI-VIEW 3D · ON DEVICE")
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(Color(hex: 0x4ADE80))
                        Text(mv.status.isEmpty ? "Fusing ARKit poses + depth…" : mv.status)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(PS.paper.opacity(0.8))
                    }
                }
                .padding(.vertical, 4)
            } else if let mname = mv.lastModelName {
                Text(String(format: "MULTI-VIEW 3D SAVED IN %.2f s · %@.scn", mv.elapsed, mname))
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color(hex: 0x4ADE80))
                    .lineLimit(2)
            }

            if recon.isBusy {
                HStack(spacing: 10) {
                    ProgressView().tint(PS.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("HIGH-DETAIL ON MAC…")
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(PS.orange)
                        Text(recon.status.isEmpty ? "Sending photos to the Mac server… 60–120 s." : "\(recon.status) 60–120 s on the Mac.")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(PS.paper.opacity(0.8))
                    }
                }
                .padding(.vertical, 4)
            } else if let saved = recon.lastSavedName, recon.error == nil {
                Text("PHOTOGRAMMETRY MODEL SAVED: \(saved).usdz")
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color(hex: 0x4ADE80))
                    .lineLimit(2)
            }

            if let err = mv.error {
                Text("Multi-view: \(err)")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color(hex: 0xFF8A80))
            }
            if let err = fast.error {
                Text("Fast 3D: \(err)")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color(hex: 0xFF8A80))
            }
            if let err = recon.error {
                Text(err)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color(hex: 0xFF8A80))
                    .lineSpacing(2)
            }

            if fast.lastModelName != nil || recon.lastSavedName != nil || mv.lastModelName != nil {
                Button {
                    NotificationCenter.default.post(name: .openModels, object: nil)
                } label: {
                    Text("OPEN MODELS · ORBIT NEW 3D MODEL")
                        .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(Color(hex: 0x160A05))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(Color(hex: 0x4ADE80))
                }
            }

            if !fast.isBusy && !recon.isBusy && !mv.isBusy {
                Button {
                    guard let folder = cam.lastFolder else { return }
                    mv.reconstruct(folder: folder, sessionID: cam.lastSessionID, maxFrames: 9, step: 10) { _ in }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "cube.transparent.fill")
                        Text("MULTI-VIEW 3D · ON DEVICE · UNDER 10 s")
                    }
                    .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(PS.paper)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(Color(hex: 0x1C7C7A))
                }
                Button {
                    guard let folder = cam.lastFolder else { return }
                    fast.reconstruct(folder: folder, sessionID: cam.lastSessionID) { _ in }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "bolt.fill")
                        Text("FAST 3D · ON DEVICE · UNDER 10 s")
                    }
                    .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color(hex: 0x160A05))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(Color(hex: 0x4ADE80))
                }
                Button {
                    guard let folder = cam.lastFolder else { return }
                    recon.reconstruct(folder: folder, sessionID: cam.lastSessionID, fallbackName: "object_\(Int(Date().timeIntervalSince1970))", detail: "medium") { _ in }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "cube.transparent")
                        Text("HIGH-DETAIL · MAC PHOTOGRAMMETRY · ~90 s")
                    }
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color(hex: 0x160A05))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(PS.orange)
                }
            }

            if !fast.isBusy && !recon.isBusy && !mv.isBusy {
                HStack(spacing: 10) {
                    Button {
                        cam.discardLast()
                        recon.lastSavedName = nil; recon.error = nil
                        fast.lastModelName = nil; fast.error = nil
                        mv.lastModelName = nil; mv.error = nil
                    } label: {
                        Text("DISCARD")
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(PS.paper.opacity(0.7))
                            .frame(width: 100)
                            .padding(.vertical, 12)
                            .overlay(Rectangle().stroke(PS.paper.opacity(0.22), lineWidth: 1))
                    }
                    Button {
                        recon.lastSavedName = nil; recon.error = nil
                        fast.lastModelName = nil; fast.error = nil
                        mv.lastModelName = nil; mv.error = nil
                        cam.justFinished = false
                        cam.photoCount = 0
                        cam.startCapture()
                    } label: {
                        Text("NEW CAPTURE")
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(PS.paper)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Color(hex: 0x2A333D))
                            .overlay(Rectangle().stroke(PS.paper.opacity(0.22), lineWidth: 1))
                    }
                }
            }
        }
    }

    private var permissionCard: some View {
        VStack(spacing: 12) {
            Image(systemName: "camera.viewfinder")
                .font(.system(size: 36, weight: .medium))
                .foregroundStyle(PS.orange)
            Text(cam.permissionDenied ? "CAMERA ACCESS NEEDED" : "STARTING CAMERA")
                .font(.system(size: 14, weight: .bold, design: .monospaced))
                .foregroundStyle(PS.paper)
                .tracking(1.0)
            Text(cam.permissionDenied ? "Allow Camera for PhantomScan 3D in Settings. All photos stay on this phone." : "Waiting for the rear camera…")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(PS.paper.opacity(0.7))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 34)
            if cam.permissionDenied {
                Button("OPEN SETTINGS") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundStyle(Color(hex: 0x160A05))
                .padding(.horizontal, 18).padding(.vertical, 12)
                .background(PS.orange)
            }
        }
        .padding(24)
        .background(PS.panel)
        .overlay(Rectangle().stroke(PS.paper.opacity(0.18), lineWidth: 1))
        .padding(.horizontal, 30)
    }
}

struct ReticleView: View {
    let mode: CaptureMode
    let active: Bool
    let progress: Double

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            ZStack {
                if mode == .object {
                    Circle()
                        .stroke(PS.paper.opacity(0.22), style: StrokeStyle(lineWidth: 2, dash: [4, 7]))
                        .frame(width: side, height: side)
                    Circle()
                        .trim(from: 0, to: max(0.004, progress))
                        .stroke(PS.orange, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .frame(width: side, height: side)
                    RoundedRectangle(cornerRadius: 4)
                        .stroke(PS.paper.opacity(0.72), lineWidth: 1.5)
                        .frame(width: side * 0.56, height: side * 0.56)
                    cornerBrackets(side: side * 0.56)
                    VStack(spacing: 4) {
                        Text(active ? "ORBIT SLOWLY" : "FIT THE OBJECT INSIDE")
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(PS.paper)
                            .tracking(1.1)
                        Text(active ? "keep it centred · steady pace" : "hold 40–60 cm away")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(PS.paper.opacity(0.72))
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Color.black.opacity(0.45))
                    .offset(y: side * 0.5 + 26)
                } else {
                    // room mode: level corridor guide
                    ZStack {
                        RoundedRectangle(cornerRadius: 2)
                            .stroke(PS.paper.opacity(0.55), style: StrokeStyle(lineWidth: 1.5, dash: [10, 8]))
                            .frame(height: 96)
                        Rectangle().fill(PS.orange).frame(width: 46, height: 2)
                        HStack {
                            Image(systemName: "chevron.left").font(.system(size: 18, weight: .semibold))
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 18, weight: .semibold))
                        }
                        .foregroundStyle(PS.paper.opacity(0.65))
                        .padding(.horizontal, 26)
                    }
                    .frame(height: 110)
                    VStack(spacing: 4) {
                        Text(active ? "PAN SLOWLY" : "SWEEP ACROSS THE ROOM")
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(PS.paper)
                            .tracking(1.1)
                        Text(active ? "overlap every view by two-thirds" : "keep moving, steady pace")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(PS.paper.opacity(0.72))
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Color.black.opacity(0.45))
                    .offset(y: 86)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private func cornerBrackets(side: CGFloat) -> some View {
        ZStack {
            ForEach(0..<4, id: \.self) { i in
                Path { p in
                    let w = side / 2, h = side / 2
                    let sx: CGFloat = (i == 0 || i == 3) ? -1 : 1
                    let sy: CGFloat = (i < 2) ? -1 : 1
                    let cx = sx * w, cy = sy * h
                    let len: CGFloat = 20
                    p.move(to: CGPoint(x: cx - sx * len, y: cy))
                    p.addLine(to: CGPoint(x: cx, y: cy))
                    p.addLine(to: CGPoint(x: cx, y: cy - sy * len))
                }
                .stroke(PS.orange, style: StrokeStyle(lineWidth: 3.5, lineCap: .square))
            }
        }
        .frame(width: side, height: side)
    }
}
