import Foundation

/// 主 App 与 Broadcast Extension 共享的常量与存储。
/// 重要：把 appGroupID 改成你在 Apple Developer 后台 / Xcode
/// Signing & Capabilities 里创建的 App Group，并同步修改两个 .entitlements。
enum SharedConstants {
    static let appGroupID = "group.com.example.ScreenTranslator"
    static let darwinNotificationName = "com.example.ScreenTranslator.newOCRText"
    /// 广播扩展的 Bundle ID，必须与工程中 BroadcastExtension target 一致。
    static let broadcastExtensionBundleID = "com.example.ScreenTranslator.BroadcastExtension"
}

struct TranslationRecord: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var date: Date = Date()
    var sourceText: String
    var translatedText: String
    var sourceLanguage: String
    var targetLanguage: String
}

struct LanguageOption: Identifiable, Hashable {
    let code: String          // BCP-47，如 zh-Hans / en / ja
    let displayName: String
    var id: String { code }

    static let auto = LanguageOption(code: "auto", displayName: "自动识别")
    static let all: [LanguageOption] = [
        .auto,
        LanguageOption(code: "zh-Hans", displayName: "简体中文"),
        LanguageOption(code: "zh-Hant", displayName: "繁体中文"),
        LanguageOption(code: "en", displayName: "English"),
        LanguageOption(code: "ja", displayName: "日本語"),
        LanguageOption(code: "ko", displayName: "한국어"),
        LanguageOption(code: "es", displayName: "Español"),
        LanguageOption(code: "fr", displayName: "Français"),
        LanguageOption(code: "de", displayName: "Deutsch"),
        LanguageOption(code: "ru", displayName: "Русский"),
        LanguageOption(code: "pt", displayName: "Português"),
        LanguageOption(code: "it", displayName: "Italiano"),
    ]
    static var targets: [LanguageOption] { all.filter { $0.code != "auto" } }
}

enum SharedStore {
    private static var defaults: UserDefaults {
        UserDefaults(suiteName: SharedConstants.appGroupID) ?? .standard
    }

    private enum Key {
        static let pendingOCRText = "pendingOCRText"
        static let pendingOCRDate = "pendingOCRDate"
        static let sourceLanguage = "sourceLanguage"
        static let targetLanguage = "targetLanguage"
        static let interval = "recognitionInterval"
        static let history = "translationHistory"
        static let broadcastActive = "broadcastActive"
    }

    // MARK: - 设置（主 App 写，扩展读）

    static var sourceLanguageCode: String {
        get { defaults.string(forKey: Key.sourceLanguage) ?? "auto" }
        set { defaults.set(newValue, forKey: Key.sourceLanguage) }
    }

    static var targetLanguageCode: String {
        get { defaults.string(forKey: Key.targetLanguage) ?? "zh-Hans" }
        set { defaults.set(newValue, forKey: Key.targetLanguage) }
    }

    /// OCR 节流间隔（秒），默认 1.0。
    static var recognitionInterval: Double {
        get {
            let v = defaults.double(forKey: Key.interval)
            return v > 0 ? v : 1.0
        }
        set { defaults.set(newValue, forKey: Key.interval) }
    }

    /// Vision OCR 语言列表。自动识别时给多语言列表，指定源语言时只给该语言（更快更准）。
    static var ocrRecognitionLanguages: [String] {
        switch sourceLanguageCode {
        case "zh-Hans": return ["zh-Hans", "en-US"]
        case "zh-Hant": return ["zh-Hant", "en-US"]
        case "en": return ["en-US"]
        case "ja": return ["ja-JP", "en-US"]
        case "ko": return ["ko-KR", "en-US"]
        case "es": return ["es-ES", "en-US"]
        case "fr": return ["fr-FR", "en-US"]
        case "de": return ["de-DE", "en-US"]
        case "ru": return ["ru-RU", "en-US"]
        case "pt": return ["pt-BR", "en-US"]
        case "it": return ["it-IT", "en-US"]
        default:
            return ["zh-Hans", "en-US", "ja-JP", "ko-KR", "es-ES", "fr-FR", "de-DE"]
        }
    }

    // MARK: - OCR 结果（扩展写，主 App 读）

    static func savePendingOCRText(_ text: String) {
        defaults.set(text, forKey: Key.pendingOCRText)
        defaults.set(Date().timeIntervalSince1970, forKey: Key.pendingOCRDate)
        postDarwinNotification()
    }

    static var pendingOCRText: String? {
        defaults.string(forKey: Key.pendingOCRText)
    }

    static var isBroadcastActive: Bool {
        get { defaults.bool(forKey: Key.broadcastActive) }
        set { defaults.set(newValue, forKey: Key.broadcastActive) }
    }

    // MARK: - 历史记录（主 App 读写）

    static func loadHistory() -> [TranslationRecord] {
        guard let data = defaults.data(forKey: Key.history),
              let records = try? JSONDecoder().decode([TranslationRecord].self, from: data)
        else { return [] }
        return records
    }

    static func saveHistory(_ records: [TranslationRecord]) {
        if let data = try? JSONEncoder().encode(Array(records.prefix(200))) {
            defaults.set(data, forKey: Key.history)
        }
    }

    // MARK: - 跨进程通知

    static func postDarwinNotification() {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterPostNotification(
            center,
            CFNotificationName(SharedConstants.darwinNotificationName as CFString),
            nil, nil, true
        )
    }
}
