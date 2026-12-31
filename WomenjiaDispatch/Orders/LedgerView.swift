import SwiftUI

/// 账本：这个月收了多少、谁还没给、每个员工做了多少小时
struct LedgerView: View {
    @Environment(AppModel.self) private var app
    @State private var month = Date()
    @State private var file: URL?

    var body: some View {
        let report = MonthReport.make(app.store.data, month: month)
        VStack(spacing: 0) {
            SheetTitle(title: "账本")
            ScrollView {
                VStack(spacing: 16) {
                    switcher
                    totals(report)
                    unpaid(report)
                    workers(report)
                    if let file {
                        ShareLink(item: file) {
                            Label("导出成表格，给会计或自己存", systemImage: "square.and.arrow.up")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Theme.blue)
                                .frame(maxWidth: .infinity, minHeight: 56)
                                .background(Theme.slip, in: .rect(cornerRadius: 16))
                        }
                        .buttonStyle(PressStyle())
                    }
                }
                .padding(20)
            }
        }
        .background(Theme.paper)
        .task(id: month) { file = export(report) }
    }

    private var switcher: some View {
        HStack {
            step("chevron.left", -1, "上个月")
            Text(verbatim: title)
                .font(.title2.weight(.bold))
                .foregroundStyle(Theme.ink)
                .contentTransition(.numericText())
                .frame(maxWidth: .infinity)
            step("chevron.right", 1, "下个月")
        }
    }

    private var title: String {
        let parts = Calendar.china.dateComponents([.year, .month], from: month)
        return "\(String(parts.year ?? 0)) 年 \(parts.month ?? 0) 月"
    }

    private func step(_ icon: String, _ change: Int, _ name: String) -> some View {
        Button {
            withAnimation(Motion.paper) {
                month = Calendar.china.date(byAdding: .month, value: change, to: month) ?? month
            }
        } label: {
            Image(systemName: icon)
                .font(.title2.weight(.bold))
                .foregroundStyle(Theme.blue)
                .frame(width: 72, height: 56)
                .background(Theme.slip, in: .rect(cornerRadius: 16))
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(Text(verbatim: name))
    }

    private func totals(_ report: MonthReport) -> some View {
        HStack(spacing: 14) {
            total("收到", Fmt.number(report.received) + " 元", Theme.greenText)
            total("还没收", Fmt.number(report.owed) + " 元", report.owed > 0 ? Theme.redText : Theme.soft)
            total("做完", "\(report.done.count) 单", Theme.ink)
        }
    }

    private func total(_ name: String, _ value: String, _ ink: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: name).font(.body.weight(.medium)).foregroundStyle(Theme.soft)
            Text(verbatim: value)
                .font(.title.weight(.bold))
                .foregroundStyle(ink)
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(Theme.slip, in: .rect(cornerRadius: 20))
    }

    @ViewBuilder
    private func unpaid(_ report: MonthReport) -> some View {
        if !report.unpaid.isEmpty {
            Card(title: "这些还没给钱") {
                ForEach(report.unpaid) { order in
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(verbatim: order.customerName.isEmpty ? order.place.text : order.customerName)
                                .font(.title3.weight(.bold))
                                .foregroundStyle(Theme.ink)
                            Text(verbatim: "\(Fmt.day(order.start)) \(order.serviceName)")
                                .font(.body)
                                .foregroundStyle(Theme.soft)
                            Spacer(minLength: 0)
                            Text(verbatim: Fmt.number(order.price ?? 0) + " 元")
                                .font(.title3.weight(.bold))
                                .foregroundStyle(Theme.redText)
                        }
                        HStack(spacing: 12) {
                            BigButton(title: "提醒一下", look: .soft) {
                                app.copyForCustomer(.owed, order)
                                app.ui.sheet = nil
                            }
                            BigButton(title: "收到了") { app.ui.sheet = .pay(order.id) }
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
        }
    }

    @ViewBuilder
    private func workers(_ report: MonthReport) -> some View {
        if !report.workers.isEmpty {
            let most = max(1, report.workers.map(\.hours).max() ?? 1)
            Card(title: "员工做了多少") {
                ForEach(report.workers) { worker in
                    HStack(spacing: 14) {
                        StaffBadge(name: worker.name, size: 40)
                        Text(verbatim: worker.name)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Theme.ink)
                            .frame(width: 110, alignment: .leading)
                        GeometryReader { geo in
                            Capsule()
                                .fill(Theme.blueFill)
                                .frame(width: max(10, geo.size.width * worker.hours / most), height: 14)
                                .frame(maxHeight: .infinity)
                        }
                        .frame(height: 40)
                        Text(verbatim: "\(worker.orders) 单，\(Fmt.number(worker.hours)) 小时")
                            .font(.body)
                            .foregroundStyle(Theme.ink)
                            .fixedSize()
                    }
                }
            }
        }
        if !report.methods.isEmpty {
            Card(title: "怎么收的") {
                ForEach(report.methods) { way in
                    HStack {
                        Text(verbatim: way.name).foregroundStyle(Theme.ink)
                        Spacer()
                        Text(verbatim: Fmt.number(way.total) + " 元").foregroundStyle(Theme.ink)
                    }
                    .font(.body.weight(.medium))
                    .frame(minHeight: 40)
                }
            }
        }
    }

    private func export(_ report: MonthReport) -> URL? {
        guard !report.done.isEmpty else { return nil }
        let text = report.csv { app.store.staffNames(of: $0).joined(separator: "、") }
        let name = String(Fmt.machineDay(month).prefix(7))
        let url = URL.temporaryDirectory.appending(path: "我们家账本-\(name).csv")
        do {
            try Data(text.utf8).write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }
}
