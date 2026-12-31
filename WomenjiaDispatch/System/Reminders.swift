import Foundation
import Observation
import UserNotifications

/// 一条要弹出来的提醒
struct Reminder: Hashable {
    let id: String
    let date: Date
    let title: String
    let text: String
}

/// 不开 App 也会响的提醒。全在这台 iPad 上排好，不用联网。
@MainActor
@Observable
final class Reminders {
    private(set) var isOn = false
    /// 以前点过“不允许”，只能到系统设置里打开
    private(set) var isRefused = false

    @ObservationIgnored private var waiting: Task<Void, Never>?
    private let center = UNUserNotificationCenter.current()

    func refresh() async {
        let status = await center.notificationSettings().authorizationStatus
        isOn = status == .authorized || status == .provisional
        isRefused = status == .denied
    }

    func ask() async {
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
        await refresh()
    }

    /// 单子一变就重排。连着改时只在停下来后排一次
    func plan(_ data: AppData, expiry: Date?) {
        waiting?.cancel()
        guard isOn, !data.isSample else { return }
        waiting = Task { [center] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            let list = await Task.detached(priority: .utility) {
                ReminderPlan.make(data, now: Date(), expiry: expiry)
            }.value
            guard !Task.isCancelled else { return }
            center.removeAllPendingNotificationRequests()
            for item in list {
                let content = UNMutableNotificationContent()
                content.title = item.title
                content.body = item.text
                content.sound = .default
                let parts = Calendar.china.dateComponents([.calendar, .timeZone, .year, .month, .day, .hour, .minute], from: item.date)
                let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
                try? await center.add(UNNotificationRequest(identifier: item.id, content: content, trigger: trigger))
            }
        }
    }
}

/// 该提醒什么、几点提醒
enum ReminderPlan {
    /// 系统最多只收 64 条，留点余量
    static let most = 60

    static func make(_ data: AppData, now: Date, expiry: Date?) -> [Reminder] {
        let calendar = Calendar.china
        let live = data.orders.filter { $0.isLive && $0.state == .open && $0.end > now }.sorted(by: Checkup.earlier)
        let names = Dictionary(data.staff.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        var list: [Reminder] = []

        for order in live.prefix(60) {
            let place = order.place.text.isEmpty ? order.customerName : order.place.text
            if order.staffIDs.isEmpty {
                list.append(Reminder(
                    id: "waiting-" + order.id.uuidString,
                    date: order.start.addingTimeInterval(-3600),
                    title: "还有 1 小时，这单没派人",
                    text: "\(Fmt.spokenClock(order.start)) \(place)"
                ))
            } else {
                let who = order.staffIDs.compactMap { names[$0] }.joined(separator: "、")
                list.append(Reminder(
                    id: "end-" + order.id.uuidString,
                    date: order.end,
                    title: "\(who)到点了",
                    text: "\(place)做完了吗？点开确认一下，顺便收钱。"
                ))
            }
        }

        // 每天傍晚五点半，看看明天
        for ahead in 0..<7 {
            guard let day = calendar.date(byAdding: .day, value: ahead, to: calendar.startOfDay(for: now)),
                  let evening = calendar.date(bySettingHour: 17, minute: 30, second: 0, of: day),
                  let next = calendar.date(byAdding: .day, value: 1, to: day) else { continue }
            let orders = live.filter { calendar.isDate($0.start, inSameDayAs: next) }
            guard !orders.isEmpty else { continue }
            let waiting = orders.filter(\.staffIDs.isEmpty).count
            let untold = Set(orders.flatMap { order in order.staffIDs.filter { !order.hasTold($0) } }).count
            var words = ["第一单\(Fmt.spokenClock(orders[0].start))"]
            if waiting > 0 { words.append("\(waiting) 单还没派人") }
            if untold > 0 { words.append("\(untold) 个人还没通知") }
            list.append(Reminder(
                id: "tomorrow-" + Fmt.machineDay(next),
                date: evening,
                title: "明天有 \(orders.count) 单",
                text: words.joined(separator: "，") + "。"
            ))
        }

        if let expiry, let warning = calendar.date(byAdding: .hour, value: -30, to: expiry) {
            list.append(Reminder(
                id: "expiry",
                date: warning,
                title: "派单 App 明天就打不开了",
                text: "让家里人用数据线连上电脑，在 Xcode 里再点一次运行。单子不会丢。"
            ))
        }

        return Array(list.filter { $0.date > now.addingTimeInterval(30) }.sorted { $0.date < $1.date }.prefix(most))
    }
}
