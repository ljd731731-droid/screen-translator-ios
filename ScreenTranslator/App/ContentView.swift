import SwiftUI
import ReplayKit
import UIKit
#if canImport(Translation)
import Translation
#endif

struct ContentView: View {
    @EnvironmentObject private var appState: AppState
    @ObservedObject private var pipManager = PiPManager.shared
    @State private var manualText: String = ""
    @State private var copiedRecordID: UUID?

    #if canImport(Translation)
    @State private var translationConfiguration: TranslationSession.Configuration?
    #endif

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    statusSection
                    languageSection
                    broadcastSection
                    pipSection
                    latestSection
                    manualSection
                    settingsSection
                    historySection
                }
                .padding()
            }
            .navigationTitle("屏幕翻译")
        }
        .modifier(AppleTranslationModifier(
            pending: appState.pendingTranslation,
            configuration: configurationBinding,
            onResult: { pending, translated in
                appState.completeTranslation(
                    sourceText: pending.sourceText,
                    translatedText: translated,
                    sourceCode: pending.sourceCode,
                    targetCode: pending.targetCode
                )
            },
            onFailure: { pending, message in
                appState.failTranslation(
                    sourceText: pending.sourceText,
                    sourceCode: pending.sourceCode,
                    targetCode: pending.targetCode,
                    message: message
                )
            }
        ))
        .onChange(of: appState.pendingTranslation) { _, pending in
            updateTranslationConfiguration(for: pending)
        }
    }

    // MARK: - Apple Translation 配置

    #if canImport(Translation)
    private var configurationBinding: Binding<TranslationSession.Configuration?> {
        $translationConfiguration
    }
    #else
    private var configurationBinding: Binding<Any?> { .constant(nil) }
    #endif

    private func updateTranslationConfiguration(for pending: PendingTranslation?) {
        #if canImport(Translation)
        guard #available(iOS 18.0, *), let pending else { return }
        let source = Locale.Language(identifier: pending.sourceCode)
        let target = Locale.Language(identifier: pending.targetCode)
        if var existing = translationConfiguration,
           existing.source == source, existing.target == target {
            existing.invalidate()   // 同一语言对再次触发翻译
            translationConfiguration = existing
        } else {
            translationConfiguration = TranslationSession.Configuration(source: source, target: target)
        }
        #endif
    }

    // MARK: - 界面分区

    private var statusSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Circle()
                    .fill(appState.isBroadcastActive ? Color.green : Color.gray)
                    .frame(width: 10, height: 10)
                Text(appState.isBroadcastActive ? "屏幕广播进行中" : "屏幕广播未开启")
                    .font(.headline)
            }
            Text(appState.statusMessage)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private var languageSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("语言").font(.headline)
            HStack {
                Picker("源语言", selection: $appState.sourceLanguageCode) {
                    ForEach(LanguageOption.all) { option in
                        Text(option.displayName).tag(option.code)
                    }
                }
                .pickerStyle(.menu)
                Image(systemName: "arrow.right")
                Picker("目标语言", selection: $appState.targetLanguageCode) {
                    ForEach(LanguageOption.targets) { option in
                        Text(option.displayName).tag(option.code)
                    }
                }
                .pickerStyle(.menu)
            }
        }
    }

    private var broadcastSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("实时屏幕翻译").font(.headline)
            Text("点下方按钮，在系统弹窗里选中「屏幕翻译」并开始广播，然后切到任意 App。停止广播：点屏幕顶部红色状态条，或在控制中心长按录屏按钮停止。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            BroadcastPickerView()
                .frame(width: 64, height: 64)
                .background(Color.accentColor.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 14))
        }
    }

    private var pipSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("悬浮译文（画中画）").font(.headline)
            Text("iOS 不允许真悬浮窗覆盖其他 App，这里用系统画中画小窗显示译文，可拖动缩放。先开启画中画，再切到其他 App。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            PiPHostView()
                .frame(height: 120)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            Button(pipManager.isPiPActive ? "关闭画中画" : "开启画中画译文窗") {
                if pipManager.isPiPActive {
                    pipManager.stopPiP()
                } else {
                    pipManager.startPiP()
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(!pipManager.isPiPSupported)
            if !pipManager.isPiPSupported {
                Text("当前设备不支持画中画。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var latestSection: some View {
        if let record = appState.latestRecord {
            VStack(alignment: .leading, spacing: 10) {
                Text("最新译文").font(.headline)
                recordCard(record)
            }
        }
    }

    private var manualSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("手动测试翻译").font(.headline)
            TextField("输入要翻译的文字", text: $manualText, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(1...4)
            Button("翻译") {
                appState.translateManually(manualText)
            }
            .buttonStyle(.bordered)
            .disabled(manualText.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    private var settingsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("设置").font(.headline)
            HStack {
                Text("识别间隔")
                Slider(value: $appState.recognitionInterval, in: 0.5...3.0, step: 0.5)
                Text(String(format: "%.1f 秒", appState.recognitionInterval))
                    .monospacedDigit()
            }
            Text("间隔越短越实时，但更耗电；扩展进程内存有限，建议 1 秒。")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("历史记录").font(.headline)
                Spacer()
                if !appState.history.isEmpty {
                    Button("清空", role: .destructive) { appState.clearHistory() }
                        .font(.subheadline)
                }
            }
            if appState.history.isEmpty {
                Text("暂无记录。开启广播后识别到的文字会出现在这里。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(appState.history) { record in
                    recordCard(record)
                }
            }
        }
    }

    private func recordCard(_ record: TranslationRecord) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(record.sourceLanguage) → \(record.targetLanguage)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(record.date, style: .time)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button {
                    UIPasteboard.general.string = record.translatedText
                    copiedRecordID = record.id
                } label: {
                    Image(systemName: copiedRecordID == record.id ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(.borderless)
            }
            Text(record.sourceText)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            Divider()
            Text(record.translatedText)
                .font(.body)
                .textSelection(.enabled)
        }
        .padding()
        .background(Color.secondary.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

// MARK: - Apple Translation 框架接入（iOS 18+）

/// 把 .translationTask 封装成 ViewModifier，低版本系统直接透传。
/// 首次使用某语言对时，系统会弹窗要求下载语言包（prepareTranslation）。
struct AppleTranslationModifier: ViewModifier {
    let pending: PendingTranslation?
    #if canImport(Translation)
    @Binding var configuration: TranslationSession.Configuration?
    #else
    @Binding var configuration: Any?
    #endif
    let onResult: (PendingTranslation, String) -> Void
    let onFailure: (PendingTranslation, String) -> Void

    func body(content: Content) -> some View {
        #if canImport(Translation)
        if #available(iOS 18.0, *) {
            content.translationTask(configuration) { session in
                guard let pending else { return }
                do {
                    try await session.prepareTranslation()
                    let response = try await session.translate(pending.sourceText)
                    await MainActor.run { onResult(pending, response.targetText) }
                } catch {
                    await MainActor.run {
                        onFailure(pending, "Apple Translation 不可用：\(error.localizedDescription)")
                    }
                }
            }
        } else {
            content
        }
        #else
        content
        #endif
    }
}

// MARK: - 系统广播选择器

/// RPSystemBroadcastPickerView：点击后弹出系统广播选择界面，
/// preferredExtension 指定默认选中我们的 Broadcast Extension。
struct BroadcastPickerView: UIViewRepresentable {
    func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
        let picker = RPSystemBroadcastPickerView(frame: CGRect(x: 0, y: 0, width: 64, height: 64))
        picker.preferredExtension = SharedConstants.broadcastExtensionBundleID
        picker.showsMicrophoneButton = false
        return picker
    }

    func updateUIView(_ uiView: RPSystemBroadcastPickerView, context: Context) {}
}

// MARK: - PiP 预览宿主视图

struct PiPHostView: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .black
        let layer = PiPManager.shared.displayLayer
        layer.frame = view.bounds
        layer.contentsScale = UIScreen.main.scale
        view.layer.addSublayer(layer)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        PiPManager.shared.displayLayer.frame = uiView.bounds
    }
}
