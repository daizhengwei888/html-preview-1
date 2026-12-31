import Foundation

/// 一个月的账
struct MonthReport {
    struct Worker: Identifiable {
        let id: UUID
        let name: String
        var orders = 0
        var hours = 0.0
    }

    /// 微信、现金各收了多少
    struct Way: Identifiable {
        let name: String
        let total: Double
        var id: String { name }
    }

    var month = Date()
    var done: [Order] = []
    var received = 0.0
    var owed = 0.0
    var unpaid: [Order] = []
    var workers: [Worker] = []
    var methods: [Way] = []

    static func make(_ data: AppData, month: Date) -> MonthReport {
        let calendar = Calendar.china
        var report = MonthReport()
        report.month = month
        report.done = data.orders
            .filter { $0.isLive && $0.state == .done && calendar.isDate($0.start, equalTo: month, toGranularity: .month) }
            .sorted(by: Checkup.earlier)

        var hands: [UUID: Worker] = [:]
        var ways: [String: Double] = [:]
        for order in report.done {
            let price = order.price ?? 0
            if order.isPaid {
                report.received += price
                ways[order.payMethod.isEmpty ? "没记方式" : order.payMethod, default: 0] += price
            } else if price > 0 {
                report.owed += price
                report.unpaid.append(order)
            }
            for id in order.staffIDs {
                let name = data.staff.first { $0.id == id }?.name ?? "已离职"
                var worker = hands[id] ?? Worker(id: id, name: name)
                worker.orders += 1
                worker.hours += order.hours
                hands[id] = worker
            }
        }
        report.workers = hands.values.sorted { $0.hours == $1.hours ? $0.name < $1.name : $0.hours > $1.hours }
        report.methods = ways.sorted { $0.value > $1.value }.map { Way(name: $0.key, total: $0.value) }
        return report
    }

    /// 表格文件，Excel 和 WPS 都能打开
    func csv(staff: (Order) -> String) -> String {
        var rows = ["单号,日期,时间,客户,电话,地址,服务,数量,员工,金额,收款,方式"]
        for order in done {
            let cells = [
                "\(order.no)", Fmt.machineDay(order.start), Fmt.span(order.start, order.end),
                order.customerName, order.phone, order.place.full, order.serviceName, order.amountText,
                staff(order), order.price.map(Fmt.number) ?? "", order.isPaid ? "已收" : "未收", order.payMethod,
            ]
            rows.append(cells.map(Self.quote).joined(separator: ","))
        }
        return "\u{FEFF}" + rows.joined(separator: "\r\n")
    }

    private static func quote(_ cell: String) -> String {
        guard cell.contains(",") || cell.contains("\"") || cell.contains("\n") else { return cell }
        return "\"" + cell.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
