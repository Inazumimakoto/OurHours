@preconcurrency import AVFoundation
import Foundation

enum DayVideoEncoder {
    static let limit = 45 * 1024 * 1024
    struct Budget {
        let audio: Int
        let video: Int
        let longEdge: Int

        init(duration: Double, sound: Bool) {
            let available = Int(min(8_000_000, Double(40 * 1024 * 1024 * 8) * 0.94 / duration))
            audio = sound ? (available < 600_000 ? 64_000 : 96_000) : 0
            video = max(0, min(3_500_000, available - audio))
            longEdge = video >= 1_000_000 ? 1280 : video >= 500_000 ? 960 : 640
        }
    }

    static var pcmSettings: [String: Any] {
        [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 2,
         AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
         AVLinearPCMIsNonInterleaved: false]
    }

    static func preferredPresetIndex(estimates: [Int64]) -> Int? {
        // Unknown sizes (zero) are not evidence that a high-quality preset fits.
        estimates.firstIndex { $0 > 0 && $0 <= 40 * 1024 * 1024 } ?? estimates.indices.last
    }

    static func coversSourceDuration(_ exported: Double, source: Double) -> Bool {
        // Allow final-frame and audio packet rounding, but reject a shortened clip.
        exported.isFinite && exported > 0 && exported + min(0.1, source * 0.01) >= source
    }

    static func exportFallback(_ asset: AVAsset, to output: URL, progress: (@Sendable (Double) -> Void)?) async throws -> Bool {
        let presets = [AVAssetExportPresetHEVC1920x1080, AVAssetExportPreset1280x720, AVAssetExportPresetMediumQuality]
        var candidates: [AVAssetExportSession] = []
        var estimates: [Int64] = []
        for preset in presets {
            try Task.checkCancellation()
            guard await AVAssetExportSession.compatibility(ofExportPreset: preset, with: asset, outputFileType: .mp4),
                  let session = AVAssetExportSession(asset: asset, presetName: preset) else { continue }
            session.outputFileType = .mp4
            session.shouldOptimizeForNetworkUse = true
            let estimate = (try? await session.estimatedOutputFileLengthInBytes) ?? 0
            estimates.append(estimate)
            candidates.append(session)
        }
        guard let start = preferredPresetIndex(estimates: estimates) else { return false }
        for session in candidates[start...] {
            try Task.checkCancellation()
            let states = session.states(updateInterval: 0.2)
            let observer = Task {
                for await state in states {
                    if case let .exporting(value) = state { progress?(value.fractionCompleted) }
                }
            }
            defer { observer.cancel() }
            try await session.export(to: output, as: .mp4)
            try Task.checkCancellation()
            guard let size = try output.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 0 else { return false }
            if size <= limit { return true }
            // Retry only an actual overshoot, never shorten the requested time range.
            try FileManager.default.removeItem(at: output)
        }
        return false
    }

    static func encode(_ asset: AVAsset, duration: Double, progress: (@Sendable (Double) -> Void)?) async throws -> URL? {
        let output = URL.temporaryDirectory.appendingPathComponent("oh-video-\(UUID()).mp4")
        var keep = false
        defer { if !keep { try? FileManager.default.removeItem(at: output) } }
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { return nil }
        let audio = try await asset.loadTracks(withMediaType: .audio).first
        let budget = Budget(duration: duration, sound: audio != nil)
        let hdr = try await track.load(.mediaCharacteristics).contains(.containsHDRVideo)
        let formats = try await track.load(.formatDescriptions)
        let wideColor = formats.contains { format in
            let transfer = CMFormatDescriptionGetExtension(format, extensionKey: kCMFormatDescriptionExtension_TransferFunction) as? String
            return transfer == kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG as String ||
                transfer == kCMFormatDescriptionTransferFunction_SMPTE_ST_2084_PQ as String ||
                CMFormatDescriptionGetMediaSubType(format) == kCMVideoCodecType_DolbyVisionHEVC
        }
        do {
            // Preserve HDR transfer functions and Dolby Vision metadata through the system exporter.
            guard !hdr, !wideColor, budget.video >= 100_000 else { throw AVError(.formatUnsupported) }
            let size = try await track.load(.naturalSize)
            let transform = try await track.load(.preferredTransform)
            let scale = min(1, CGFloat(budget.longEdge) / max(size.width, size.height))
            let width = Int(size.width * scale) / 2 * 2
            let height = Int(size.height * scale) / 2 * 2
            guard width > 0 && height > 0 else { throw AVError(.formatUnsupported) }
            let reader = try AVAssetReader(asset: asset)
            let writer = try AVAssetWriter(outputURL: output, fileType: .mp4)
            writer.shouldOptimizeForNetworkUse = true
            let pump = VideoPump(reader, writer, duration: duration, progress: progress)
            #if targetEnvironment(simulator)
            let codecs: [AVVideoCodecType] = [.h264]
            #else
            let codecs: [AVVideoCodecType] = [.hevc, .h264]
            #endif
            let settings = codecs.map { codec -> [String: Any] in
                [AVVideoCodecKey: codec, AVVideoWidthKey: width, AVVideoHeightKey: height,
                 AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: budget.video]]
            }
            guard let selected = settings.first(where: { writer.canApply(outputSettings: $0, forMediaType: .video) }) else {
                throw AVError(.formatUnsupported)
            }
            let input = AVAssetWriterInput(mediaType: .video, outputSettings: selected)
            var orientation = transform
            orientation.tx *= scale
            orientation.ty *= scale
            input.transform = orientation
            try pump.add(track, settings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange], input: input)
            if let audio {
                let sound = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                    AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 2,
                    AVEncoderBitRateKey: budget.audio])
                try pump.add(audio, settings: pcmSettings, input: sound)
            }
            try await pump.run()
        } catch {
            try Task.checkCancellation()
            if (error as NSError).code == AVError.diskFull.rawValue { throw error }
            try? FileManager.default.removeItem(at: output)
            guard try await exportFallback(asset, to: output, progress: progress) else { return nil }
        }
        try Task.checkCancellation()
        guard let bytes = try output.resourceValues(forKeys: [.fileSizeKey]).fileSize, bytes > 0, bytes <= limit else { return nil }
        let exportedDuration = try await AVURLAsset(url: output).load(.duration)
        try Task.checkCancellation()
        guard coversSourceDuration(exportedDuration.seconds, source: duration) else { return nil }
        keep = true
        progress?(1)
        return output
    }
}

// All callbacks, including cancellation and completion, are serialized on queue.
// Append original presentation timestamps so variable-frame-rate clips retain timing.
private final class VideoPump: @unchecked Sendable {
    let reader: AVAssetReader
    let writer: AVAssetWriter
    let duration: Double
    let progress: (@Sendable (Double) -> Void)?
    private let queue = DispatchQueue(label: "OurHours.video.writer", qos: .userInitiated)
    private var continuation: CheckedContinuation<Void, Error>?
    private var finished = Set<Int>()
    private var cancelled = false
    private var finishing = false
    private var lastFraction = 0.0

    init(_ reader: AVAssetReader, _ writer: AVAssetWriter, duration: Double, progress: (@Sendable (Double) -> Void)?) {
        self.reader = reader
        self.writer = writer
        self.duration = duration
        self.progress = progress
    }

    func add(_ track: AVAssetTrack, settings: [String: Any], input: AVAssetWriterInput) throws {
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output), writer.canAdd(input) else { throw AVError(.formatUnsupported) }
        reader.add(output)
        writer.add(input)
    }

    func run() async throws {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                queue.async { [self] in
                    self.continuation = continuation
                    guard !cancelled else { return fail(CancellationError()) }
                    guard writer.startWriting(), reader.startReading() else {
                        return fail(writer.error ?? reader.error ?? AVError(.unknown))
                    }
                    writer.startSession(atSourceTime: .zero)
                    for (index, input) in writer.inputs.enumerated() {
                        input.requestMediaDataWhenReady(on: queue) { [weak self] in self?.drain(index) }
                    }
                }
            }
        } onCancel: {
            self.queue.async {
                self.cancelled = true
                if !self.finishing { self.fail(CancellationError()) }
            }
        }
    }

    private func fail(_ error: Error) {
        guard let continuation else { return }
        self.continuation = nil
        if reader.status == .reading { reader.cancelReading() }
        if writer.status == .writing { writer.cancelWriting() }
        continuation.resume(throwing: error)
    }

    private func drain(_ index: Int) {
        guard continuation != nil, !finished.contains(index) else { return }
        let input = writer.inputs[index]
        let output = reader.outputs[index]
        while input.isReadyForMoreMediaData {
            guard let sample = output.copyNextSampleBuffer() else {
                if reader.status == .failed { return fail(reader.error ?? AVError(.decodeFailed)) }
                input.markAsFinished()
                finished.insert(index)
                if finished.count == writer.inputs.count {
                    finishing = true
                    writer.finishWriting { [self] in
                        queue.async { [self] in
                            if writer.status == .completed {
                                continuation?.resume()
                                continuation = nil
                            } else { fail(writer.error ?? AVError(.unknown)) }
                        }
                    }
                }
                return
            }
            guard input.append(sample) else { return fail(writer.error ?? AVError(.unknown)) }
            if index == 0 {
                let fraction = min(0.99, sample.presentationTimeStamp.seconds / duration)
                if fraction - lastFraction >= 0.005 {
                    lastFraction = fraction
                    progress?(fraction)
                }
            }
        }
        if writer.status == .failed { fail(writer.error ?? AVError(.unknown)) }
    }
}
