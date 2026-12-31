import AVFoundation
import Foundation
import Speech

/// 麦克风加本机语音识别。声音不离开 iPad，出来的只有文字。
final class SpeechListener: @unchecked Sendable {
    enum Event: Sendable {
        case text(String, isFinal: Bool)
        case ended(String?)
    }

    enum Trouble: LocalizedError {
        case noChinese, noFormat, noMicrophone

        var errorDescription: String? {
            switch self {
            case .noChinese: return "这台 iPad 不支持本机中文识别，可以先打字。"
            case .noFormat: return "中文识别模型还没准备好，连上网再试一次。"
            case .noMicrophone: return "没找到能用的麦克风。"
            }
        }
    }

    let meter = LevelMeter()

    private let engine = AVAudioEngine()
    private let mute = Mute()
    private var analyzer: SpeechAnalyzer?
    private var inputs: AsyncStream<AnalyzerInput>.Continuation?
    private var reader: Task<Void, Never>?

    var isRunning: Bool { engine.isRunning }

    /// 念回复的时候关掉耳朵，免得听到自己说话
    func setMuted(_ isMuted: Bool) { mute.set(isMuted) }

    /// - Parameters:
    ///   - words: 员工名、小区名这类容易听错的词
    ///   - status: 准备过程中给人看的提示
    func start(words: [String], status: @escaping @Sendable (String) -> Void) async throws -> AsyncStream<Event> {
        let chinese = Locale(identifier: "zh-CN")
        let (events, out) = AsyncStream.makeStream(of: Event.self)
        let module: any SpeechModule
        let read: @Sendable () async -> Void

        if SpeechTranscriber.isAvailable,
           let locale = await SpeechTranscriber.supportedLocale(equivalentTo: chinese) {
            let transcriber = SpeechTranscriber(
                locale: locale,
                transcriptionOptions: [],
                reportingOptions: [.volatileResults],
                attributeOptions: []
            )
            module = transcriber
            read = {
                do {
                    for try await result in transcriber.results {
                        out.yield(.text(String(result.text.characters), isFinal: result.isFinal))
                    }
                    out.yield(.ended(nil))
                } catch {
                    out.yield(.ended(error.localizedDescription))
                }
                out.finish()
            }
        } else if let locale = await DictationTranscriber.supportedLocale(equivalentTo: chinese) {
            // 老一点的 iPad 用听写那套模型
            let transcriber = DictationTranscriber(
                locale: locale,
                contentHints: [],
                transcriptionOptions: [],
                reportingOptions: [.volatileResults],
                attributeOptions: []
            )
            module = transcriber
            read = {
                do {
                    for try await result in transcriber.results {
                        out.yield(.text(String(result.text.characters), isFinal: result.isFinal))
                    }
                    out.yield(.ended(nil))
                } catch {
                    out.yield(.ended(error.localizedDescription))
                }
                out.finish()
            }
        } else {
            throw Trouble.noChinese
        }

        if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
            status("第一次用，正在下载中文识别模型")
            try await request.downloadAndInstall()
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]) else {
            throw Trouble.noFormat
        }

        let analyzer = SpeechAnalyzer(modules: [module])
        let context = AnalysisContext()
        context.contextualStrings[.general] = words
        try? await analyzer.setContext(context)

        let (sequence, continuation) = AsyncStream.makeStream(of: AnalyzerInput.self)
        inputs = continuation
        self.analyzer = analyzer
        // 先准备好接结果，再开始听，第一个字就不会丢
        reader = Task.detached { await read() }
        try await analyzer.start(inputSequence: sequence)
        try openMicrophone(format: format, inputs: continuation)
        return events
    }

    private func openMicrophone(format: AVAudioFormat, inputs: AsyncStream<AnalyzerInput>.Continuation) throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
        // 录音时也让“嘟”的提示音响出来
        try? session.setAllowHapticsAndSystemSoundsDuringRecording(true)
        try session.setActive(true, options: .notifyOthersOnDeactivation)

        let microphone = engine.inputNode
        let natural = microphone.outputFormat(forBus: 0)
        guard natural.sampleRate > 0, natural.channelCount > 0 else { throw Trouble.noMicrophone }

        let converter = SoundConverter(to: format)
        let mute = self.mute
        let meter = self.meter
        microphone.removeTap(onBus: 0)
        microphone.installTap(onBus: 0, bufferSize: 4096, format: natural) { buffer, _ in
            guard !mute.isOn else {
                meter.rest()
                return
            }
            meter.listen(to: buffer)
            guard let ready = converter.convert(buffer) else { return }
            inputs.yield(AnalyzerInput(buffer: ready))
        }
        engine.prepare()
        try engine.start()
    }

    /// 说完一句后，催它把还没定稿的字定下来
    func flush() async {
        try? await analyzer?.finalize(through: nil)
    }

    func stop() async {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        inputs?.finish()
        inputs = nil
        await analyzer?.cancelAndFinishNow()
        analyzer = nil
        reader?.cancel()
        reader = nil
        mute.set(false)
        meter.rest()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

/// 说话声音的大小，0 到 1。麦克风线程写，画波形时每一帧来读，不惊动界面的其他部分。
final class LevelMeter: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Float = 0

    var level: CGFloat {
        lock.lock()
        defer { lock.unlock() }
        return CGFloat(value)
    }

    func listen(to buffer: AVAudioPCMBuffer) {
        guard let samples = buffer.floatChannelData?[0] else { return }
        var sum: Float = 0
        var count: Float = 0
        // 每 4 个取 1 个，够用了
        for index in stride(from: 0, to: Int(buffer.frameLength), by: 4) {
            sum += samples[index] * samples[index]
            count += 1
        }
        guard count > 0 else { return }
        let decibels = 10 * log10(max(sum / count, 0.000_000_1))
        set(min(1, max(0, (decibels + 48) / 36)))
    }

    func rest() { set(0) }

    #if DEBUG
    func pretend(_ level: Float) { set(level) }
    #endif

    private func set(_ level: Float) {
        lock.lock()
        value = level
        lock.unlock()
    }
}

/// 静音开关，麦克风线程和界面线程都会碰它，所以加锁
private final class Mute: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    var isOn: Bool {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func set(_ isOn: Bool) {
        lock.lock()
        value = isOn
        lock.unlock()
    }
}

/// 把麦克风的声音转成识别模型要的格式。只在麦克风线程上用。
private final class SoundConverter: @unchecked Sendable {
    private final class Once: @unchecked Sendable { var isUsed = false }

    private let target: AVAudioFormat
    private var converter: AVAudioConverter?

    init(to target: AVAudioFormat) { self.target = target }

    func convert(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        if buffer.format == target { return buffer }
        if converter == nil || converter?.inputFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: target)
            converter?.primeMethod = .none
        }
        guard let converter else { return nil }

        let ratio = target.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 16
        guard let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return nil }

        let once = Once()
        var failure: NSError?
        let status = converter.convert(to: output, error: &failure) { _, state in
            if once.isUsed {
                state.pointee = .noDataNow
                return nil
            }
            once.isUsed = true
            state.pointee = .haveData
            return buffer
        }
        return status == .error || output.frameLength == 0 ? nil : output
    }
}
