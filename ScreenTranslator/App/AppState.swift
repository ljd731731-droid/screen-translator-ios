import Foundation
import Combine

/// 待翻译任务（交给 ContentView 的 .translationTask 处理）。
struct PendingTranslation: Identifiable, Equatable {
    let id = UUID()
    let sourceText: String
    let sourceCode: String
    let targetCode: String
}

@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    @Published var sourceLanguageCode: String {
        didSet { SharedStore.sourceLanguageCode = sourceLanguageCode }
    }
    @Published var targetLanguageCode: String {
        didSet { SharedStore.targetLanguageCode = targetLanguageCode }
    }
    @Published var recognitionInterval: Double {
        didSet { SharedStore.recognitionInterval = recognitionInterval }
    }

    @Published var latestRecord: TranslationRecord?
    @Published var history: [TranslationRecord] = []
    @Published var pendingTranslation: PendingTranslation?
    @Published var statusMessage: String = "尚未开始。点下方按钮开启屏幕广播后，切到任意 App 即可实时识别翻译。"
    @Published var isBroadcastActive: Bool = false

    /// Apple Translation 不可用时的回退服务（可替换为第三方 API 实现）。
    private let fallbackService: TranslationService = PlaceholderTranslationService()
    private var lastHandledText: String = ""

    private init() {
        sourceLanguageCode = SharedStore.sourceLanguageCode
        targetLanguageCode = SharedStore.targetLanguageCode
        recognitionInterval = SharedStore.recognitionInterval
        history = SharedStore.loadHistory()
        latestRecord = history.first
        isBroadcastActive = SharedStore.isBroadcastActive
        registerDarwinObserver()
    }

    // MARK: - 接收扩展发来的 OCR 文本

    private func registerDarwinObserver() {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterAddObserver(
            center,
            Unmanaged.passUnretained(self).toOpaque(),
            { _, _, _, _, _ in
                Task { @MainActor in
                    AppState.shared.handleNewOCRText()
                }
            },
            SharedConstants.darwinNotificationName as CFString,
            nil,
            .deliverImmediately
        )
    }

    func handleNewOCRText() {
        isBroadcastActive = SharedStore.isBroadcastActive
        guard let text = SharedStore.pendingOCRText,
              !text.isEmpty,
              text != lastHandledText
        else { return }
        lastHandledText = text

        let sourceCode = sourceLanguageCode == "auto"
            ? LanguageDetector.detect(text)
            : sourceLanguageCode

        // 源语言与目标语言相同则无需翻译
        if sourceCode == targetLanguageCode {
            completeTranslation(sourceText: text, translatedText: text,
                                sourceCode: sourceCode, targetCode: targetLanguageCode)
            return
        }

        if #available(iOS 18.0, *) {
            // 交给 ContentView 的 .translationTask（Apple Translation 框架）
            pendingTranslation = PendingTranslation(
                sourceText: text, sourceCode: sourceCode, targetCode: targetLanguageCode
            )
            statusMessage = "已识别到新文字，正在翻译…"
        } else {
            Task {
                let result = (try? await fallbackService.translate(
                    text, from: sourceCode, to: targetLanguageCode)) ?? ""
                completeTranslation(sourceText: text, translatedText: result,
                                    sourceCode: sourceCode, targetCode: targetLanguageCode)
            }
        }
    }

    /// 手动输入文本翻译（方便在主 App 内测试语言包是否可用）。
    func translateManually(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        lastHandledText = ""
        SharedStore.savePendingOCRText(trimmed)
        handleNewOCRText()
    }

    func completeTranslation(sourceText: String, translatedText: String,
                             sourceCode: String, targetCode: String) {
        let record = TranslationRecord(
            sourceText: sourceText,
            translatedText: translatedText,
            sourceLanguage: sourceCode,
            targetLanguage: targetCode
        )
        latestRecord = record
        history.insert(record, at: 0)
        if history.count > 200 { history = Array(history.prefix(200)) }
        SharedStore.saveHistory(history)
        statusMessage = "翻译完成（\(sourceCode) → \(targetCode)）"
        PiPManager.shared.update(text: translatedText)
    }

    func failTranslation(sourceText: String, sourceCode: String, targetCode: String, message: String) {
        statusMessage = message
        completeTranslation(
            sourceText: sourceText,
            translatedText: "[翻译失败] \(message) 请确认已在系统设置中下载对应语言包，或接入第三方翻译服务。",
            sourceCode: sourceCode, targetCode: targetCode
        )
    }

    func clearHistory() {
        history = []
        latestRecord = nil
        SharedStore.saveHistory([])
    }
}
