// PhantomScan Photogrammetry CLI — Apple RealityKit Object Capture on macOS.
// Usage: phantommesh <images-dir> <output.usdz> [detail: preview|reduced|medium|full|raw] [ordering: unordered|sequential] [sensitivity: normal|high]
import Foundation
import RealityKit

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(("[phantommesh] ERROR: " + message + "\n").data(using: .utf8)!)
    exit(1)
}

let args = CommandLine.arguments
guard args.count >= 3 else {
    fail("usage: phantommesh <images-dir> <output.usdz> [detail] [ordering] [sensitivity]")
}
guard PhotogrammetrySession.isSupported else {
    fail("Object Capture is not supported on this Mac (needs Apple Silicon / ray-tracing GPU).")
}
let inputURL = URL(fileURLWithPath: args[1], isDirectory: true)
let outputURL = URL(fileURLWithPath: args[2])
let detailName = args.count > 3 ? args[3] : "medium"
let orderingName = args.count > 4 ? args[4] : "unordered"
let sensitivityName = args.count > 5 ? args[5] : "normal"

let detail: PhotogrammetrySession.Request.Detail
switch detailName {
case "preview": detail = .preview
case "reduced": detail = .reduced
case "medium": detail = .medium
case "full": detail = .full
case "raw": detail = .raw
default: fail("unknown detail \(detailName)")
}

var config = PhotogrammetrySession.Configuration()
config.sampleOrdering = orderingName == "sequential" ? .sequential : .unordered
config.featureSensitivity = sensitivityName == "high" ? .high : .normal

let images = (try? FileManager.default.contentsOfDirectory(at: inputURL, includingPropertiesForKeys: nil))?.filter {
    ["jpg", "jpeg", "heic", "png"].contains($0.pathExtension.lowercased())
} ?? []
guard !images.isEmpty else { fail("no images (jpg/jpeg/heic/png) found in \(inputURL.path)") }
try? FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
if FileManager.default.fileExists(atPath: outputURL.path) { try? FileManager.default.removeItem(at: outputURL) }

let session: PhotogrammetrySession
do {
    session = try PhotogrammetrySession(input: inputURL, configuration: config)
} catch {
    fail("could not create session: \(error)")
}

print("[phantommesh] input=\(inputURL.path) images=\(images.count) detail=\(detailName) ordering=\(orderingName) sensitivity=\(sensitivityName)")
print("[phantommesh] output=\(outputURL.path)")

let waiter = Task {
    do {
        for try await out in session.outputs {
            switch out {
            case .inputComplete:
                print("[phantommesh] input ingestion complete")
            case .requestProgress(_, let fraction):
                let pct = Int((fraction * 100).rounded())
                if pct % 5 == 0 { print("[phantommesh] progress \(pct)%") }
            case .requestProgressInfo(_, let info):
                _ = info
            case .requestComplete(_, let result):
                if case .modelFile(let url) = result { print("[phantommesh] model file ready: \(url.path)") }
            case .requestError(_, let error):
                fail("request error: \(error)")
            case .processingComplete:
                print("[phantommesh] processing complete")
                exit(0)
            case .invalidSample(let id, let reason):
                print("[phantommesh] invalid sample \(id): \(reason)")
            case .skippedSample(let id):
                print("[phantommesh] skipped sample \(id)")
            case .automaticDownsampling:
                print("[phantommesh] automatic downsampling applied")
            case .processingCancelled:
                fail("processing cancelled")
            case .stitchingIncomplete:
                print("[phantommesh] stitching incomplete")
            @unknown default:
                break
            }
        }
    } catch {
        fail("output stream error: \(error)")
    }
}

do {
    try session.process(requests: [.modelFile(url: outputURL, detail: detail)])
} catch {
    fail("process() failed: \(error)")
}
withExtendedLifetime((session, waiter)) {
    RunLoop.main.run()
}
