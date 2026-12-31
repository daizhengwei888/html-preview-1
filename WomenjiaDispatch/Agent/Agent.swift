import Foundation
import Observation

struct ChatLine: Identifiable, Equatable {
    enum Speaker { case boss, agent }
    let id = UUID()
    let date = Date()
    let speaker: Speaker
    let text: String
}

/// 等老板点头的一步
struct PendingStep: Identifiable {
    let id = UUID()
    let title: String
    let detail: String
    var warning = ""
    var isRisky = false
    /// 助手自己提的建议。老板没理会、说了别的事，就自动收起来
    var isSuggestion = false
    /// 是在给哪张单派人。同一张单只留最新的一个
    var assignsOrderID: UUID?
    let run: @MainActor () -> String
}

/// 一条指令做完后的结果
struct Outcome {
    /// 给 AI 看的
    let forAI: String
    /// 能直接念给老板听的。有了它就不用再问 AI 一遍，回答快一半
    let forBoss: String?

    init(_ forAI: String, say forBoss: String? = nil) {
        self.forAI = forAI
        self.forBoss = forBoss
    }
}

/// 听懂一句话，决定调用哪条指令。新增直接做，其他的先弹确认。
@MainActor
@Observable
final class Agent {
    private(set) var lines: [ChatLine] = []
    private(set) var pending: [PendingStep] = []
    private(set) var isBusy = false

    @ObservationIgnored var onReply: ((String) -> Void)?
    /// 界面上的按钮能做的事，助手都通过它来做，结果和手点一样
    @ObservationIgnored weak var hands: AppModel?

    let store: Store
    let ui: UIState
    private let settings: AppSettings

    @ObservationIgnored private var turns: [[String: Any]] = []
    @ObservationIgnored private var waitingLine: [String] = []
    @ObservationIgnored private var lastActive = Date.distantPast
    /// 老板这次开口之前就在等确认的步骤
    @ObservationIgnored private var askedBefore: Set<UUID> = []
    /// 老板最近点过的同意和不同意，写进背景里告诉 AI
    @ObservationIgnored private var decisions: [String] = []

    init(store: Store, ui: UIState, settings: AppSettings) {
        self.store = store
        self.ui = ui
        self.settings = settings
    }

    // MARK: 收话

    func submit(_ spoken: String) async {
        guard let text = receive(spoken) else { return }
        await workThrough(text)
    }

    /// 麦克风和打字用这个。话一到，当场就摆上去、亮起“在想”，中间不会空一下
    func take(_ spoken: String) {
        guard let text = receive(spoken) else { return }
        Task { await workThrough(text) }
    }

    /// 收下一句话。当场能办的（“好”“不要”、排队）办掉，要问 AI 的返回来
    private func receive(_ spoken: String) -> String? {
        let text = spoken.trimmed
        guard !text.isEmpty else { return nil }
        lines.append(ChatLine(speaker: .boss, text: text))
        if lines.count > 80 { lines.removeFirst(lines.count - 80) }

        if !pending.isEmpty, let isYes = Self.yesOrNo(text) {
            if isYes { confirm(pending) } else { rejectAll() }
            return nil
        }
        guard !isBusy else {
            waitingLine.append(text)
            return nil
        }
        isBusy = settings.hasKey
        return text
    }

    private func workThrough(_ text: String) async {
        await answer(text)
        while !waitingLine.isEmpty {
            await answer(waitingLine.removeFirst())
        }
    }

    private func say(_ text: String) {
        lines.append(ChatLine(speaker: .agent, text: text))
        onReply?(text)
    }

    private func answer(_ text: String) async {
        guard settings.hasKey else {
            say("还差一步：让家里人在设置里填好 DeepSeek 的 Key，我才能听懂你说的话。")
            return
        }
        isBusy = true
        defer { isBusy = false }
        askedBefore = Set(pending.map(\.id))

        // 隔了一刻钟就当新话题，不再带着旧对话
        if Date().timeIntervalSince(lastActive) > 900 { turns = [] }
        lastActive = Date()
        keepRecentTurns()
        let mark = turns.count
        turns.append(["role": "user", "content": text])

        do {
            let words = try await work(on: text)
            // 上次的建议她没接话，说了别的事，就不再挂着
            pending.removeAll { $0.isSuggestion && askedBefore.contains($0.id) }
            say(words)
        } catch {
            // 出错就把这一轮撤掉，免得下次请求格式不完整
            turns.removeSubrange(mark...)
            say(error.localizedDescription)
        }
    }

    /// 来回几趟，直到事情办完，返回要说的话
    private func work(on text: String) async throws -> String {
        let tools = AgentTools.all(services: store.activeServices.map(\.name))
        for _ in 0..<6 {
            let system: [String: Any] = ["role": "system", "content": Briefing.make(store, ui, pending, decisions)]
            let reply = try await settings.client.send(messages: [system] + turns, tools: tools)
            turns.append(reply.message)
            guard !reply.calls.isEmpty else { return reply.text.isEmpty ? "好了。" : reply.text }

            var ready: [String] = []
            var needsMore = !Self.isSingle(text)
            for call in reply.calls {
                let outcome = await perform(call)
                turns.append(["role": "tool", "tool_call_id": call.id, "content": outcome.forAI])
                if let words = outcome.forBoss { ready.append(words) } else { needsMore = true }
            }
            // 只说了一件事、结果也已经是现成的话，就直接回答，省一趟来回
            if !needsMore {
                let words = ready.joined()
                turns.append(["role": "assistant", "content": words])
                return words
            }
        }
        return "这件事步骤太多，我先停在这里，你看看单子对不对。"
    }

    /// 一句话里是不是只说了一件事
    static func isSingle(_ text: String) -> Bool {
        let joints = ["然后", "还有", "再", "另外", "顺便", "同时", "接着", "并且", "以及", "都", "\n"]
        return text.count < 60 && !joints.contains { text.contains($0) }
    }

    /// 只带最近 8 轮，从老板说的话开始截
    private func keepRecentTurns() {
        let starts = turns.indices.filter { turns[$0]["role"] as? String == "user" }
        if starts.count > 8 { turns.removeFirst(starts[starts.count - 8]) }
    }

    /// 助手动手时，操作记录里写“助手”
    func asAssistant<T>(_ work: () -> T) -> T {
        store.hand = "助手"
        defer { store.hand = "手动" }
        return work()
    }

    // MARK: 确认

    func ask(_ step: PendingStep) -> Outcome {
        if let id = step.assignsOrderID { pending.removeAll { $0.assignsOrderID == id } }
        pending.append(step)
        return Outcome(
            "已弹出确认框：\(step.title)，\(step.detail)。\(step.warning)还没执行，在等老板确认。",
            say: step.warning + "\(step.title)，行吗？"
        )
    }

    /// 真正执行，说一句结果
    func confirm(_ steps: [PendingStep]) { say(carryOut(steps)) }

    private func carryOut(_ steps: [PendingStep]) -> String {
        let ids = Set(steps.map(\.id))
        pending.removeAll { ids.contains($0.id) }
        remember(steps, "同意了")
        return asAssistant { steps.map { $0.run() }.joined() }
    }

    func reject(_ step: PendingStep) {
        pending.removeAll { $0.id == step.id }
        remember([step], "没同意")
    }

    func rejectAll() {
        remember(pending, "没同意")
        pending = []
        say("好，不动。")
    }

    /// 老板换个说法表态时由 AI 来判断。只处理她开口之前就在等的步骤，AI 不能自己提、自己同意。
    func settle(agree: Bool) -> Outcome {
        let steps = pending.filter { askedBefore.contains($0.id) }
        guard !steps.isEmpty else { return Outcome("现在没有可以表态的步骤。刚弹出来的，要等老板下一句话。") }
        if agree {
            let words = carryOut(steps)
            return Outcome(words, say: words)
        }
        pending.removeAll { askedBefore.contains($0.id) }
        remember(steps, "没同意")
        return Outcome("已经取消这些步骤。", say: "好，不动。")
    }

    private func remember(_ steps: [PendingStep], _ answer: String) {
        decisions += steps.map { "\(answer)：\($0.title)，\($0.detail)" }
        if decisions.count > 6 { decisions.removeFirst(decisions.count - 6) }
    }

    /// 有确认框时，“好的”“不要”这类短话直接在本机处理，不用等 AI
    static func yesOrNo(_ text: String) -> Bool? {
        var word = text.bare.lowercased()
        // “对了，……”是另起话头，不算同意
        guard word != "对了" else { return nil }
        while word.count > 1, let last = word.last, "吧啊呀了的哦呢嘛啦嘞".contains(last) {
            word.removeLast()
        }
        let yes: Set<String> = [
            "确认", "确定", "好", "好好", "可以", "对", "对对", "是", "是是", "行", "行行", "没错", "成",
            "没问题", "嗯", "嗯嗯", "同意", "派", "要", "发", "就这样", "就她", "就他", "ok",
        ]
        let no: Set<String> = [
            "不", "不要", "不用", "不对", "不行", "不是", "不可以", "不派", "不发", "别", "先别", "先不", "先不要", "先不用",
            "取消", "算", "错", "等等", "等一下", "等会儿",
        ]
        if yes.contains(word) { return true }
        if no.contains(word) { return false }
        return nil
    }
}

#if DEBUG
extension Agent {
    /// 截图和测试用：不连网，当作 AI 已经听懂这句话、选好了指令
    func pretend(_ spoken: String, _ name: String, _ arguments: [String: Any], thinkingFor time: Duration = .zero) async {
        lines.append(ChatLine(speaker: .boss, text: spoken))
        isBusy = true
        defer { isBusy = false }
        if time > .zero { try? await Task.sleep(for: time) }
        let outcome = await perform(ToolCall(id: "demo", name: name, arguments: arguments))
        say(outcome.forBoss ?? outcome.forAI)
    }
}
#endif
