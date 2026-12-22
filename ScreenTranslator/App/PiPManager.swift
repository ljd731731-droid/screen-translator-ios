import AVKit
import UIKit
import CoreMedia
import CoreVideo

/// 画中画（PiP）译文悬浮窗。
///
/// iOS 不允许普通 App 在其他 App 上方显示真悬浮窗。业界通行做法是
/// 用系统画中画：把译文渲染成视频帧，喂给 AVSampleBufferDisplayLayer，
/// 再用 AVPictureInPictureController 以 PiP 形式悬浮在其他 App 之上。
/// 用户可以拖动、缩放、关闭这个小窗。
///
/// 限制：
/// - PiP 窗口由系统管理，尺寸/位置不能完全自定义；
/// - 需要主 App 保持运行（PiP 期间系统通常不会杀掉 App）；
/// - 部分系统版本下 sample-buffer PiP 需要音频会话处于 playback 类别。
@MainActor
final class PiPManager: NSObject, ObservableObject {
    static let shared = PiPManager()

    @Published var isPiPActive = false
    @Published var isPiPSupported = AVPictureInPictureController.isPictureInPictureSupported()

    let displayLayer = AVSampleBufferDisplayLayer()
    private var pipController: AVPictureInPictureController?
    private var renderTimer: Timer?
    private var currentText: String = "屏幕翻译\n开启广播后，译文会显示在这里。"
    private var frameCount: Int64 = 0

    private override init() {
        super.init()
        displayLayer.videoGravity = .resizeAspect
        displayLayer.backgroundColor = UIColor.black.cgColor
    }

    func update(text: String) {
        currentText = text
        enqueueFrame()
    }

    func startPiP() {
        guard isPiPSupported else { return }
        configureAudioSession()
        enqueueFrame()

        if pipController == nil {
            let source = AVPictureInPictureController.ContentSource(
                sampleBufferDisplayLayer: displayLayer,
                playbackDelegate: self
            )
            let controller = AVPictureInPictureController(contentSource: source)
            controller.delegate = self
            controller.requiresLinearPlayback = true
            pipController = controller
        }
        pipController?.startPictureInPicture()

        // 定时刷新帧，保持 PiP 内容为最新译文（也防止系统因无新帧暂停）
        renderTimer?.invalidate()
        renderTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.enqueueFrame() }
        }
    }

    func stopPiP() {
        pipController?.stopPictureInPicture()
        renderTimer?.invalidate()
        renderTimer = nil
    }

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback, options: [.mixWithOthers])
        try? session.setActive(true)
    }

    // MARK: - 把译文渲染成视频帧

    private func enqueueFrame() {
        let size = CGSize(width: 720, height: 405)
        guard let pixelBuffer = makePixelBuffer(size: size) else { return }
        drawText(currentText, in: pixelBuffer, size: size)

        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: 1),
            presentationTimeStamp: CMTime(value: frameCount, timescale: 1),
            decodeTimeStamp: .invalid
        )
        frameCount += 1

        var formatDescription: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescriptionOut: &formatDescription
        )
        guard let formatDescription else { return }

        var sampleBuffer: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescription: formatDescription,
            sampleTiming: &timing,
            sampleBufferOut: &sampleBuffer
        )
        guard let sampleBuffer else { return }

        if displayLayer.status == .failed {
            displayLayer.flush()
        }
        displayLayer.enqueue(sampleBuffer)
    }

    private func makePixelBuffer(size: CGSize) -> CVPixelBuffer? {
        var pixelBuffer: CVPixelBuffer?
        let attributes: [String: Any] = [
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
        ]
        CVPixelBufferCreate(
            kCFAllocatorDefault,
            Int(size.width), Int(size.height),
            kCVPixelFormatType_32ARGB,
            attributes as CFDictionary,
            &pixelBuffer
        )
        return pixelBuffer
    }

    private func drawText(_ text: String, in pixelBuffer: CVPixelBuffer, size: CGSize) {
        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }
        guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else { return }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: baseAddress,
            width: Int(size.width),
            height: Int(size.height),
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer),
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue
        ) else { return }

        // 背景
        context.setFillColor(UIColor(red: 0.08, green: 0.08, blue: 0.1, alpha: 1).cgColor)
        context.fill(CGRect(origin: .zero, size: size))

        // 文字（UIKit 绘制需要翻转坐标系）
        UIGraphicsPushContext(context)
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)

        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byWordWrapping
        paragraph.alignment = .left
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 34, weight: .medium),
            .foregroundColor: UIColor.white,
            .paragraphStyle: paragraph,
        ]
        let textRect = CGRect(x: 28, y: 24, width: size.width - 56, height: size.height - 48)
        (text as NSString).draw(in: textRect, withAttributes: attributes)
        UIGraphicsPopContext()
    }
}

// MARK: - AVPictureInPictureControllerDelegate

extension PiPManager: AVPictureInPictureControllerDelegate {
    nonisolated func pictureInPictureControllerWillStartPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        Task { @MainActor in self.isPiPActive = true }
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        Task { @MainActor in
            self.isPiPActive = false
            self.renderTimer?.invalidate()
            self.renderTimer = nil
        }
    }
}

// MARK: - AVPictureInPictureSampleBufferPlaybackDelegate

extension PiPManager: AVPictureInPictureSampleBufferPlaybackDelegate {
    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        setPlaying playing: Bool
    ) {}

    nonisolated func pictureInPictureControllerTimeRangeForPlayback(
        _ pictureInPictureController: AVPictureInPictureController
    ) -> CMTimeRange {
        CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity)
    }

    nonisolated func pictureInPictureControllerIsPlaybackPaused(
        _ pictureInPictureController: AVPictureInPictureController
    ) -> Bool { false }

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        didTransitionToRenderSize newRenderSize: CMVideoDimensions
    ) {}

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        skipByInterval skipInterval: CMTime,
        completion completionHandler: @escaping () -> Void
    ) {
        completionHandler()
    }
}
