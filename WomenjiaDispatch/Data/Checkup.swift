import Foundation

/// 一件要老板处理的事
struct Issue: Identifiable, Hashable {
    enum Kind: Int, Comparable {
        // 越靠前越急
        case overtime, clash, away, unassigned, travel, retell, tell, place, unpaid

        static func < (a: Kind, b: Kind) -> Bool { a.rawValue < b.rawValue }
    }

    let kind: Kind
    let orderID: UUID?
    var staffID: UUID?
    let date: Date
    let text: String

    var id: String { "\(kind.rawValue)-\(orderID?.uuidString ?? "all")-\(staffID?.uuidString ?? "")" }
}

/// 把会出错的地方自动挑出来：没派人、撞单、路上来不及、改了没通知……
enum Checkup {
    /// 只看接下来 36 小时，太远的先不吵人
    static let horizon: TimeInterval = 36 * 3600

    static func run(_ data: AppData, now: Date) -> [Issue] {
        let live = data.orders.filter { $0.isLive && $0.state == .open }
        let soon = live.filter { $0.end > now.addingTimeInterval(-86_400) && $0.start < now.addingTimeInterval(horizon) }
        let people = Dictionary(data.staff.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var issues: [Issue] = []

        for order in soon {
            let when = Fmt.dayName(order.start, now: now) + " " + Fmt.clock(order.start)
            let place = order.place.text.isEmpty ? order.customerName : order.place.text

            if order.staffIDs.isEmpty {
                issues.append(Issue(kind: .unassigned, orderID: order.id, date: order.start, text: "\(when) \(place)，还没派人"))
            } else if now >= order.end {
                issues.append(Issue(kind: .overtime, orderID: order.id, date: order.end, text: "\(place) 到点了，做完了吗？"))
            }

            // 已经开始的单，下面这些就不用再提醒了
            guard order.start > now else { continue }

            for id in order.staffIDs {
                guard let person = people[id] else { continue }
                if person.isOff(on: order.start) {
                    issues.append(Issue(kind: .away, orderID: order.id, staffID: id, date: order.start, text: "\(person.name) 请假了，\(when) \(place) 要换人"))
                } else if !order.hasTold(id) {
                    let again = order.wasToldBefore(id)
                    issues.append(Issue(
                        kind: again ? .retell : .tell,
                        orderID: order.id,
                        staffID: id,
                        date: order.start,
                        text: again ? "\(when) \(place) 改过了，要重新告诉\(person.name)" : "\(person.name) 还不知道 \(when) \(place)"
                    ))
                }
            }
            if order.place.coordinate == nil {
                issues.append(Issue(kind: .place, orderID: order.id, date: order.start, text: "\(place) 在地图上没找到"))
            } else if order.place.needsCheck {
                issues.append(Issue(kind: .place, orderID: order.id, date: order.start, text: "\(place) 的位置还没核对"))
            }
        }

        issues += routes(soon.filter { $0.end > now }, people: people)
        if let unpaid = unpaid(data, now: now) { issues.append(unpaid) }

        return issues.sorted { a, b in
            if a.kind != b.kind { return a.kind < b.kind }
            return a.date == b.date ? a.id < b.id : a.date < b.date
        }
    }

    /// 同一个人前后两单：时间叠在一起，或者路上来不及
    private static func routes(_ orders: [Order], people: [UUID: Staff]) -> [Issue] {
        var issues: [Issue] = []
        for (id, person) in people {
            let own = orders.filter { $0.staffIDs.contains(id) }.sorted(by: earlier)
            for (first, second) in zip(own, own.dropFirst()) {
                if second.start < first.end {
                    issues.append(Issue(
                        kind: .clash, orderID: second.id, staffID: id, date: second.start,
                        text: "\(person.name) \(Fmt.clock(second.start)) 撞单：\(first.no) 号和 \(second.no) 号"
                    ))
                    continue
                }
                guard let meters = first.place.distance(to: second.place) else { continue }
                let gap = second.start.timeIntervalSince(first.end) / 60
                let need = Road.minutes(meters)
                if gap < need {
                    issues.append(Issue(
                        kind: .travel, orderID: second.id, staffID: id, date: second.start,
                        text: "\(person.name) \(Fmt.clock(first.end)) 做完，\(Fmt.clock(second.start)) 要到\(second.place.text)，路上约 \(Int(need)) 分钟"
                    ))
                }
            }
        }
        return issues
    }

    private static func unpaid(_ data: AppData, now: Date) -> Issue? {
        let late = data.orders.filter { order in
            order.isLive && order.state == .done && !order.isPaid && (order.price ?? 0) > 0
                && order.end < now.addingTimeInterval(-86_400)
        }
        guard let oldest = late.map(\.end).min() else { return nil }
        let total = late.compactMap(\.price).reduce(0, +)
        return Issue(kind: .unpaid, orderID: nil, date: oldest, text: "\(late.count) 单做完还没收钱，共 \(Fmt.money(total))")
    }

    static func earlier(_ a: Order, _ b: Order) -> Bool {
        a.start == b.start ? a.no < b.no : a.start < b.start
    }
}

/// 路上要多久，粗算。近的按电瓶车，远的按开车或坐公交。
enum Road {
    static func minutes(_ meters: Double) -> Double {
        let real = meters * 1.35
        return (real < 12_000 ? real / 250 + 5 : real / 600 + 15).rounded()
    }

    static func text(_ meters: Double) -> String {
        meters < 1000 ? "\(Int((meters / 100).rounded()) * 100) 米" : String(format: "%.1f 公里", meters / 1000)
    }
}
