import AVFoundation
import Foundation
import Observation

/// 把话念出来。比系统默认慢一点，用这台 iPad 上最自然的中文声音。
@MainActor
@Observable
final class Reader {
    private(set) var isSpeaking = false

    /// 开口前、念完后各叫一声，麦克风好跟着闭上、打开耳朵
    @ObservationIgnored var onStart: (() -> Void)?
    @ObservationIgnored var onEnd: (() -> Void)?
    /// 麦克风开着时，声音通道归麦克风管，这里不去动它
    @ObservationIgnored var isMicrophoneOpen = false

    private let settings: AppSettings
    private let mouth = AVSpeechSynthesizer()
    private let watcher = MouthWatcher()

    init(settings: AppSettings) {
        self.settings = settings
        mouth.delegate = watcher
        watcher.onSilence = { [weak self] in
            Task { @MainActor [weak self] in self?.finish() }
        }
    }

    func speak(_ text: String) {
        let words = text.trimmed
        guard !words.isEmpty else { return }
        onStart?()
        if !isMicrophoneOpen {
            let session = AVAudioSession.sharedInstance()
            try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try? session.setActive(true)
        }
        if mouth.isSpeaking { mouth.stopSpeaking(at: .immediate) }
        isSpeaking = true
        let utterance = AVSpeechUtterance(string: words)
        utterance.voice = SpokenVoice.best
        utterance.rate = settings.speaksSlowly ? 0.44 : 0.5
        mouth.speak(utterance)
    }

    func stop() { mouth.stopSpeaking(at: .immediate) }

    private func finish() {
        // 前一句被打断、后一句已经开始念，不算念完
        guard isSpeaking, !mouth.isSpeaking else { return }
        isSpeaking = false
        if !isMicrophoneOpen {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
        onEnd?()
    }
}

enum SpokenVoice {
    /// 系统里下载过“增强”或“高级”中文声音的，就用最好的那个
    static let best: AVSpeechSynthesisVoice? = {
        let better = AVSpeechSynthesisVoice.speechVoices().filter { voice in
            voice.language == "zh-CN" && voice.quality != .default
        }
        return better.max { $0.quality.rawValue < $1.quality.rawValue } ?? AVSpeechSynthesisVoice(language: "zh-CN")
    }()

    /// 第一次查声音列表有点慢，打开 App 时先在后台查好
    static func warmUp() {
        Task.detached(priority: .utility) { _ = best }
    }
}

/// 只负责报告“念完了”
private final class MouthWatcher: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
    var onSilence: (@Sendable () -> Void)?

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        onSilence?()
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        onSilence?()
    }
}
