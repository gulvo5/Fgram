import CryptoKit
import Foundation
import JavaScriptCore

public struct FgramCatalogEntry: Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let version: String
    public let author: String
    public let description: String
    public let category: String
    public let file: String
    public let sha256: String
    public let permissions: [String]
}

public struct FgramPluginCatalog: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public let updatedAt: String
    public let plugins: [FgramCatalogEntry]
}

public struct FgramOutgoingContext: Sendable {
    public var text: String
    public let peerId: Int64
    public var cancelled: Bool = false

    public init(text: String, peerId: Int64) {
        self.text = text
        self.peerId = peerId
    }
}

/// Isolated JavaScriptCore runtime for Fgram plugins.
/// Uses strictly public JavaScriptCore APIs so Release builds pass JSCImportCheck.py.
public final class FgramPluginEngine: @unchecked Sendable {
    public static let shared = FgramPluginEngine()

    private let queue = DispatchQueue(label: "com.fgram.plugin-engine", qos: .userInitiated)
    private let vm = JSVirtualMachine()
    private var contexts: [String: JSContext] = [:]
    private var storageDir: URL

    public init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.storageDir = appSupport.appendingPathComponent("FgramPlugins", isDirectory: true)
        try? FileManager.default.createDirectory(at: self.storageDir, withIntermediateDirectories: true)
        self.seedBundledPluginsIfNeeded()
    }

    private func seedBundledPluginsIfNeeded() {
        guard let dir = Bundle.main.resourceURL?.appendingPathComponent("fgram_plugins", isDirectory: true),
              let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else {
            return
        }
        for fileURL in files where fileURL.pathExtension.lowercased() == "js" {
            let destURL = self.storageDir.appendingPathComponent(fileURL.lastPathComponent)
            if !FileManager.default.fileExists(atPath: destURL.path),
               let data = try? Data(contentsOf: fileURL) {
                try? data.write(to: destURL, options: [.atomic])
            }
        }
    }

    public func verifySHA256(data: Data, expectedHex: String) -> Bool {
        guard !expectedHex.isEmpty else { return true }
        let digest = SHA256.hash(data: data)
        let actual = digest.map { String(format: "%02x", $0) }.joined()
        return actual.caseInsensitiveCompare(expectedHex) == .orderedSame
    }

    public func loadPlugin(id: String, source: String) throws {
        try self.queue.sync {
            try self.loadPluginLocked(id: id, source: source)
        }
    }

    public func saveAndLoadPlugin(id: String, source: String) throws {
        let safeId = id.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "..", with: "_")
        let fileURL = self.storageDir.appendingPathComponent("\(safeId).js")
        try self.queue.sync {
            try source.write(to: fileURL, atomically: true, encoding: .utf8)
            try self.loadPluginLocked(id: id, source: source)
        }
    }

    public func loadInstalledPlugins(enabledIds: [String]) {
        self.queue.sync {
            for id in enabledIds {
                guard self.contexts[id] == nil else { continue }
                let safeId = id.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "..", with: "_")
                let fileURL = self.storageDir.appendingPathComponent("\(safeId).js")
                if let source = try? String(contentsOf: fileURL, encoding: .utf8) {
                    try? self.loadPluginLocked(id: id, source: source)
                }
            }
        }
    }

    private func loadPluginLocked(id: String, source: String) throws {
        guard let context = JSContext(virtualMachine: self.vm) else {
            throw NSError(domain: "FgramPluginEngine", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Unable to allocate JSContext"
            ])
        }

        var lastException: String?
        context.exceptionHandler = { _, exception in
            lastException = exception?.toString() ?? "Unknown JS error"
        }

        self.installBridge(into: context, pluginId: id)
        context.evaluateScript(source)

        if let lastException {
            throw NSError(domain: "FgramPluginEngine", code: 2, userInfo: [
                NSLocalizedDescriptionKey: lastException
            ])
        }

        if let onLoad = context.objectForKeyedSubscript("onLoad"), !onLoad.isUndefined {
            onLoad.call(withArguments: [])
        }
        self.contexts[id] = context
    }

    public func unloadPlugin(id: String) {
        self.queue.sync {
            if let ctx = self.contexts.removeValue(forKey: id),
               let onUnload = ctx.objectForKeyedSubscript("onUnload"),
               !onUnload.isUndefined {
                onUnload.call(withArguments: [])
            }
        }
    }

    public func dispatchOutgoingMessage(_ input: FgramOutgoingContext) -> FgramOutgoingContext {
        self.queue.sync {
            var current = input
            for (_, context) in self.contexts {
                guard let handler = context.objectForKeyedSubscript("onOutgoingMessage"),
                      !handler.isUndefined else {
                    continue
                }
                let payload: [String: Any] = [
                    "text": current.text,
                    "peerId": NSNumber(value: current.peerId),
                    "cancelled": current.cancelled,
                ]
                if let result = handler.call(withArguments: [payload]), result.isObject {
                    if let updatedText = result.objectForKeyedSubscript("text")?.toString(),
                       updatedText != "undefined" {
                        current.text = updatedText
                    }
                    if let cancelFlag = result.objectForKeyedSubscript("cancelled"), cancelFlag.isBoolean {
                        current.cancelled = cancelFlag.toBool()
                    }
                }
                if current.cancelled {
                    break
                }
            }
            return current
        }
    }

    private func installBridge(into context: JSContext, pluginId: String) {
        let storageDefaults = UserDefaults.standard
        let storagePrefix = "fgram.plugin.\(pluginId)."

        let getStorage: @convention(block) (String) -> String? = { key in
            storageDefaults.string(forKey: storagePrefix + key)
        }
        let setStorage: @convention(block) (String, String) -> Void = { key, value in
            storageDefaults.set(value, forKey: storagePrefix + key)
        }
        let logMessage: @convention(block) (String) -> Void = { message in
            NSLog("[FgramPlugin:%@] %@", pluginId, message)
        }

        let bridge = JSValue(newObjectIn: context)
        let storageObj = JSValue(newObjectIn: context)
        storageObj?.setObject(unsafeBitCast(getStorage, to: AnyObject.self), forKeyedSubscript: "get" as NSString)
        storageObj?.setObject(unsafeBitCast(setStorage, to: AnyObject.self), forKeyedSubscript: "set" as NSString)
        bridge?.setObject(storageObj, forKeyedSubscript: "storage" as NSString)
        bridge?.setObject(unsafeBitCast(logMessage, to: AnyObject.self), forKeyedSubscript: "log" as NSString)
        context.setObject(bridge, forKeyedSubscript: "fgram" as NSString)
    }
}
