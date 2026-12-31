import Foundation

/// 派单候选人，和为什么推荐他
struct Candidate: Identifiable, Hashable {
    let person: Staff
    let reason: String
    /// 能不能去：撞单、请假、不会做，都算不能
    let isFree: Bool
    let score: Double

    var id: UUID { person.id }
}

enum Ranking {
    /// 有空的排前面。同样有空时，离得近、今天做得少的优先。
    static func candidates(for order: Order, in data: AppData) -> [Candidate] {
        let sameDay = data.orders.filter {
            $0.isLive && $0.id != order.id && $0.state != .cancelled
                && Calendar.china.isDate($0.start, inSameDayAs: order.start)
        }
        return data.staff.filter(\.isActive).map { person in
            judge(person, order, sameDay.filter { $0.staffIDs.contains(person.id) }.sorted(by: Checkup.earlier))
        }
        .sorted { $0.score == $1.score ? $0.person.name < $1.person.name : $0.score > $1.score }
    }

    private static func judge(_ person: Staff, _ order: Order, _ own: [Order]) -> Candidate {
        if person.isOff(on: order.start) {
            return Candidate(person: person, reason: "这天请假", isFree: false, score: -300)
        }
        if let clash = own.first(where: { $0.state == .open && $0.start < order.end && order.start < $0.end }) {
            return Candidate(
                person: person,
                reason: "\(Fmt.span(clash.start, clash.end)) 在\(clash.place.text)",
                isFree: false,
                score: -200
            )
        }

        var score = 100.0
        var words = ["有空"]
        if !person.can(order.serviceID) {
            score -= 60
            words.append("没标会做\(order.serviceName)")
        }

        let before = own.last { $0.end <= order.start }
        if let before, let meters = before.place.distance(to: order.place) {
            let gap = order.start.timeIntervalSince(before.end) / 60
            score -= min(40, meters / 400)
            if gap < Road.minutes(meters) {
                score -= 30
                words.append("上一单过来有点赶")
            } else {
                words.append("离上一单 \(Road.text(meters))")
            }
        }

        let hours = own.map(\.hours).reduce(0, +)
        score -= hours * 3
        words.append(hours == 0 ? "这天还没单" : "这天已有 \(Fmt.number(hours)) 小时")
        return Candidate(person: person, reason: words.joined(separator: "，"), isFree: true, score: score)
    }
}
