import Foundation

public extension Notification.Name {
    static let fgramLocalPinsDidChange = Notification.Name("FgramLocalPinsDidChange")
    static let fgramDraftHistoryDidChange = Notification.Name("FgramDraftHistoryDidChange")
}

public struct FgramDraftEntry: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let peerId: Int64
    public let chatTitle: String
    public let text: String
    public let updatedAt: TimeInterval

    public init(id: String = UUID().uuidString, peerId: Int64, chatTitle: String, text: String, updatedAt: TimeInterval = Date().timeIntervalSince1970) {
        self.id = id
        self.peerId = peerId
        self.chatTitle = chatTitle
        self.text = text
        self.updatedAt = updatedAt
    }
}

public struct FgramLocalPinEntry: Codable, Equatable, Sendable {
    public let peerId: Int64
    public let threadId: Int64?
    public let namespace: Int32
    public let id: Int32
    public let pinnedAt: TimeInterval

    public init(peerId: Int64, threadId: Int64?, namespace: Int32, id: Int32, pinnedAt: TimeInterval = Date().timeIntervalSince1970) {
        self.peerId = peerId
        self.threadId = threadId
        self.namespace = namespace
        self.id = id
        self.pinnedAt = pinnedAt
    }
}

/// Separate persistent store for newly added Fgram toggles & data (zero breaking migration of legacy fgram_settings.json).
public final class FgramExtraSettingsStore: @unchecked Sendable {
    public static let shared = FgramExtraSettingsStore()

    private let lock = NSLock()
    private let defaults = UserDefaults.standard
    private let cancelSendKey = "fgram.extra.cancelSendDelayEnabled"
    private let bundleSeedKey = "fgram.extra.bundleSeededVersion"

    private init() {
        self.applyBundleDefaultsIfNeeded()
    }

    public var cancelSendDelayEnabled: Bool {
        get {
            self.lock.lock()
            defer { self.lock.unlock() }
            if self.defaults.object(forKey: self.cancelSendKey) == nil {
                return true
            }
            return self.defaults.bool(forKey: self.cancelSendKey)
        }
        set {
            self.lock.lock()
            self.defaults.set(newValue, forKey: self.cancelSendKey)
            self.lock.unlock()
        }
    }

    private func applyBundleDefaultsIfNeeded() {
        guard let url = Bundle.main.url(forResource: "fgram_defaults", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return
        }
        let seedVersion = (dict["seedVersion"] as? String) ?? "1"
        if self.defaults.string(forKey: self.bundleSeedKey) == seedVersion {
            return
        }
        if let cancelSend = dict["cancelSendDelayEnabled"] as? Bool {
            self.defaults.set(cancelSend, forKey: self.cancelSendKey)
        }
        self.defaults.set(seedVersion, forKey: self.bundleSeedKey)
    }
}

/// Thread-safe local Draft History store across all chats.
public final class FgramDraftHistoryStore: @unchecked Sendable {
    public static let shared = FgramDraftHistoryStore()

    private let lock = NSLock()
    private let storageURL: URL
    private var cache: [FgramDraftEntry]

    private init() {
        let baseDir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        let folder = baseDir.appendingPathComponent("Fgram", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        self.storageURL = folder.appendingPathComponent("draft_history.json")
        if let data = try? Data(contentsOf: self.storageURL),
           let decoded = try? JSONDecoder().decode([FgramDraftEntry].self, from: data) {
            self.cache = decoded
        } else {
            self.cache = []
        }
    }

    private func persistLocked() {
        if let data = try? JSONEncoder().encode(self.cache) {
            try? data.write(to: self.storageURL, options: [.atomic])
        }
    }

    public func recordDraft(peerId: Int64, chatTitle: String, text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        self.lock.lock()
        // Deduplicate if identical draft already most recent for this peer
        if let firstIdx = self.cache.firstIndex(where: { $0.peerId == peerId && $0.text == text }) {
            let existing = self.cache.remove(at: firstIdx)
            let updated = FgramDraftEntry(
                id: existing.id,
                peerId: peerId,
                chatTitle: chatTitle.isEmpty ? existing.chatTitle : chatTitle,
                text: text,
                updatedAt: Date().timeIntervalSince1970
            )
            self.cache.insert(updated, at: 0)
            self.persistLocked()
            self.lock.unlock()
            return
        }

        // Collapse tiny rapid incremental typing updates on the same chat within 12 seconds if prefix matches
        let now = Date().timeIntervalSince1970
        if let recentIdx = self.cache.firstIndex(where: { $0.peerId == peerId && (now - $0.updatedAt) < 12.0 }) {
            self.cache.remove(at: recentIdx)
        }

        let entry = FgramDraftEntry(
            peerId: peerId,
            chatTitle: chatTitle.isEmpty ? "Чат \(peerId)" : chatTitle,
            text: text,
            updatedAt: now
        )
        self.cache.insert(entry, at: 0)

        var perPeerCount = 0
        self.cache = self.cache.filter { item in
            if item.peerId == peerId {
                perPeerCount += 1
                return perPeerCount <= 25
            }
            return true
        }
        if self.cache.count > 160 {
            self.cache = Array(self.cache.prefix(160))
        }
        self.persistLocked()
        self.lock.unlock()

        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .fgramDraftHistoryDidChange, object: NSNumber(value: peerId))
        }
    }

    public func drafts(for peerId: Int64) -> [FgramDraftEntry] {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.cache.filter { $0.peerId == peerId }
    }

    public func allDrafts() -> [FgramDraftEntry] {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.cache
    }

    public func deleteDraft(id: String) {
        self.lock.lock()
        self.cache.removeAll { $0.id == id }
        self.persistLocked()
        self.lock.unlock()
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .fgramDraftHistoryDidChange, object: nil)
        }
    }

    public func clearDrafts(for peerId: Int64? = nil) {
        self.lock.lock()
        if let peerId {
            self.cache.removeAll { $0.peerId == peerId }
        } else {
            self.cache.removeAll()
        }
        self.persistLocked()
        self.lock.unlock()
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .fgramDraftHistoryDidChange, object: peerId.map(NSNumber.init(value:)))
        }
    }
}

/// Thread-safe local-only Pinned Messages store per chat (no server broadcast / no admin right required).
public final class FgramLocalPinsStore: @unchecked Sendable {
    public static let shared = FgramLocalPinsStore()

    private let lock = NSLock()
    private let storageURL: URL
    private var cache: [FgramLocalPinEntry]

    private init() {
        let baseDir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        let folder = baseDir.appendingPathComponent("Fgram", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        self.storageURL = folder.appendingPathComponent("local_pins.json")
        if let data = try? Data(contentsOf: self.storageURL),
           let decoded = try? JSONDecoder().decode([FgramLocalPinEntry].self, from: data) {
            self.cache = decoded
        } else {
            self.cache = []
        }
    }

    private func persistLocked() {
        if let data = try? JSONEncoder().encode(self.cache) {
            try? data.write(to: self.storageURL, options: [.atomic])
        }
    }

    public func isPinned(peerId: Int64, threadId: Int64?, namespace: Int32, id: Int32) -> Bool {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.cache.contains {
            $0.peerId == peerId && $0.threadId == threadId && $0.namespace == namespace && $0.id == id
        }
    }

    public func pin(peerId: Int64, threadId: Int64?, namespace: Int32, id: Int32) {
        self.lock.lock()
        self.cache.removeAll {
            $0.peerId == peerId && $0.threadId == threadId && $0.namespace == namespace && $0.id == id
        }
        self.cache.append(FgramLocalPinEntry(peerId: peerId, threadId: threadId, namespace: namespace, id: id))
        self.persistLocked()
        self.lock.unlock()
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .fgramLocalPinsDidChange, object: NSNumber(value: peerId))
        }
    }

    public func unpin(peerId: Int64, threadId: Int64?, namespace: Int32, id: Int32) {
        self.lock.lock()
        let before = self.cache.count
        self.cache.removeAll {
            $0.peerId == peerId && $0.threadId == threadId && $0.namespace == namespace && $0.id == id
        }
        let changed = self.cache.count != before
        if changed {
            self.persistLocked()
        }
        self.lock.unlock()
        if changed {
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .fgramLocalPinsDidChange, object: NSNumber(value: peerId))
            }
        }
    }

    public func pinnedEntries(peerId: Int64, threadId: Int64?) -> [FgramLocalPinEntry] {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.cache
            .filter { $0.peerId == peerId && $0.threadId == threadId }
            .sorted { $0.id < $1.id }
    }
}
