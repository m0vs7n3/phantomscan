import SwiftUI
import QuickLook
import SceneKit
import UniformTypeIdentifiers

struct ModelsScreen: View {
    @State private var models: [ModelFile] = []
    @State private var preview: ModelFile?
    @State private var showImporter = false
    @State private var banner: String?
    @AppStorage(ReconClient.serverKey) private var serverURL = ReconClient.defaultServer

    var body: some View {
        ZStack {
            PS.night.ignoresSafeArea()
            VStack(spacing: 0) {
                header
                if models.isEmpty {
                    emptyState
                } else {
                    ScrollView {
                        VStack(spacing: 10) {
                            ForEach(models) { m in
                                Button { preview = m } label: { modelCard(m) }
                                    .buttonStyle(.plain)
                            }
                            Text("Models live in Documents/models on this phone. Tap a card to orbit it in 3D. New reconstructions arrive here after the Mac server returns a USDZ.")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(PS.paper.opacity(0.5))
                                .lineSpacing(2)
                                .padding(.top, 8)
                                .padding(.horizontal, 4)
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 10)
                        .padding(.bottom, 16)
                    }
                }
                serverFooter
            }
        }
        .onAppear {
            reload()
            if ProcessInfo.processInfo.arguments.contains("-preview"), let first = models.first, preview == nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { preview = first }
            }
        }
        .fullScreenCover(item: $preview) { m in
            ModelViewerScreen(model: m)
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [UTType(filenameExtension: "usdz") ?? .data], allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls):
                guard let src = urls.first else { return }
                let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                let dir = docs.appendingPathComponent("models", isDirectory: true)
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let dst = dir.appendingPathComponent(src.lastPathComponent)
                let scoped = src.startAccessingSecurityScopedResource()
                defer { if scoped { src.stopAccessingSecurityScopedResource() } }
                do {
                    if FileManager.default.fileExists(atPath: dst.path) { try FileManager.default.removeItem(at: dst) }
                    try FileManager.default.copyItem(at: src, to: dst)
                    banner = "Imported \(dst.lastPathComponent)"
                    reload()
                } catch {
                    banner = "Import failed: \(error.localizedDescription)"
                }
            case .failure(let error):
                banner = "Import failed: \(error.localizedDescription)"
            }
        }
    }

    private var header: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("3D MODELS")
                        .font(.system(size: 24, weight: .black, design: .monospaced))
                        .foregroundStyle(PS.paper)
                        .tracking(1.0)
                    Text("Textured meshes · orbit, pinch, inspect")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(PS.paper.opacity(0.62))
                }
                Spacer()
                Button {
                    showImporter = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "plus")
                        Text("IMPORT")
                    }
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color(hex: 0x160A05))
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .background(PS.orange)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)
            .padding(.bottom, 12)
            Rectangle().fill(PS.paper.opacity(0.14)).frame(height: 1)
            if let banner {
                HStack {
                    Text(banner)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(PS.paper.opacity(0.85))
                    Spacer()
                    Button("OK") { self.banner = nil }
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(PS.orange)
                }
                .padding(.horizontal, 18).padding(.vertical, 8)
                .background(PS.panel)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Spacer()
            ZStack {
                RoundedRectangle(cornerRadius: 2)
                    .stroke(PS.paper.opacity(0.2), style: StrokeStyle(lineWidth: 1, dash: [5, 5]))
                    .frame(width: 210, height: 210)
                Image(systemName: "cube.transparent")
                    .font(.system(size: 72, weight: .ultraLight))
                    .foregroundStyle(PS.orange)
            }
            Text("NO 3D MODELS YET")
                .font(.system(size: 15, weight: .bold, design: .monospaced))
                .foregroundStyle(PS.paper)
                .tracking(1.1)
            Text("1 · Scan 36 photos of an object in the Scan tab.\n2 · Pull the photos to the Mac and run phantommesh.\n3 · Push the USDZ to Documents/models or tap IMPORT.")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(PS.paper.opacity(0.68))
                .multilineTextAlignment(.center)
                .lineSpacing(4)
                .padding(.horizontal, 22)
            Spacer()
        }
    }

    private func modelCard(_ m: ModelFile) -> some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 4)
                    .fill(LinearGradient(colors: [Color(hex: 0x223140), Color(hex: 0x111922)], startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(systemName: "cube.fill")
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(PS.orange)
            }
            .frame(width: 68, height: 68)
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(PS.paper.opacity(0.12), lineWidth: 1))
            VStack(alignment: .leading, spacing: 5) {
                Text(m.name)
                    .font(.system(size: 14, weight: .bold, design: .monospaced))
                    .foregroundStyle(PS.paper)
                    .lineLimit(1)
                Text("\(m.url.pathExtension.uppercased())\(m.url.pathExtension.lowercased() == "scn" ? " · FAST ON-DEVICE" : "") · \(ByteCountFormatter.string(fromByteCount: m.bytes, countStyle: .file)) · \(m.date.formatted(date: .abbreviated, time: .shortened))")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(PS.paper.opacity(0.55))
                Text("TAP TO VIEW IN 3D")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(PS.orange)
                    .tracking(1.0)
                    .padding(.top, 2)
            }
            Spacer()
            Image(systemName: "arrow.up.right")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(PS.paper.opacity(0.5))
        }
        .padding(12)
        .background(PS.panel)
        .overlay(Rectangle().stroke(PS.paper.opacity(0.13), lineWidth: 1))
    }

    private var serverFooter: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("MAC RECONSTRUCTION SERVER")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(PS.orange)
                    .tracking(1.0)
                Spacer()
                Text("RECONSTRUCT IN SCAN TAB")
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(PS.paper.opacity(0.45))
            }
            TextField("http://192.168.100.122:8765", text: $serverURL)
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundStyle(PS.paper)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .padding(.horizontal, 10)
                .padding(.vertical, 9)
                .background(PS.panel)
                .overlay(Rectangle().stroke(PS.paper.opacity(0.18), lineWidth: 1))
            Text("After a capture, tap RECONSTRUCT 3D on the Scan tab. This phone has no LiDAR, so Apple's on-device photogrammetry is unavailable; the Mac server does the reconstruction over local Wi-Fi.")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(PS.paper.opacity(0.5))
                .lineSpacing(2)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color(hex: 0x0A1017))
        .overlay(alignment: .top) { Rectangle().fill(PS.paper.opacity(0.12)).frame(height: 1) }
    }

    private func reload() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("models", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let urls = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey])) ?? []
        models = urls.filter { ["usdz", "scn"].contains($0.pathExtension.lowercased()) }.compactMap { url in
            let vals = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            return ModelFile(url: url, name: url.lastPathComponent, bytes: Int64(vals?.fileSize ?? 0), date: vals?.contentModificationDate ?? Date())
        }.sorted { $0.date > $1.date }
    }
}

struct ModelViewerScreen: View {
    let model: ModelFile
    @Environment(\.dismiss) private var dismiss
    @State private var wireframe = false
    @State private var autoRotate = true

    var body: some View {
        ZStack {
            PS.night.ignoresSafeArea()
            ModelSceneView(url: model.url, wireframe: wireframe, autoRotate: autoRotate)
                .ignoresSafeArea()
            VStack(spacing: 0) {
                HStack(alignment: .center) {
                    Button { dismiss() } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "chevron.left")
                            Text("MODELS")
                        }
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundStyle(PS.paper)
                        .padding(.horizontal, 12).padding(.vertical, 10)
                        .background(Color.black.opacity(0.55))
                        .overlay(Rectangle().stroke(PS.paper.opacity(0.2), lineWidth: 1))
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(model.name)
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(PS.paper)
                            .lineLimit(1)
                        Text("\(model.url.pathExtension.uppercased()) · \(ByteCountFormatter.string(fromByteCount: model.bytes, countStyle: .file))")
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(PS.paper.opacity(0.55))
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                Spacer()
                HStack(spacing: 8) {
                    viewerButton(autoRotate ? "AUTO-ROTATE ON" : "AUTO-ROTATE OFF", active: autoRotate) { autoRotate.toggle() }
                    viewerButton(wireframe ? "WIREFRAME ON" : "WIREFRAME", active: wireframe) { wireframe.toggle() }
                    if model.url.pathExtension.lowercased() == "usdz" { viewerButton("AR QUICK LOOK", active: false) { quickLook = true } }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 10)
            }
            if let err = loadError {
                Text(err)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(PS.paper.opacity(0.7))
                    .multilineTextAlignment(.center)
                    .padding(20)
            }
            if quickLook {
                QuickLookView(url: model.url).ignoresSafeArea()
                    .overlay(alignment: .topTrailing) {
                        Button("CLOSE") { quickLook = false }
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(Color(hex: 0x160A05))
                            .padding(.horizontal, 12).padding(.vertical, 9)
                            .background(PS.orange)
                            .padding(16)
                    }
            }
        }
        .onAppear { loadError = ModelSceneProbe.check(model.url) }
    }

    @State private var quickLook = false
    @State private var loadError: String?

    private func viewerButton(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(active ? Color(hex: 0x160A05) : PS.paper)
                .padding(.horizontal, 11).padding(.vertical, 11)
                .frame(maxWidth: .infinity)
                .background(active ? PS.orange : Color.black.opacity(0.55))
                .overlay(Rectangle().stroke(active ? Color.clear : PS.paper.opacity(0.22), lineWidth: 1))
        }
    }
}

enum ModelSceneProbe {
    static func check(_ url: URL) -> String? {
        do {
            let scene = try SCNScene(url: url, options: [.checkConsistency: true])
            return scene.rootNode.childNodes.isEmpty ? "The USDZ has no geometry nodes." : nil
        } catch {
            return "Could not load USDZ: \(error.localizedDescription)"
        }
    }
}

struct ModelSceneView: UIViewRepresentable {
    let url: URL
    let wireframe: Bool
    let autoRotate: Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.backgroundColor = UIColor(red: 0.03, green: 0.05, blue: 0.07, alpha: 1)
        view.allowsCameraControl = true
        view.autoenablesDefaultLighting = true
        view.antialiasingMode = .multisampling4X
        view.defaultCameraController.interactionMode = .orbitTurntable
        view.defaultCameraController.inertiaEnabled = true
        view.defaultCameraController.maximumVerticalAngle = 85
        view.defaultCameraController.minimumVerticalAngle = -85
        if let scene = try? SCNScene(url: url, options: [.checkConsistency: true]) {
            view.scene = scene
            applyMaterial(scene: scene, wireframe: wireframe)
            frameScene(scene: scene, in: view)
            context.coordinator.attach(view: view, wireframe: wireframe, autoRotate: autoRotate)
        }
        return view
    }

    func updateUIView(_ uiView: SCNView, context: Context) {
        if let scene = uiView.scene {
            applyMaterial(scene: scene, wireframe: wireframe)
        }
        context.coordinator.wireframe = wireframe
        context.coordinator.autoRotate = autoRotate
    }

    static func dismantleUIView(_ uiView: SCNView, coordinator: Coordinator) {
        coordinator.timer?.invalidate()
    }

    private func applyMaterial(scene: SCNScene, wireframe: Bool) {
        scene.rootNode.enumerateChildNodes { node, _ in
            if node.light == nil {
                node.geometry?.materials.forEach { mat in
                    mat.isDoubleSided = true
                    mat.fillMode = wireframe ? .lines : .fill
                }
            }
        }
    }

    private func frameScene(scene: SCNScene, in view: SCNView) {
        var lo = SCNVector3(1e9, 1e9, 1e9)
        var hi = SCNVector3(-1e9, -1e9, -1e9)
        var found = false
        scene.rootNode.enumerateChildNodes { node, _ in
            guard let geometry = node.geometry else { return }
            let (bmin, bmax) = geometry.boundingBox
            for x in [bmin.x, bmax.x] {
                for y in [bmin.y, bmax.y] {
                    for z in [bmin.z, bmax.z] {
                        let p = node.convertPosition(SCNVector3(x, y, z), to: nil)
                        lo.x = min(lo.x, p.x); lo.y = min(lo.y, p.y); lo.z = min(lo.z, p.z)
                        hi.x = max(hi.x, p.x); hi.y = max(hi.y, p.y); hi.z = max(hi.z, p.z)
                        found = true
                    }
                }
            }
        }
        guard found else { return }
        let center = SCNVector3((lo.x + hi.x) / 2, (lo.y + hi.y) / 2, (lo.z + hi.z) / 2)
        let radius = max(0.02, 0.5 * sqrt(pow(hi.x - lo.x, 2) + pow(hi.y - lo.y, 2) + pow(hi.z - lo.z, 2)))
        let camNode = SCNNode()
        let cam = SCNCamera()
        cam.fieldOfView = 34
        cam.zNear = Double(radius * 0.05)
        cam.zFar = Double(radius * 40)
        camNode.camera = cam
        camNode.position = SCNVector3(center.x + radius * 1.8, center.y + radius * 1.4, center.z + radius * 6.8)
        camNode.look(at: center)
        scene.rootNode.addChildNode(camNode)
        view.pointOfView = camNode
        view.defaultCameraController.target = center
        view.defaultCameraController.maximumVerticalAngle = 85
        view.defaultCameraController.minimumVerticalAngle = -85
    }

    final class Coordinator {
        weak var view: SCNView?
        var timer: Timer?
        var autoRotate = true
        var wireframe = false
        private weak var rotatingNode: SCNNode?

        func attach(view: SCNView, wireframe: Bool, autoRotate: Bool) {
            self.view = view
            self.wireframe = wireframe
            self.autoRotate = autoRotate
            rotatingNode = view.scene?.rootNode.childNodes.first { node in
                var found = false
                node.enumerateChildNodes { child, stop in
                    if child.geometry != nil { found = true; stop.pointee = true }
                }
                return found
            }
            timer?.invalidate()
            timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
                guard let self, self.autoRotate, let node = self.rotatingNode else { return }
                node.eulerAngles.y += 0.0045
            }
            RunLoop.main.add(timer!, forMode: .common)
        }
    }
}

struct QuickLookView: UIViewControllerRepresentable {
    let url: URL
    func makeCoordinator() -> Coordinator { Coordinator(url: url) }
    func makeUIViewController(context: Context) -> QLPreviewController {
        let vc = QLPreviewController()
        vc.dataSource = context.coordinator
        return vc
    }
    func updateUIViewController(_ uiViewController: QLPreviewController, context: Context) {}

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        let url: URL
        init(url: URL) { self.url = url }
        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
            url as NSURL
        }
    }
}
