import SwiftUI

@main
struct PhantomScanApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
                .preferredColorScheme(.dark)
        }
    }
}

struct RootView: View {
    @State private var tab: Int
    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        for sub in ["models", "captures3d"] {
            try? FileManager.default.createDirectory(at: docs.appendingPathComponent(sub, isDirectory: true), withIntermediateDirectories: true)
        }
        _tab = State(initialValue: ProcessInfo.processInfo.arguments.contains("-models") ? 1 : 0)
    }
    var body: some View {
        TabView(selection: $tab) {
            CaptureScreen()
                .tabItem { Label("Scan", systemImage: "camera.viewfinder") }
                .tag(0)
            ModelsScreen()
                .tabItem { Label("Models", systemImage: "cube.transparent") }
                .tag(1)
        }
        .tint(PS.orange)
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
