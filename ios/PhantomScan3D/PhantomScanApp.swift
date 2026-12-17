import SwiftUI
import RealityKit

@main
struct PhantomScanApp: App {
    var body: some SwiftUI.Scene {
        WindowGroup {
            RootView()
                .preferredColorScheme(.dark)
        }
    }
}

extension Notification.Name { static let openModels = Notification.Name("phantomscan.openModels") }

struct RootView: View {
    @State private var tab: Int
    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        for sub in ["models", "captures3d"] {
            try? FileManager.default.createDirectory(at: docs.appendingPathComponent(sub, isDirectory: true), withIntermediateDirectories: true)
        }
        _tab = State(initialValue: ProcessInfo.processInfo.arguments.contains("-models") ? 1 : 0)
        if ProcessInfo.processInfo.arguments.contains("-probe") {
            print("PS3D_PROBE PhotogrammetrySession.isSupported=\(PhotogrammetrySession.isSupported) model=\(UIDevice.current.model) ios=\(UIDevice.current.systemVersion)")
        }
        if ProcessInfo.processInfo.arguments.contains("-fastmvtest") {
            let folder = docs.appendingPathComponent("captures3d/testsession", isDirectory: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                MultiViewRecon.shared.reconstruct(folder: folder, sessionID: "testsession", maxFrames: 9, step: 10) { result in
                    let line: String
                    switch result {
                    case .success(let name): line = "success name=\(name) elapsed=\(MultiViewRecon.shared.elapsed)\n"
                    case .failure(let err): line = "failure err=\(err)\n"
                    }
                    try? line.write(to: docs.appendingPathComponent("fastmvtest_result.txt"), atomically: true, encoding: .utf8)
                    print("FASTMVTEST " + line)
                }
            }
        }
        if ProcessInfo.processInfo.arguments.contains("-fasttest") {
            let folder = docs.appendingPathComponent("captures3d/testsession", isDirectory: true)
            let t0 = Date()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                FastRecon.shared.reconstruct(folder: folder, sessionID: "testsession") { result in
                    switch result {
                    case .success(let name):
                        let line = "success name=\(name) elapsed=\(FastRecon.shared.elapsed) wall=\(Date().timeIntervalSince(t0))\n"
                        try? line.write(to: docs.appendingPathComponent("fasttest_result.txt"), atomically: true, encoding: .utf8)
                        print("FASTRECON_TEST " + line)
                    case .failure(let err):
                        let line = "failure err=\(err)\n"
                        try? line.write(to: docs.appendingPathComponent("fasttest_result.txt"), atomically: true, encoding: .utf8)
                        print("FASTRECON_TEST " + line)
                    }
                }
            }
        }
    }
    var body: some View {
        TabView(selection: $tab) {
            CaptureScreen(active: tab == 0)
                .tabItem { Label("Scan", systemImage: "camera.viewfinder") }
                .tag(0)
            ModelsScreen()
                .tabItem { Label("Models", systemImage: "cube.transparent") }
                .tag(1)
        }
        .tint(PS.orange)
        .onReceive(NotificationCenter.default.publisher(for: .openModels)) { _ in tab = 1 }
    }
}

enum PS {
    static let ink = Color(hex: 0x101820)
    static let night = Color(hex: 0x070B10)
    static let panel = Color(hex: 0x0D141C)
    static let paper = Color(hex: 0xF2EDE2)
    static let orange = Color(hex: 0xE86833)
    static let teal = Color(hex: 0x1C7C7A)
    static let muted = Color(hex: 0x7D8792)
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255.0,
                  green: Double((hex >> 8) & 0xFF) / 255.0,
                  blue: Double(hex & 0xFF) / 255.0,
                  opacity: alpha)
    }
}
