import Foundation

/// 复制到微信里发给员工的话。一个人一天的单合成一条，省得发好几遍。
enum StaffText {
    static func make(_ orders: [Order], for person: Staff, others: (Order) -> [String]) -> String {
        guard let first = orders.first else { return "" }
        var lines = ["【我们家家政】\(person.name)，\(Fmt.day(first.start)) \(Fmt.weekday(first.start))有 \(orders.count) 单"]
        for (index, order) in orders.enumerated() {
            lines.append("")
            lines.append(orders.count > 1 ? "第 \(index + 1) 单  \(Fmt.span(order.start, order.end))" : "时间：\(Fmt.span(order.start, order.end))")
            lines.append("地址：" + order.place.full)
            let customer = [order.customerName, order.phone].filter { !$0.isEmpty }
            if !customer.isEmpty { lines.append("客户：" + customer.joined(separator: " ")) }
            lines.append("要做：\(order.serviceName) \(order.amountText)")
            let mates = others(order).filter { $0 != person.name }
            if !mates.isEmpty { lines.append("一起去：" + mates.joined(separator: "、")) }
            if !order.care.isEmpty { lines.append("注意：" + careNote(order.care)) }
            if !order.note.isEmpty { lines.append("备注：" + order.note) }
            if let link = navigation(to: order.place) { lines.append("导航：" + link) }
        }
        lines.append("")
        lines.append("收到请回一声，谢谢。")
        return lines.joined(separator: "\n")
    }

    static func careNote(_ care: [String]) -> String {
        let gentle = ["有宝宝", "有孕妇", "有宠物"]
        let words = care.joined(separator: "、")
        return care.contains(where: gentle.contains) ? words + "，用温和的清洁剂" : words
    }

    /// 员工点开就能用高德导航。位置还没核对过就不放链接，免得把人带错地方。
    static func navigation(to place: Place) -> String? {
        guard let point = place.coordinate, !place.needsCheck else { return nil }
        let name = place.text.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        let position = String(format: "%.6f,%.6f", point.longitude, point.latitude)
        return "https://uri.amap.com/marker?position=\(position)&name=\(name)&src=womenjia&coordinate=gaode&callnative=1"
    }
}

/// 发给客户的话
enum CustomerText: String, CaseIterable, Identifiable {
    case booked = "告诉客户约好了"
    case remind = "提醒客户明天上门"
    case owed = "提醒客户付款"
    case thanks = "问问客户满不满意"

    var id: String { rawValue }

    func make(_ order: Order, staff: [String], hotline: String) -> String {
        let hello = (order.customerName.isEmpty ? "" : order.customerName) + "您好，"
        let when = "\(Fmt.day(order.start)) \(Fmt.weekday(order.start)) \(Fmt.span(order.start, order.end))"
        let who = staff.isEmpty ? "我们的阿姨" : staff.joined(separator: "、")
        let phone = hotline.isEmpty ? "" : "，电话 \(hotline)"
        switch self {
        case .booked:
            let money = order.price.map { "，费用 \(Fmt.number($0)) 元" } ?? ""
            return "\(hello)这里是我们家家政。已经帮您约好 \(when) 的\(order.serviceName)\(money)，地址是\(order.place.full)，\(who)上门。要改时间请提前告诉我们\(phone)。"
        case .remind:
            return "\(hello)提醒您，\(when) \(who)上门做\(order.serviceName)。家里有要特别注意的地方，提前跟我们说一声\(phone)。我们家家政"
        case .owed:
            let money = order.price.map { "一共 \(Fmt.number($0)) 元" } ?? "费用"
            return "\(hello)\(Fmt.day(order.start))的\(order.serviceName)已经做好了，\(money)，您方便的时候转给我们就行，谢谢您。我们家家政"
        case .thanks:
            return "\(hello)\(Fmt.day(order.start))的\(order.serviceName)您还满意吗？有没打扫到的地方跟我们说，马上安排\(phone)。我们家家政"
        }
    }
}

/// 念给老板听的话，和她眼睛看到的是一回事
enum DayBriefing {
    static func make(_ orders: [Order], day: Date, now: Date, names: (Order) -> [String]) -> String {
        let live = orders.filter { $0.state != .cancelled }
        let name = Fmt.dayName(day, now: now)
        guard !live.isEmpty else { return "\(name)没有单子。" }
        let open = live.filter { $0.state == .open }
        guard !open.isEmpty else { return "\(name)的 \(live.count) 单都做完了。" }

        var parts = ["\(name)一共 \(live.count) 单"]
        let waiting = open.filter(\.staffIDs.isEmpty).count
        if waiting > 0 { parts[0] += "，还有 \(waiting) 单没派人" }
        for order in open.prefix(8) {
            let people = names(order)
            let who = people.isEmpty ? "还没派人" : people.joined(separator: "和")
            let place = order.place.text.isEmpty ? order.customerName : order.place.text
            parts.append("\(Fmt.spokenClock(order.start))，\(place)，\(who)")
        }
        if open.count > 8 { parts.append("后面还有 \(open.count - 8) 单，看左边的单子") }
        return parts.joined(separator: "。") + "。"
    }
}
