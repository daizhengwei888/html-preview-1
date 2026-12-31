import SwiftUI
import UIKit

/// 说话的地方。全屏最大的按钮就是麦克风，按一下就能说；打字走同一条路。
struct VoiceDock: View {
    @Environment(AppModel.self) private var app
    @State private var showsHistory = false

    var body: some View {
        VStack(spacing: 12) {
            TalkCard()
            if app.ui.isTyping {
                TypingBar()
                    .transition(.opacity)
            } else {
                bar.transition(.opacity)
            }
        }
        .frame(maxWidth: 640)
        .animation(Motion.paper, value: app.ui.isTyping)
    }

    private var bar: some View {
        HStack(spacing: 6) {
            side("keyboard", "打字") { app.ui.isTyping = true }
            VStack(spacing: 6) {
                MicrophoneButton()
                Text(verbatim: hint)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .contentTransition(.opacity)
            }
            .frame(minWidth: 210)
            side("text.bubble", "刚才说的") { showsHistory = true }
                .popover(isPresented: $showsHistory) { History() }
        }
        .padding(.horizontal, 12)
        .padding(.top, 12)
        .padding(.bottom, 10)
        .floatingPanel(34)
        .animation(Motion.tap, value: hint)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private var hint: String {
        switch app.voice.phase {
        case .off, .failed: return "按一下，直接说"
        case .preparing: return "稍等"
        case .speaking: return "点一下，让我停"
        case .listening: return app.voice.isAwake ? "在听，直接说" : "先喊“\(app.settings.wakeWord)”"
        }
    }

    private func side(_ icon: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.title2.weight(.medium)).frame(height: 30)
                Text(verbatim: title).font(.body.weight(.medium)).lineLimit(1)
            }
            .foregroundStyle(Theme.ink)
            .frame(minWidth: 96, minHeight: 84)
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
    }
}

// MARK: 麦克风

private struct MicrophoneButton: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let isListening = app.voice.phase == .listening
        Button { app.toggleMicrophone() } label: {
            ZStack {
                Circle().fill(paint)
                if case .preparing = app.voice.phase {
                    ProgressView().controlSize(.large).tint(.white)
                } else {
                    Image(systemName: icon)
                        .font(.system(size: 36, weight: .semibold))
                        .foregroundStyle(.white)
                        .contentTransition(.symbolEffect(.replace))
                }
            }
            .frame(width: 88, height: 88)
            .contentShape(.circle)
        }
        .buttonStyle(PressStyle())
        // 声波画在按钮后面，不占地方，也不挡手指
        .background {
            SoundRings(meter: app.voice.meter, isActive: isListening)
                .frame(width: 190, height: 190)
                .allowsHitTesting(false)
        }
        .animation(Motion.tap, value: app.voice.phase)
        .accessibilityLabel(app.voice.isOn ? "关掉麦克风" : "打开麦克风")
    }

    private var icon: String {
        switch app.voice.phase {
        case .off, .preparing, .failed: return "mic.fill"
        case .listening: return "waveform"
        case .speaking: return "stop.fill"
        }
    }

    private var paint: Color {
        switch app.voice.phase {
        case .off, .preparing, .failed, .speaking: return Theme.blueFill
        case .listening: return Theme.greenFill
        }
    }
}

/// 声音越大，圈越大。只有在听的时候才画，不听时一帧都不算，省电也不卡
private struct SoundRings: View {
    let meter: LevelMeter
    let isActive: Bool
    @State private var smooth = Smooth()

    var body: some View {
        let isStill = !isActive || Motion.isReduced
        TimelineView(.animation(minimumInterval: 1 / 60, paused: isStill)) { timeline in
            Canvas { context, size in
                guard isActive else { return }
                let level: CGFloat = isStill ? 0.2 : smooth.follow(meter.level)
                let clock = timeline.date.timeIntervalSinceReferenceDate
                let breath: CGFloat = isStill ? 0 : CGFloat(sin(clock * 2.4) + 1) * 2
                draw(&context, size, radius: 46 + breath + level * 46, strength: 0.14)
                draw(&context, size, radius: 46 + breath + level * 26, strength: 0.22)
            }
        }
        .opacity(isActive ? 1 : 0)
        .animation(Motion.paper, value: isActive)
    }

    private func draw(_ context: inout GraphicsContext, _ size: CGSize, radius: CGFloat, strength: Double) {
        let box = CGRect(x: size.width / 2 - radius, y: size.height / 2 - radius, width: radius * 2, height: radius * 2)
        context.fill(Path(ellipseIn: box), with: .color(Theme.greenFill.opacity(strength)))
    }

    /// 麦克风一秒只报十来次音量，中间的帧补平滑，看着才连贯
    private final class Smooth {
        private var value: CGFloat = 0

        func follow(_ goal: CGFloat) -> CGFloat {
            value += (goal - value) * (goal > value ? 0.32 : 0.09)
            return value
        }
    }
}

// MARK: 听到的、回答的、要点头的

/// 三样合在一张卡上：上面是话，下面是“好”和“不要”
private struct TalkCard: View {
    @Environment(AppModel.self) private var app
    /// 回答过了 20 秒就收起来，把地图让出来。这里记的是已经收起来的那句
    @State private var stale: UUID?
    @State private var example = 0

    private let examples = [
        "比如：明天下午两点，给张女士加一单保洁",
        "比如：七号单派给李阿姨",
        "比如：明天谁有空",
        "比如：把赵主任那单改到后天上午九点",
        "比如：李阿姨后天请假",
        "比如：这个月还有谁没给钱",
    ]

    var body: some View {
        let steps = Array(app.agent.pending.prefix(3))
        let words = self.words
        VStack(spacing: 0) {
            if words != nil || !steps.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    if let words {
                        line(words)
                            .id(words.kind)
                            .transition(.swap)
                    }
                    ForEach(steps) { step in
                        // 刚刚的回答里已经问过了，就不用把题目再写一遍
                        question(step, isAsked: steps.count == 1 && words?.isReply == true)
                            .transition(.swap)
                    }
                    if steps.count > 1 {
                        BigButton(title: "这 \(steps.count) 件都可以", look: .soft) { app.agent.confirm(steps) }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .clipShape(.rect(cornerRadius: 26))
                .solidPanel(26)
                // 卡片长高的时候，里面的字跟着卡片走，不会先跳到外面去
                .geometryGroup()
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(Motion.paper, value: words?.kind)
        .animation(Motion.paper, value: steps.map(\.id))
        .onChange(of: app.voice.isOn) { _, isOn in
            if isOn { example = (example + 1) % examples.count }
        }
        .task(id: app.agent.lines.last?.id) {
            guard let line = app.agent.lines.last else { return }
            let left = 20 - Date().timeIntervalSince(line.date)
            if left > 0 { try? await Task.sleep(for: .seconds(left)) }
            if !Task.isCancelled { stale = line.id }
        }
    }

    // MARK: 话

    private struct Words {
        /// 换了一种，就淡出旧的、淡入新的。同一种只是字在变，位置不动
        enum Kind: Hashable {
            /// 老板正在说的、和刚说完在等回答的，是同一句，留在原地
            case mine
            case reply(UUID)
            case notice
            case hint
        }

        let kind: Kind
        let text: String
        var ink = Theme.ink
        var isThinking = false

        var isReply: Bool { if case .reply = kind { return true } else { return false } }
    }

    private var words: Words? {
        if app.voice.phase == .listening, !app.voice.heard.isEmpty {
            return Words(kind: .mine, text: app.voice.heard)
        }
        if app.agent.isBusy, let said = app.agent.lines.last(where: { $0.speaker == .boss }) {
            return Words(kind: .mine, text: said.text, ink: Theme.soft, isThinking: true)
        }
        if case .failed(let message) = app.voice.phase { return Words(kind: .notice, text: message, ink: Theme.redText) }
        if case .preparing(let message) = app.voice.phase { return Words(kind: .notice, text: message, ink: Theme.soft) }
        if !app.voice.ignored.isEmpty {
            return Words(kind: .notice, text: "听到了，但没喊“\(app.settings.wakeWord)”，就没动。", ink: Theme.soft)
        }
        if let line = app.agent.lines.last, line.speaker == .agent, line.id != stale {
            return Words(kind: .reply(line.id), text: line.text)
        }
        if app.voice.phase == .listening, app.agent.pending.isEmpty {
            return Words(kind: .hint, text: examples[example], ink: Theme.soft)
        }
        return nil
    }

    private func line(_ words: Words) -> some View {
        HStack(alignment: .center, spacing: 14) {
            Text(verbatim: words.text)
                .font(words.kind == .mine ? .title2.weight(.semibold) : .title3.weight(.medium))
                .foregroundStyle(words.ink)
                .multilineTextAlignment(.leading)
                .lineLimit(6)
                .frame(maxWidth: .infinity, alignment: .leading)
            if words.kind == .mine {
                // 三个点的地方一开始就留好，开始想的时候字不会挪
                ThinkingDots(isActive: words.isThinking)
                    .opacity(words.isThinking ? 1 : 0)
                    .animation(Motion.tap, value: words.isThinking)
            }
            if words.isReply {
                Button { app.reader.speak(words.text) } label: {
                    LabeledIcon(icon: "speaker.wave.2.fill", title: "再念")
                }
                .buttonStyle(PressStyle())
            }
        }
    }

    // MARK: 要点头的事

    private func question(_ step: PendingStep, isAsked: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                if !isAsked {
                    Text(verbatim: step.title + "？")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(step.isRisky ? Theme.redText : Theme.ink)
                    if !step.warning.isEmpty {
                        Label { Text(verbatim: step.warning) } icon: { Image(systemName: "exclamationmark.triangle.fill") }
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Theme.redText)
                    }
                }
                Text(verbatim: step.detail)
                    .font(.body)
                    .foregroundStyle(Theme.soft)
            }
            HStack(spacing: 12) {
                BigButton(title: "不要", look: .soft) { app.agent.reject(step) }
                BigButton(title: step.isRisky ? "确定" : "好", icon: "checkmark", look: step.isRisky ? .danger : .main) {
                    app.agent.confirm([step])
                }
            }
        }
    }
}

/// 三个点轮流跳，表示在想
private struct ThinkingDots: View {
    let isActive: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !isActive || Motion.isReduced)) { timeline in
            HStack(spacing: 7) {
                ForEach(0..<3, id: \.self) { index in
                    let lift = max(0, sin(timeline.date.timeIntervalSinceReferenceDate * 5 - Double(index) * 0.8))
                    Circle()
                        .fill(Theme.blueFill)
                        .frame(width: 11, height: 11)
                        .offset(y: CGFloat(lift) * -4)
                        .opacity(0.45 + 0.55 * lift)
                }
            }
        }
        .accessibilityLabel("正在想")
        .accessibilityHidden(!isActive)
    }
}

// MARK: 打字

private struct TypingBar: View {
    @Environment(AppModel.self) private var app
    @State private var typed = ""
    /// 这段话是从微信粘贴来的客户消息
    @State private var isPasted = false
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(spacing: 12) {
            TextField("例如：明天九点给王先生加一单", text: $typed, axis: .vertical)
                .font(.title3)
                .lineLimit(1...5)
                .focused($isFocused)
                .submitLabel(.send)
                .onChange(of: typed) { old, new in
                    // 能写多行的输入框里，键盘上的“发送”会变成换行，这里把它当成发送
                    guard new == old + "\n" else { return }
                    typed = old
                    send()
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .background(Theme.press, in: .rect(cornerRadius: 18))
            HStack(spacing: 12) {
                Button("收起", action: close)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.blue)
                    .frame(minWidth: 84, minHeight: 52)
                PasteButton(payloadType: String.self) { texts in
                    typed = texts.joined(separator: "\n").trimmed
                    isPasted = !typed.isEmpty
                }
                .labelStyle(.titleAndIcon)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .tint(Theme.blueFill)
                Text("客户发来的微信，复制了贴进来就行")
                    .font(.subheadline)
                    .foregroundStyle(Theme.soft)
                    .lineLimit(2)
                Spacer(minLength: 0)
                BigButton(title: "发送", icon: "arrow.up", fills: false, isOff: typed.trimmed.isEmpty, action: send)
            }
        }
        .padding(14)
        .solidPanel(28)
        .onAppear { isFocused = true }
        .onChange(of: isFocused) { _, focused in
            if !focused, typed.trimmed.isEmpty { close() }
        }
    }

    private func close() {
        isFocused = false
        app.ui.isTyping = false
    }

    private func send() {
        let text = typed.trimmed
        guard !text.isEmpty else { return }
        let words = isPasted ? "这是客户在微信上发来的话，帮我加成订单：\(text)" : text
        typed = ""
        isPasted = false
        close()
        app.agent.take(words)
    }
}

// MARK: 说过的话

private struct History: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if app.agent.lines.isEmpty {
                    Text("还没说过话。按中间的大麦克风，直接说就行。")
                        .font(.title3)
                        .foregroundStyle(Theme.soft)
                }
                ForEach(app.agent.lines) { line in
                    let isBoss = line.speaker == .boss
                    Text(verbatim: line.text)
                        .font(.body)
                        .foregroundStyle(isBoss ? Color.white : Theme.ink)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)
                        .background(isBoss ? Theme.blueFill : Theme.press, in: .rect(cornerRadius: 18))
                        .frame(maxWidth: .infinity, alignment: isBoss ? .trailing : .leading)
                }
            }
            .padding(20)
        }
        .defaultScrollAnchor(.bottom)
        .frame(width: 480, height: 520)
    }
}
