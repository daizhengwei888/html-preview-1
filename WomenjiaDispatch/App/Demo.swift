#if DEBUG
import Foundation

/// 截图和测试用：带 -demo 启动时，数据放在临时文件夹，碰不到真的单子。
///   -demo -page 派人     打开某个页面
///   -demo -size 特大     换字号
///   -demo -dark          用深色看
@MainActor
enum Demo {
    static var isOn: Bool { CommandLine.arguments.contains("-demo") }
    static var isDark: Bool { isOn && CommandLine.arguments.contains("-dark") }

    static func folder() -> URL {
        let folder = URL.temporaryDirectory.appending(path: "demo-\(UUID().uuidString)", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private static func value(after key: String) -> String? {
        let words = CommandLine.arguments
        guard let index = words.firstIndex(of: key), words.indices.contains(index + 1) else { return nil }
        return words[index + 1]
    }

    static func begin(_ app: AppModel) {
        guard isOn else { return }
        if let size = value(after: "-size").flatMap(TextSize.init(rawValue:)) { app.settings.textSize = size }
        if app.store.data.orders.isEmpty, value(after: "-page") != "空的" {
            var data = SampleData.make(now: Date())
            data.isSample = false
            app.store.replaceAll(with: data, label: "截图用的单子")
        }
        let orders = app.store.orders(on: app.ui.day)
        app.ui.fit(orders)
        guard let first = orders.first, let staff = app.store.activeStaff.first else { return }
        let waiting = orders.first { $0.staffIDs.isEmpty } ?? first
        switch value(after: "-page") {
        case "展开": app.ui.reveal(orders.first { $0.state == .open } ?? first, meters: 4000)
        case "派人": app.ui.sheet = .assign(waiting.id)
        case "发派单": app.ui.sheet = .tell
        case "改时间": app.ui.sheet = .changeTime(waiting.id)
        case "收款": app.ui.sheet = .pay(first.id)
        case "新增": app.ui.sheet = .newOrder
        case "账本": app.ui.sheet = .ledger
        case "人员": app.ui.sheet = .people
        case "设置": app.ui.sheet = .settings
        case "家里人": app.ui.sheet = .family
        case "路线": app.focus(staff.id)
        case "打字": app.ui.isTyping = true
        case "听": app.voice.pretend(hearing: "明天下午两点，给郑老师加一单保洁")
        case "回答": Task { await add(app) }
        case "请假":
            app.store.addLeave(staff.id, from: Date(), to: Date())
        default: break
        }
    }

    private static let words = "明天下午两点，给张女士加一单保洁，在金华站"

    private static func add(_ app: AppModel, thinkingFor time: Duration = .zero) async {
        let tomorrow = Calendar.china.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        await app.agent.pretend(words, "add_order", [
            "customer": "张女士", "address": "金华站", "start": Fmt.machineDay(tomorrow) + " 14:00",
        ], thinkingFor: time)
    }

    /// 录像用：按麦克风时，照着一句现成的话演一遍，不真的录音，也不连网
    static func talk(_ app: AppModel) {
        Task {
            for count in 1...words.count {
                app.voice.pretend(hearing: String(words.prefix(count)))
                try? await Task.sleep(for: .milliseconds(95))
            }
            try? await Task.sleep(for: .milliseconds(700))
            app.voice.pretendDone()
            await add(app, thinkingFor: .seconds(1.2))
        }
    }
}
#endif
