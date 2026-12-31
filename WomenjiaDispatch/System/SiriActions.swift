import AppIntents

/// 不用打开 App，对 Siri 说“我们家派单今天有几单”，它就念出来
struct TodayIntent: AppIntent {
    static let title: LocalizedStringResource = "今天有几单"

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = AppModel.shared.store
        let now = Date()
        let words = DayBriefing.make(store.orders(on: now), day: now, now: now) { store.staffNames(of: $0) }
        return .result(dialog: "\(words)")
    }
}

/// 打开 App 并开始听
struct TalkIntent: AppIntent {
    static let title: LocalizedStringResource = "开始说话"
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        AppModel.shared.startMicrophone()
        return .result()
    }
}

struct DispatchShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: TodayIntent(),
            phrases: ["\(.applicationName)今天有几单", "问\(.applicationName)今天有几单"],
            shortTitle: "今天有几单",
            systemImageName: "list.bullet.rectangle"
        )
        AppShortcut(
            intent: TalkIntent(),
            phrases: ["用\(.applicationName)说话", "打开\(.applicationName)说话"],
            shortTitle: "开始说话",
            systemImageName: "mic.fill"
        )
    }
}
