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

struct GitHubReleaseInfo {
    let tag: String
    let fullURL: URL?
    let fullSize: Int64
    let liteURL: URL?
    let liteSize: Int64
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
                throw NSError(domain: "FgramPatcher", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "HTTP \(http.statusCode) от сервера"])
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
    static let githubRepo = "gulvo5/Fgram"

    static func fetchLatestRelease(serverURL: String, apiKey: String) async throws -> PiLatestRelease {
        guard let url = URL(string: "\(cleanBase(serverURL))/api/v1/releases/latest") else {
            throw URLError(.badURL)
        }
        var req = URLRequest(url: url, timeoutInterval: 6)
        req.setValue(apiKey, forHTTPHeaderField: "X-API-Key")
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            throw NSError(domain: "PiApi", code: code, userInfo: [NSLocalizedDescriptionKey: "Сервер вернул HTTP \(code)"])
        }
        return try JSONDecoder().decode(PiLatestRelease.self, from: data)
    }

    static func fetchGitHubLatestRelease() async throws -> GitHubReleaseInfo {
        guard let url = URL(string: "https://api.github.com/repos/\(githubRepo)/releases/latest") else {
            throw URLError(.badURL)
        }
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NSError(domain: "GitHubApi", code: 1, userInfo: [NSLocalizedDescriptionKey: "Не удалось получить релиз GitHub"])
        }
        let tag = (json["tag_name"] as? String) ?? "v13.5"
        let assets = (json["assets"] as? [[String: Any]]) ?? []
        var fullURL: URL?
        var fullSize: Int64 = 0
        var liteURL: URL?
        var liteSize: Int64 = 0
        for asset in assets {
            let name = (asset["name"] as? String ?? "").lowercased()
            let dl = (asset["browser_download_url"] as? String).flatMap(URL.init(string:))
            let sz = (asset["size"] as? NSNumber)?.int64Value ?? 0
            if name.hasSuffix("-full.ipa") || name == "fgram.ipa" {
                fullURL = dl
                fullSize = sz
            } else if name.hasSuffix("-lite.ipa") {
                liteURL = dl
                liteSize = sz
            }
        }
        return GitHubReleaseInfo(tag: tag, fullURL: fullURL, fullSize: fullSize, liteURL: liteURL, liteSize: liteSize)
    }

    static func fetchPlugins(serverURL: String, apiKey: String) async -> [PiPluginItem] {
        if let url = URL(string: "\(cleanBase(serverURL))/api/v1/plugins/catalog") {
            var req = URLRequest(url: url, timeoutInterval: 5)
            req.setValue(apiKey, forHTTPHeaderField: "X-API-Key")
            if let (data, resp) = try? await URLSession.shared.data(for: req),
               let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
               let parsed = try? JSONDecoder().decode(PiCatalogResponse.self, from: data) {
                return parsed.plugins
            }
        }
        if let rawURL = URL(string: "https://raw.githubusercontent.com/\(githubRepo)/main/Catalog/catalog.json"),
           let (data, _) = try? await URLSession.shared.data(from: rawURL),
           let parsed = try? JSONDecoder().decode(PiCatalogResponse.self, from: data) {
            return parsed.plugins
        }
        return []
    }

    static func fetchPluginSource(file: String, serverURL: String, apiKey: String) async -> Data? {
        if let url = URL(string: "\(cleanBase(serverURL))/api/v1/plugins/file/\(file)") {
            var req = URLRequest(url: url, timeoutInterval: 6)
            req.setValue(apiKey, forHTTPHeaderField: "X-API-Key")
            if let (data, resp) = try? await URLSession.shared.data(for: req),
               let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) {
                return data
            }
        }
        if let rawURL = URL(string: "https://raw.githubusercontent.com/\(githubRepo)/main/Catalog/plugins/\(file)"),
           let (data, _) = try? await URLSession.shared.data(from: rawURL) {
            return data
        }
        return nil
    }

    static func syncPiFromGitHub(serverURL: String, apiKey: String) async throws -> String {
        let base = cleanBase(serverURL)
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

    static func downloadURLToFile(url: URL, outputURL: URL, onProgress: @escaping @MainActor (Double) -> Void) async throws -> URL {
        let req = URLRequest(url: url, timeoutInterval: 600)
        return try await withCheckedThrowingContinuation { continuation in
            let delegate = PiDownloadDelegate(destinationURL: outputURL)
            delegate.onProgress = { fraction in
                Task { @MainActor in onProgress(fraction) }
            }
            delegate.onComplete = { result in
                continuation.resume(with: result)
            }
            let session = URLSession(configuration: .default, delegate: delegate, delegateQueue: nil)
            session.downloadTask(with: req).resume()
        }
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
            session.downloadTask(with: req).resume()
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
