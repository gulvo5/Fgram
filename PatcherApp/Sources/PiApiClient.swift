import Foundation

struct PiVariantInfo: Decodable {
    let filename: String
    let sizeBytes: Int64
    let sha256: String
}

struct PiLatestRelease: Decodable {
    let app: String?
    let telegramBase: String?
    let version: String
    let build: String
    let updatedAt: String?
    let serverDiskFreeMB: Double?
    let variants: [String: PiVariantInfo]?
}

struct PiSourcesStatus: Decodable {
    let synced: Bool?
    let commitSha: String?
    let updatedAt: String?
    let message: String?
}

struct PiPluginItem: Decodable, Identifiable {
    let id: String
    let name: String
    let version: String
    let description: String?
    let file: String
}

struct PiCatalogResponse: Decodable {
    let plugins: [PiPluginItem]
}

final class PiDownloadDelegate: NSObject, URLSessionDownloadDelegate {
    var onProgress: ((Double) -> Void)?
    var onComplete: ((Result<URL, Error>) -> Void)?
    private let destinationURL: URL

    init(destinationURL: URL) {
        self.destinationURL = destinationURL
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        onProgress?(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        do {
            if let http = downloadTask.response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw NSError(domain: "FgramPatcher", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "HTTP \(http.statusCode) от Raspberry Pi"])
            }
            if FileManager.default.fileExists(atPath: destinationURL.path) {
                try FileManager.default.removeItem(at: destinationURL)
            }
            try FileManager.default.moveItem(at: location, to: destinationURL)
            onComplete?(.success(destinationURL))
        } catch {
            onComplete?(.failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            onComplete?(.failure(error))
        }
    }
}

enum PiApiClient {
    static func fetchLatestRelease(serverURL: String, apiKey: String) async throws -> PiLatestRelease {
        guard let url = URL(string: "\(cleanBase(serverURL))/api/v1/releases/latest") else {
            throw URLError(.badURL)
        }
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.setValue(apiKey, forHTTPHeaderField: "X-API-Key")
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            throw NSError(domain: "PiApi", code: code, userInfo: [NSLocalizedDescriptionKey: "Сервер вернул HTTP \(code)"])
        }
        return try JSONDecoder().decode(PiLatestRelease.self, from: data)
    }

    static func fetchPlugins(serverURL: String, apiKey: String) async -> [PiPluginItem] {
        guard let url = URL(string: "\(cleanBase(serverURL))/api/v1/plugins/catalog") else { return [] }
        var req = URLRequest(url: url, timeoutInterval: 8)
        req.setValue(apiKey, forHTTPHeaderField: "X-API-Key")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let parsed = try? JSONDecoder().decode(PiCatalogResponse.self, from: data) else {
            return []
        }
        return parsed.plugins
    }

    static func syncPiFromGitHub(serverURL: String, apiKey: String) async throws -> String {
        let base = cleanBase(serverURL)
        // Sync both latest compiled base IPA and repo sources snapshot on Raspberry Pi
        if let srcURL = URL(string: "\(base)/api/v1/sources/sync") {
            var srcReq = URLRequest(url: srcURL, timeoutInterval: 45)
            srcReq.httpMethod = "POST"
            srcReq.httpBody = Data("{}".utf8)
            srcReq.setValue(apiKey, forHTTPHeaderField: "X-API-Key")
            _ = try? await URLSession.shared.data(for: srcReq)
        }
        guard let syncURL = URL(string: "\(base)/api/v1/sync-github") else {
            throw URLError(.badURL)
        }
        var req = URLRequest(url: syncURL, timeoutInterval: 180)
        req.httpMethod = "POST"
        req.httpBody = Data("{}".utf8)
        req.setValue(apiKey, forHTTPHeaderField: "X-API-Key")
        let (data, _) = try await URLSession.shared.data(for: req)
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let st = obj["status"] as? String {
            return st
        }
        return "ok"
    }

    static func buildCustomIpaOnPi(
        serverURL: String,
        apiKey: String,
        variant: String,
        displayName: String,
        bundleId: String,
        iconPreset: String,
        themeStyle: String,
        cancelSend: Bool,
        hideStories: Bool,
        showDeleted: Bool,
        hideOnline: Bool,
        pluginIds: [String],
        outputURL: URL,
        onProgress: @escaping @MainActor (Double) -> Void
    ) async throws -> URL {
        guard let url = URL(string: "\(cleanBase(serverURL))/api/v1/patch-ipa") else {
            throw URLError(.badURL)
        }
        let body: [String: Any] = [
            "variant": variant,
            "displayName": displayName,
            "bundleId": bundleId,
            "iconPreset": iconPreset,
            "pluginIds": pluginIds,
            "fgramDefaults": [
                "themeStyle": themeStyle,
                "cancelSendDelayEnabled": cancelSend,
                "hideStoriesBar": hideStories,
                "showDeletedMessages": showDeleted,
                "hideOnlineStatus": hideOnline,
            ],
        ]
        var req = URLRequest(url: url, timeoutInterval: 300)
        req.httpMethod = "POST"
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        req.setValue(apiKey, forHTTPHeaderField: "X-API-Key")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")

        return try await withCheckedThrowingContinuation { continuation in
            let delegate = PiDownloadDelegate(destinationURL: outputURL)
            delegate.onProgress = { fraction in
                Task { @MainActor in onProgress(fraction) }
            }
            delegate.onComplete = { result in
                continuation.resume(with: result)
            }
            let session = URLSession(configuration: .default, delegate: delegate, delegateQueue: nil)
            let task = session.downloadTask(with: req)
            task.resume()
        }
    }

    static func customInstallURL(
        serverURL: String,
        apiKey: String,
        variant: String,
        displayName: String,
        bundleId: String,
        iconPreset: String,
        themeStyle: String,
        cancelSend: Bool,
        hideStories: Bool,
        showDeleted: Bool,
        hideOnline: Bool,
        pluginIds: [String]
    ) -> String {
        var comps = URLComponents(string: "\(cleanBase(serverURL))/api/v1/patch-ipa")
        comps?.queryItems = [
            URLQueryItem(name: "key", value: apiKey),
            URLQueryItem(name: "variant", value: variant),
            URLQueryItem(name: "name", value: displayName),
            URLQueryItem(name: "bundleId", value: bundleId),
            URLQueryItem(name: "icon", value: iconPreset),
            URLQueryItem(name: "theme", value: themeStyle),
            URLQueryItem(name: "cancelSend", value: cancelSend ? "true" : "false"),
            URLQueryItem(name: "hideStories", value: hideStories ? "true" : "false"),
            URLQueryItem(name: "showDeleted", value: showDeleted ? "true" : "false"),
            URLQueryItem(name: "hideOnline", value: hideOnline ? "true" : "false"),
            URLQueryItem(name: "plugins", value: pluginIds.joined(separator: ",")),
        ]
        return comps?.string ?? ""
    }

    static func cleanBase(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }
}
