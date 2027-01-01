import Foundation

public enum FgramThemeStyle: String, Codable, CaseIterable, Sendable {
    case monochromeSystem
    case monochromeLight
    case monochromeAmoled
}

public enum FgramTabWidthPreset: String, Codable, CaseIterable, Sendable {
    case compact
    case standard
    case wide
}

public struct FgramGhostSettings: Codable, Equatable, Sendable {
    public var hideOnlineStatus: Bool = false
    public var alwaysOnline: Bool = false
    public var hideTyping: Bool = false
    public var hideRecordingVideo: Bool = false
    public var hideUploadingVideo: Bool = false
    public var hideRecordingVoice: Bool = false
    public var hideUploadingPhoto: Bool = false
    public var hideUploadingFile: Bool = false
    public var hideChoosingLocation: Bool = false
    public var hideChoosingContact: Bool = false
    public var hidePlayingGame: Bool = false
    public var hideRecordingVideoNote: Bool = false
    public var hideUploadingVideoNote: Bool = false
    public var hideStoryViews: Bool = false
    public var hideReadMessages: Bool = false

    public init() {}
}

public struct FgramProfileSettings: Codable, Equatable, Sendable {
    public var showAccountId: Bool = true
    public var showAccountDc: Bool = true
    public var hidePhoneNumber: Bool = false
    public var hideGiftsTab: Bool = false
    public var showMutualContactBadge: Bool = true
    public var showChatCreationDate: Bool = true
    public var showExactLastSeen: Bool = true

    public init() {}
}

public struct FgramTabSettings: Codable, Equatable, Sendable {
    public var hideCallsTab: Bool = false
    public var showContactsTab: Bool = true
    public var hideNewsTab: Bool = false
    public var showSearchNearTabBar: Bool = true
    public var panelHeightOffset: Double = 0.0
    public var panelWidthPreset: FgramTabWidthPreset = .standard

    public init() {}
}

public struct FgramFolderSettings: Codable, Equatable, Sendable {
    public var moveFoldersToBottom: Bool = false
    public var hideAllChatsFolder: Bool = false
    public var openLastSelectedFolder: Bool = true

    public init() {}
}

public struct FgramChatListSettings: Codable, Equatable, Sendable {
    public var compactRows: Bool = false
    public var hideChatsTitle: Bool = false
    public var hidePremiumBadges: Bool = false
    public var disableSwipeLeftForStory: Bool = false
    public var disableChatSwipeActions: Bool = false
    public var swipeToDelete: Bool = true

    public init() {}
}

public struct FgramStorySettings: Codable, Equatable, Sendable {
    public var hideStoriesBar: Bool = false
    public var allowRepostToStory: Bool = true

    public init() {}
}

public struct FgramCameraSettings: Codable, Equatable, Sendable {
    public var pictureInPicture: Bool = true
    public var rearCameraVideoNote: Bool = false
    public var cameraInGallery: Bool = true
    public var staticZoom: Bool = false
    public var stripMetadata: Bool = true

    public init() {}
}

public struct FgramMessageSettings: Codable, Equatable, Sendable {
    public var showDeletedMessages: Bool = false
    public var hideMyDeletedMessages: Bool = false
    public var hideBotDeletedMessages: Bool = false
    public var deletedMessagesOpacity: Double = 0.45
    public var showOriginalTextInEdited: Bool = false
    public var photoQualityPercent: Int = 90
    public var stickerSizeScale: Double = 1.0
    public var showStickerSendTime: Bool = false
    public var sendWithReturnKey: Bool = false
    public var saveOneTimeMedia: Bool = false
    public var showCharacterCounter: Bool = false
    public var doubleTapToEdit: Bool = false
    public var showSecondsInTimestamp: Bool = false
    public var disableDeleteAnimation: Bool = false
    public var disableTopicSwipes: Bool = false
    public var disableChannelSwipes: Bool = false
    public var hideReactions: Bool = false
    public var boostUploadSpeed: Bool = false
    public var boostDownloadSpeed: Bool = false
    public var lightMessageBorder: Bool = false
    public var semiTransparentMessages: Bool = false
    public var transparentMessages: Bool = false

    public init() {}
}

public struct FgramVoiceSettings: Codable, Equatable, Sendable {
    public var useBuiltInMic: Bool = false
    public var disableAutoPlayNextVoice: Bool = false
    public var recordOneTimeByDefault: Bool = false
    public var transcribeViaAppleSpeech: Bool = true

    public init() {}
}

public struct FgramPluginSettings: Codable, Equatable, Sendable {
    public var enabled: Bool = true
    public var catalogUrl: String = "http://192.168.1.159:8890/api/v1/plugins/catalog"
    public var serverApiKey: String = ""
    public var enabledPluginIds: [String] = []

    public init() {}
}

public struct FgramSettings: Codable, Equatable, Sendable {
    public var themeStyle: FgramThemeStyle = .monochromeSystem
    public var ghost = FgramGhostSettings()
    public var profiles = FgramProfileSettings()
    public var tabs = FgramTabSettings()
    public var folders = FgramFolderSettings()
    public var chatList = FgramChatListSettings()
    public var stories = FgramStorySettings()
    public var camera = FgramCameraSettings()
    public var messages = FgramMessageSettings()
    public var voice = FgramVoiceSettings()
    public var plugins = FgramPluginSettings()

    public init() {}
}

public final class FgramSettingsStore: @unchecked Sendable {
    public static let shared = FgramSettingsStore()
    public static let didChangeNotification = Notification.Name("FgramSettingsDidChange")

    private let lock = NSLock()
    private let defaults: UserDefaults
    private let storageKey = "com.fgram.settings.v1"
    private var cached: FgramSettings

    public init(appGroupIdentifier: String? = nil) {
        if let appGroupIdentifier, let groupDefaults = UserDefaults(suiteName: appGroupIdentifier) {
            self.defaults = groupDefaults
        } else {
            self.defaults = .standard
        }
        if let data = self.defaults.data(forKey: self.storageKey),
           let decoded = try? JSONDecoder().decode(FgramSettings.self, from: data) {
            self.cached = decoded
        } else {
            self.cached = FgramSettings()
        }
        self.applyBundledDefaultsIfNeeded()
        // Previous releases persisted false even when the user never opened tab settings.
        // Enable the new layout once, then honor the user's visibility preference.
        let searchLayoutKey = "com.fgram.settings.bottomSearchEnabledOnce"
        if !self.defaults.bool(forKey: searchLayoutKey) {
            self.cached.tabs.showSearchNearTabBar = true
            if let data = try? JSONEncoder().encode(self.cached) {
                self.defaults.set(data, forKey: self.storageKey)
                self.defaults.set(true, forKey: searchLayoutKey)
            }
        }
    }

    private func applyBundledDefaultsIfNeeded() {
        let seedKey = "com.fgram.settings.bundleSeededVersion"
        guard let url = Bundle.main.url(forResource: "fgram_defaults", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return
        }
        let version = (dict["seedVersion"] as? String) ?? "1"
        if self.defaults.string(forKey: seedKey) == version {
            return
        }
        var next = self.cached
        if let themeRaw = dict["themeStyle"] as? String,
           let parsedTheme = FgramThemeStyle(rawValue: themeRaw) {
            next.themeStyle = parsedTheme
        }
        if let hideStories = dict["hideStoriesBar"] as? Bool {
            next.stories.hideStoriesBar = hideStories
        }
        if let hideOnline = dict["hideOnlineStatus"] as? Bool {
            next.ghost.hideOnlineStatus = hideOnline
        }
        if let showDeleted = dict["showDeletedMessages"] as? Bool {
            next.messages.showDeletedMessages = showDeleted
        }
        if let pluginIds = dict["enabledPluginIds"] as? [String] {
            for id in pluginIds where !next.plugins.enabledPluginIds.contains(id) {
                next.plugins.enabledPluginIds.append(id)
            }
        }
        if let serverApiKey = dict["serverApiKey"] as? String, !serverApiKey.isEmpty, next.plugins.serverApiKey.isEmpty {
            next.plugins.serverApiKey = serverApiKey
        }
        self.cached = next
        if let encoded = try? JSONEncoder().encode(next) {
            self.defaults.set(encoded, forKey: self.storageKey)
        }
        self.defaults.set(version, forKey: seedKey)
    }

    public func current() -> FgramSettings {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.cached
    }

    public func update(_ transform: (inout FgramSettings) -> Void) {
        self.lock.lock()
        var next = self.cached
        transform(&next)
        self.cached = next
        if let data = try? JSONEncoder().encode(next) {
            self.defaults.set(data, forKey: self.storageKey)
        }
        self.lock.unlock()
        NotificationCenter.default.post(name: Self.didChangeNotification, object: next)
    }

    public func exportJSON() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self.current())
    }

    public func importJSON(_ data: Data) throws {
        let decoded = try JSONDecoder().decode(FgramSettings.self, from: data)
        self.update { $0 = decoded }
    }
}
