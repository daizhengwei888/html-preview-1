import Foundation

/// 固定客户：提前三周把单子排出来
enum Planner {
    static let daysAhead = 21

    /// 返回新排了几张
    @discardableResult
    static func extend(_ data: inout AppData, now: Date) -> Int {
        let calendar = Calendar.china
        let today = calendar.startOfDay(for: now)
        guard let limit = calendar.date(byAdding: .day, value: daysAhead, to: now) else { return 0 }
        var made = 0
        for index in data.plans.indices where !data.plans[index].isPaused {
            while data.plans[index].next <= limit {
                let plan = data.plans[index]
                // App 很久没打开时，过去的日子不补
                if plan.next >= today {
                    data.orders.append(occurrence(of: plan, no: data.nextNo, now: now))
                    data.nextNo += 1
                    made += 1
                }
                guard let next = calendar.date(byAdding: .day, value: 7 * max(1, plan.everyWeeks), to: plan.next) else { break }
                data.plans[index].next = next
            }
        }
        return made
    }

    private static func occurrence(of plan: Plan, no: Int, now: Date) -> Order {
        var order = plan.template
        order.id = UUID()
        order.no = no
        order.start = plan.next
        order.planID = plan.id
        order.state = .open
        order.isPaid = false
        order.payMethod = ""
        order.paidAt = nil
        order.told = [:]
        order.deletedAt = nil
        order.createdAt = now
        return order
    }

    /// 从这张单开始，每隔几周来一次
    static func begin(with id: UUID, everyWeeks: Int, in data: inout AppData, now: Date) {
        guard let index = data.orders.firstIndex(where: { $0.id == id }), everyWeeks > 0,
              let next = Calendar.china.date(byAdding: .day, value: 7 * everyWeeks, to: data.orders[index].start) else { return }
        var plan = Plan()
        plan.everyWeeks = everyWeeks
        plan.next = next
        data.orders[index].planID = plan.id
        plan.template = data.orders[index]
        data.plans.append(plan)
        extend(&data, now: now)
    }

    /// 停掉固定安排，这个时间以后还没做的单一起删掉
    static func stop(_ planID: UUID, after date: Date, in data: inout AppData, now: Date) {
        data.plans.removeAll { $0.id == planID }
        for index in data.orders.indices {
            let order = data.orders[index]
            guard order.planID == planID else { continue }
            data.orders[index].planID = nil
            if order.state == .open, order.start > date { data.orders[index].deletedAt = now }
        }
    }
}
