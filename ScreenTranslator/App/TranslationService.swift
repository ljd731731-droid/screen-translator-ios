import Foundation
import NaturalLanguage

/// 翻译服务抽象。
///
/// 默认实现走 Apple Translation 框架（iOS 18+，在 ContentView 里通过
/// SwiftUI 的 .translationTask 调用，因为该框架的会话与视图生命周期绑定）。
/// iOS 17.4 及以下、或语言包不可用时，回退到下面的占位服务。
///
/// 想接第三方翻译 API（DeepL / Google / 百度 / 腾讯等）时：
/// 1. 新建一个遵循 TranslationService 的类型，用 URLSession 发请求；
/// 2. API Key 不要写死在代码里，放 Keychain 或让用户在设置里填写；
/// 3. 在 AppState.fallbackService 处替换 PlaceholderTranslationService。
/// 本工程不包含、也不编造任何 API Key。
protocol TranslationService {
    func translate(_ text: String, from sourceCode: String, to targetCode: String) async throws -> String
}

/// 占位实现：明确告诉用户当前没有可用的翻译引擎，而不是假装翻译成功。
struct PlaceholderTranslationService: TranslationService {
    func translate(_ text: String, from sourceCode: String, to targetCode: String) async throws -> String {
        "[未配置翻译服务] 当前系统不支持 Apple Translation（需 iOS 18+ 并下载语言包），"
        + "或尚未接入第三方翻译 API。原文已保留在历史记录中。"
    }
}

enum LanguageDetector {
    /// 自动识别源语言，返回 BCP-47 代码；识别不出时返回 "en"。
    static func detect(_ text: String) -> String {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard let language = recognizer.dominantLanguage else { return "en" }
        switch language {
        case .simplifiedChinese: return "zh-Hans"
        case .traditionalChinese: return "zh-Hant"
        case .english: return "en"
        case .japanese: return "ja"
        case .korean: return "ko"
        case .spanish: return "es"
        case .french: return "fr"
        case .german: return "de"
        case .russian: return "ru"
        case .portuguese: return "pt"
        case .italian: return "it"
        default: return language.rawValue
        }
    }
}
