import Foundation
import SwiftUI

final class ReconClient: ObservableObject {
    static let shared = ReconClient()

    static let defaultServer = "http://192.168.100.122:8765"
    static let serverKey = "phantomscan.serverURL"

    @Published var activeSession: String?
    @Published var status: String = ""
    @Published var error: String?
    @Published var lastSavedName: String?

    var serverURLString: String {
        get { UserDefaults.standard.string(forKey: Self.serverKey) ?? Self.defaultServer }
        set { UserDefaults.standard.set(newValue, forKey: Self.serverKey) }
    }

    var isBusy: Bool { activeSession != nil }

    func reconstruct(folder: URL, sessionID: String, fallbackName: String, detail: String = "medium", completion: @escaping (Result<String, Error>) -> Void) {
        guard !isBusy else { return }
        DispatchQueue.main.async {
            self.activeSession = sessionID
            self.status = "Sending \(self.imageCount(folder)) photos to Mac…"
            self.error = nil
        }
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let name = self.makeModelName(preferred: sessionID, fallback: fallbackName)
                let imagesURL = folder.appendingPathComponent("images", isDirectory: true)
                let fileURLs = try FileManager.default.contentsOfDirectory(at: imagesURL, includingPropertiesForKeys: nil)
                    .filter { ["jpg", "jpeg", "heic", "png"].contains($0.pathExtension.lowercased()) }
                    .sorted { $0.lastPathComponent < $1.lastPathComponent }
                guard !fileURLs.isEmpty else { throw ReconError.noImages }
                var payload = Data()
                for url in fileURLs {
                    let data = try Data(contentsOf: url)
                    var len = UInt64(data.count).bigEndian
                    withUnsafeBytes(of: &len) { payload.append(contentsOf: $0) }
                    payload.append(data)
                }
                guard let base = URL(string: self.serverURLString.trimmingCharacters(in: .whitespacesAndNewlines)),
                      var comps = URLComponents(url: base, resolvingAgainstBaseURL: false) else { throw ReconError.badServer }
                comps.path = "/reconstruct"
                comps.queryItems = [URLQueryItem(name: "name", value: name), URLQueryItem(name: "detail", value: detail)]
                guard let endpoint = comps.url else { throw ReconError.badServer }
                var req = URLRequest(url: endpoint, timeoutInterval: 900)
                req.httpMethod = "POST"
                req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
                req.setValue("\(payload.count)", forHTTPHeaderField: "Content-Length")
                let config = URLSessionConfiguration.default
                config.timeoutIntervalForRequest = 900
                config.timeoutIntervalForResource = 900
                let session = URLSession(configuration: config)
                let sem = DispatchSemaphore(value: 0)
                var result: Result<(Data, HTTPURLResponse), Error>?
                let task = session.uploadTask(with: req, from: payload) { data, response, err in
                    if let err { result = .failure(err) }
                    else if let http = response as? HTTPURLResponse, let data {
                        if http.statusCode == 200 { result = .success((data, http)) }
                        else {
                            let msg = String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"
                            result = .failure(ReconError.server(msg))
                        }
                    } else {
                        result = .failure(ReconError.badResponse)
                    }
                    sem.signal()
                }
                task.resume()
                sem.wait()
                guard let res = result else { throw ReconError.badResponse }
                switch res {
                case .failure(let err):
                    throw err
                case .success(let (data, http)):
                    let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                    let dir = docs.appendingPathComponent("models", isDirectory: true)
                    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                    let finalName = http.value(forHTTPHeaderField: "X-Model-Name") ?? name
                    let dst = dir.appendingPathComponent("\(finalName).usdz")
                    try data.write(to: dst, options: .atomic)
                    DispatchQueue.main.async {
                        self.lastSavedName = finalName
                        self.activeSession = nil
                        self.status = "3D model saved: \(finalName).usdz"
                        completion(.success(finalName))
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self.activeSession = nil
                    self.error = self.message(for: error)
                    self.status = ""
                    completion(.failure(error))
                }
            }
        }
    }

    private func imageCount(_ folder: URL) -> Int {
        let dir = folder.appendingPathComponent("images", isDirectory: true)
        return ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).count
    }

    private func makeModelName(preferred: String, fallback: String) -> String {
        let raw = preferred.isEmpty ? fallback : preferred
        let cleaned = raw.map { ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") ? String($0) : "_" }.joined()
        let trimmed = String(cleaned.prefix(60))
        return trimmed.isEmpty ? "model_\(Int(Date().timeIntervalSince1970))" : trimmed
    }

    private func message(for error: Error) -> String {
        if let e = error as? ReconError { return e.description }
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain {
            return "Can't reach the Mac server at \(serverURLString). Make sure the Mac is on the same Wi-Fi and the server is running (tools/start_recon_server.sh)."
        }
        return error.localizedDescription
    }
}

enum ReconError: Error, CustomStringConvertible {
    case noImages
    case badServer
    case badResponse
    case server(String)
    var description: String {
        switch self {
        case .noImages: return "No photos found in this capture."
        case .badServer: return "Mac server address is not valid."
        case .badResponse: return "Unexpected response from the Mac server."
        case .server(let msg): return "Mac reconstruction failed: \(msg.prefix(300))"
        }
    }
}
