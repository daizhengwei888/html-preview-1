import AudioToolbox
import AVFoundation
import Foundation
import Observation
import UIKit

/// 一直听着，说完一句就交出去一句。喊名字才算数，念回复时自动闭耳朵。
@MainActor
@Observable
final class Voice {
    enum Phase: Equatable {
        case off
        case preparing(String)
        case listening
        case speaking
        case failed(String)
    }

    private(set) var phase = Phase.off
    /// 正在听到的话
    private(set) var heard = ""
    /// 现在说话不用再喊名字
    private(set) var isAwake = false
    /// 听到了但没喊名字，所以没执行的那句
    private(set) var ignored = ""

    @ObservationIgnored var onCommand: ((String) -> Void)?

    private let settings: AppSettings
    private let reader: Reader
    private let listener = SpeechListener()
    /// 说话声音的大小，画波形用
    var meter: LevelMeter { listener.meter }

    @ObservationIgnored private var settled = ""
    @ObservationIgnored private var loose = ""
    /// 有一句没等到定稿就交出去了。在这个时间之前再送来的都是旧话，不能当成新指令。
    @ObservationIgnored private var staleUntil = Date.distantPast
    @ObservationIgnored private var lastHeardAt = Date.distantPast
    @ObservationIgnored private var awakeUntil = Date.distantPast
    @ObservationIgnored private var ignoredAt = Date.distantPast
    @ObservationIgnored private var isCommitting = false
    @ObservationIgnored private var session = 0
    /// 上一次关麦克风的收尾，做完了才能重新打开
    @ObservationIgnored private var closing: Task<Void, Never>?

    /// 停顿多久算说完一句。留长一点，说话慢也不会被打断
    private let pause: TimeInterval = 1.8
    /// 喊过名字、或刚回答完之后，多久内不用再喊
    private let grace: TimeInterval = 25

    init(settings: AppSettings, reader: Reader) {
        self.settings = settings
        self.reader = reader
        reader.onStart = { [weak self] in self?.shutEars() }
        reader.onEnd = { [weak self] in
            Task { @MainActor [weak self] in await self?.reopenEars() }
        }
    }

    var isOn: Bool {
        switch phase {
        case .off, .failed: return false
        case .preparing, .listening, .speaking: return true
        }
    }

    // MARK: 开关

    func start(words: [String]) {
        guard !isOn else { return }
        session += 1
        let mine = session
        phase = .preparing("正在打开麦克风")
        reader.stop()
        reader.isMicrophoneOpen = true
        reset()
        Task {
            await closing?.value
            guard await AVAudioApplication.requestRecordPermission() else {
                reader.isMicrophoneOpen = false
                phase = .failed("没有麦克风权限。到 iPad 的“设置”里找到“我们家派单”，打开麦克风。")
                return
            }
            do {
                let events = try await listener.start(words: words) { message in
                    Task { @MainActor in
                        guard self.session == mine, self.isOn else { return }
                        self.phase = .preparing(message)
                    }
                }
                guard session == mine, isOn else {
                    await listener.stop()
                    return
                }
                phase = .listening
                // 刚按下麦克风，肯定是有话要说，不用先喊名字
                awakeUntil = Date().addingTimeInterval(grace)
                isAwake = true
                AudioServicesPlaySystemSound(1113)
                UIApplication.shared.isIdleTimerDisabled = true
                Task { await watch(mine) }
                for await event in events {
                    guard session == mine else { return }
                    take(event)
                }
            } catch {
                await listener.stop()
                guard session == mine else { return }
                reader.isMicrophoneOpen = false
                phase = .failed(error.localizedDescription)
            }
        }
    }

    func stop() {
        session += 1
        phase = .off
        reader.isMicrophoneOpen = false
        reader.stop()
        reset()
        UIApplication.shared.isIdleTimerDisabled = false
        closing = Task { await listener.stop() }
    }

    private func reset() {
        settled = ""
        loose = ""
        staleUntil = .distantPast
        heard = ""
        ignored = ""
        awakeUntil = .distantPast
        isAwake = !settings.needsWakeWord
        isCommitting = false
    }

    private func fail(_ message: String) {
        session += 1
        phase = .failed(message)
        reader.isMicrophoneOpen = false
        heard = ""
        UIApplication.shared.isIdleTimerDisabled = false
        closing = Task { await listener.stop() }
    }

    // MARK: 听

    private func take(_ event: SpeechListener.Event) {
        switch event {
        case .ended(let reason):
            fail(reason.map { "语音识别停了：\($0)" } ?? "语音识别停了，点麦克风重新开始。")
        case .text(let text, isFinal: let isFinal):
            guard phase == .listening else { return }
            if Date() < staleUntil {
                if isFinal { staleUntil = .distantPast }
                return
            }
            if isFinal {
                loose = ""
                settled += text
            } else {
                loose = text
            }
            let now = settled + loose
            if now != heard {
                heard = now
                lastHeardAt = Date()
            }
        }
    }

    private func watch(_ mine: Int) async {
        while session == mine {
            try? await Task.sleep(for: .milliseconds(200))
            guard session == mine else { return }

            let awake = !settings.needsWakeWord || Date() < awakeUntil
            if isAwake != awake { isAwake = awake }
            if !ignored.isEmpty, Date().timeIntervalSince(ignoredAt) > 6 { ignored = "" }

            guard phase == .listening else { continue }
            if !listener.isRunning {
                fail("麦克风被占用了，点一下重新开始。")
                return
            }
            if !isCommitting, !heard.trimmed.isEmpty, Date().timeIntervalSince(lastHeardAt) > pause {
                await commit()
            }
        }
    }

    /// 停顿够久了，把这一句交出去
    private func commit() async {
        isCommitting = true
        await listener.flush()
        var waits = 0
        while !loose.isEmpty, waits < 12 {
            try? await Task.sleep(for: .milliseconds(50))
            waits += 1
        }
        let sentence = heard.trimmed
        if !loose.isEmpty { staleUntil = Date().addingTimeInterval(3) }
        settled = ""
        loose = ""
        heard = ""
        isCommitting = false
        deliver(sentence)
    }

    private func deliver(_ sentence: String) {
        guard !sentence.bare.isEmpty else { return }
        if settings.needsWakeWord, let command = WakeWord.cut(settings.wakeWord, from: sentence) {
            awakeUntil = Date().addingTimeInterval(grace)
            if command.bare.isEmpty {
                answer("在，你说")
            } else {
                onCommand?(command)
            }
        } else if !settings.needsWakeWord || Date() < awakeUntil {
            awakeUntil = Date().addingTimeInterval(grace)
            onCommand?(sentence)
        } else {
            ignored = sentence
            ignoredAt = Date()
        }
    }

    // MARK: 说

    /// 只有开着麦克风时才念回复，打字时不吵人
    func answer(_ text: String) {
        awakeUntil = Date().addingTimeInterval(grace)
        guard settings.speaksReplies, phase == .listening || phase == .speaking else { return }
        reader.speak(text)
    }

    /// 念的时候闭上耳朵，免得听到自己说话
    private func shutEars() {
        guard phase == .listening else { return }
        listener.setMuted(true)
        phase = .speaking
    }

    /// 念完后等一小会儿再开始听，免得把尾音听进去
    private func reopenEars() async {
        try? await Task.sleep(for: .milliseconds(350))
        guard phase == .speaking, !reader.isSpeaking else { return }
        settled = ""
        loose = ""
        heard = ""
        awakeUntil = Date().addingTimeInterval(grace)
        listener.setMuted(false)
        phase = .listening
    }
}

#if DEBUG
extension Voice {
    /// 截图用：装作正在听
    func pretend(hearing text: String) {
        phase = .listening
        heard = text
        isAwake = true
        meter.pretend(Float.random(in: 0.25...0.85))
    }

    func pretendDone() {
        heard = ""
        phase = .off
        meter.rest()
    }
}
#endif

enum WakeWord {
    /// 找到名字，返回名字后面的话。按拼音比，听成“小佳”也认。没喊名字返回 nil。
    static func cut(_ name: String, from sentence: String) -> String? {
        let word = Array(name.trimmed)
        let letters = Array(sentence)
        guard !word.isEmpty, letters.count >= word.count else { return nil }
        let sound = String(word).pinyin
        for start in 0...(letters.count - word.count) {
            let piece = String(letters[start..<(start + word.count)])
            guard piece.pinyin == sound else { continue }
            let rest = String(letters[(start + word.count)...])
            // “小家电”“小家具”不是在喊人
            if let next = rest.first, "电具庭子".contains(next) { continue }
            if !rest.bare.isEmpty { return rest.trimmingCharacters(in: .punctuationCharacters).trimmed }
            // 名字喊在最后，就用前面的话
            return String(letters[..<start]).trimmed
        }
        return nil
    }
}
