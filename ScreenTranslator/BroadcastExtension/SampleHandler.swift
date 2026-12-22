import ReplayKit
import Vision
import CoreMedia
import CoreVideo

/// ReplayKit Broadcast Upload Extension 入口。
///
/// 工作方式：用户在系统广播选择器里选中本扩展后，系统把全屏画面帧
/// 送到这里。我们节流抽帧 -> Vision OCR -> 去重 -> 写入 App Group
/// 共享存储，并发 Darwin 通知让主 App 翻译。
///
/// 注意：扩展进程内存上限约 50MB，OCR 必须节流且避免同时处理多帧。
final class SampleHandler: RPBroadcastSampleHandler {

    private let ocrQueue = DispatchQueue(label: "com.example.ScreenTranslator.ocr", qos: .userInitiated)
    private var lastProcessedAt = Date.distantPast
    private var isProcessing = false
    private var lastNormalizedText = ""

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        SharedStore.isBroadcastActive = true
        lastNormalizedText = ""
    }

    override func broadcastPaused() {}

    override func broadcastResumed() {}

    override func broadcastFinished() {
        SharedStore.isBroadcastActive = false
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {
        guard sampleBufferType == .video,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer)
        else { return }

        // 节流：按用户设置的识别间隔抽帧
        let now = Date()
        guard now.timeIntervalSince(lastProcessedAt) >= SharedStore.recognitionInterval,
              !isProcessing
        else { return }
        lastProcessedAt = now
        isProcessing = true

        // CVPixelBuffer 是引用类型，异步使用前保留引用即可；
        // 系统帧池会复用缓冲，OCR 同步 perform 期间内容有效。
        ocrQueue.async { [weak self] in
            defer { self?.isProcessing = false }
            self?.recognizeText(in: pixelBuffer)
        }
    }

    private func recognizeText(in pixelBuffer: CVPixelBuffer) {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = SharedStore.ocrRecognitionLanguages
        // 忽略过小的文字（状态栏图标等），降低噪声
        request.minimumTextHeight = 0.012

        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return
        }

        guard let observations = request.results, !observations.isEmpty else { return }

        // 按从上到下排序（Vision 坐标原点在左下）
        let sorted = observations.sorted { $0.boundingBox.origin.y > $1.boundingBox.origin.y }
        let lines: [String] = sorted.compactMap { observation in
            guard let candidate = observation.topCandidates(1).first,
                  candidate.confidence > 0.3
            else { return nil }
            let text = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : text
        }
        guard !lines.isEmpty else { return }

        let fullText = lines.joined(separator: "\n")
        let normalized = Self.normalize(fullText)

        // 去重：与上一帧完全相同、或仅为上一帧子集时跳过，避免重复翻译
        guard normalized != lastNormalizedText,
              normalized.count >= 2
        else { return }
        lastNormalizedText = normalized

        SharedStore.savePendingOCRText(fullText)
    }

    private static func normalize(_ text: String) -> String {
        text
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .lowercased()
    }
}
