import FgramCore
import FgramPluginEngine
import UIKit

public enum FgramCatalogClient {
    public static func fetchCatalog(
        urlString: String,
        apiKey: String,
        completion: @escaping @MainActor (Result<FgramPluginCatalog, Error>) -> Void
    ) {
        guard let url = URL(string: urlString) else {
            Task { @MainActor in
                completion(.failure(NSError(domain: "FgramCatalog", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: "Неверный URL каталога",
                ])))
            }
            return
        }
        var request = URLRequest(url: url, timeoutInterval: 15)
        if !apiKey.isEmpty {
            request.setValue(apiKey, forHTTPHeaderField: "X-API-Key")
        }
        URLSession.shared.dataTask(with: request) { data, response, error in
            if let error {
                Task { @MainActor in completion(.failure(error)) }
                return
            }
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                Task { @MainActor in
                    completion(.failure(NSError(domain: "FgramCatalog", code: http.statusCode, userInfo: [
                        NSLocalizedDescriptionKey: "HTTP \(http.statusCode)",
                    ])))
                }
                return
            }
            guard let data else {
                Task { @MainActor in
                    completion(.failure(NSError(domain: "FgramCatalog", code: 2, userInfo: [
                        NSLocalizedDescriptionKey: "Пустой ответ каталога",
                    ])))
                }
                return
            }
            do {
                let catalog = try JSONDecoder().decode(FgramPluginCatalog.self, from: data)
                Task { @MainActor in completion(.success(catalog)) }
            } catch {
                Task { @MainActor in completion(.failure(error)) }
            }
        }.resume()
    }

    public static func downloadAndInstall(
        entry: FgramCatalogEntry,
        catalogURLString: String,
        apiKey: String,
        completion: @escaping @MainActor (Result<String, Error>) -> Void
    ) {
        guard let catalogURL = URL(string: catalogURLString),
              var components = URLComponents(url: catalogURL, resolvingAgainstBaseURL: false) else {
            Task { @MainActor in
                completion(.failure(NSError(domain: "FgramCatalog", code: 3, userInfo: [
                    NSLocalizedDescriptionKey: "Некорректный адрес каталога",
                ])))
            }
            return
        }
        components.path = "/api/v1/plugins/file/\(entry.file)"
        components.query = nil
        guard let scriptURL = components.url else {
            Task { @MainActor in
                completion(.failure(NSError(domain: "FgramCatalog", code: 4, userInfo: [
                    NSLocalizedDescriptionKey: "Не удалось собрать URL скрипта",
                ])))
            }
            return
        }

        var request = URLRequest(url: scriptURL, timeoutInterval: 20)
        if !apiKey.isEmpty {
            request.setValue(apiKey, forHTTPHeaderField: "X-API-Key")
        }

        URLSession.shared.dataTask(with: request) { data, _, error in
            if let error {
                Task { @MainActor in completion(.failure(error)) }
                return
            }
            guard let data, let source = String(data: data, encoding: .utf8) else {
                Task { @MainActor in
                    completion(.failure(NSError(domain: "FgramCatalog", code: 5, userInfo: [
                        NSLocalizedDescriptionKey: "Ошибка декодирования JS-плагина",
                    ])))
                }
                return
            }
            guard FgramPluginEngine.shared.verifySHA256(data: data, expectedHex: entry.sha256) else {
                Task { @MainActor in
                    completion(.failure(NSError(domain: "FgramCatalog", code: 6, userInfo: [
                        NSLocalizedDescriptionKey: "Контрольная сумма SHA-256 не совпала",
                    ])))
                }
                return
            }
            do {
                try FgramPluginEngine.shared.saveAndLoadPlugin(id: entry.id, source: source)
                FgramSettingsStore.shared.update { settings in
                    if !settings.plugins.enabledPluginIds.contains(entry.id) {
                        settings.plugins.enabledPluginIds.append(entry.id)
                    }
                }
                Task { @MainActor in completion(.success(entry.id)) }
            } catch {
                Task { @MainActor in completion(.failure(error)) }
            }
        }.resume()
    }
}
