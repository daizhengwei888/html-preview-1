import SwiftUI

/// 改时间：选哪天、几点，撞单当场说
struct ChangeTimeSheet: View {
    let orderID: UUID
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var start = Date()
    @State private var hours = 3.0

    var body: some View {
        if let order = app.store.order(orderID) {
            VStack(spacing: 0) {
                SheetTitle(title: "改时间", detail: "\(order.no) 号单，\(order.place.text)")
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        TimePicker(start: $start, hours: $hours)
                        warnings(order)
                    }
                    .padding(20)
                }
                BigButton(title: "改成\(Fmt.dayName(start, now: app.ui.now))\(Fmt.spokenClock(start))") {
                    save(order)
                }
                .padding(20)
                .background(Theme.slip)
            }
            .background(Theme.paper)
            .onAppear {
                start = order.start
                hours = order.hours
            }
        }
    }

    @ViewBuilder
    private func warnings(_ order: Order) -> some View {
        ForEach(order.staffIDs, id: \.self) { id in
            let end = start.addingTimeInterval(hours * 3600)
            if let person = app.store.staff(id),
               let clash = app.store.clashes(staff: id, start: start, end: end, ignoring: order.id).first {
                Label {
                    Text(verbatim: "\(person.name)那时候在\(clash.place.text)，要到 \(Fmt.clock(clash.end))")
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                }
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.redText)
            }
        }
    }

    private func save(_ order: Order) {
        var changed = order
        changed.start = start
        changed.hours = hours
        changed.price = app.store.repriced(from: order, to: changed)
        app.store.save(changed, label: "\(order.no) 号单改时间")
        dismiss()
        app.ui.reveal(changed)
        app.ui.say("改到\(Fmt.dayName(start, now: app.ui.now))\(Fmt.spokenClock(start))了", undo: true)
    }
}

/// 选日子、选几点、做多久。都是大按钮和大滚轮
struct TimePicker: View {
    @Binding var start: Date
    @Binding var hours: Double
    @Environment(AppModel.self) private var app
    @State private var showsCalendar = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("哪一天").font(.title3.weight(.semibold)).foregroundStyle(Theme.ink)
            WrapLayout(spacing: 10) {
                ForEach(days, id: \.self) { day in
                    ChipToggle(title: Fmt.dayName(day, now: app.ui.now), isOn: calendar.isDate(day, inSameDayAs: start)) {
                        withAnimation(Motion.tap) { start = move(to: day) }
                    }
                }
                ChipToggle(title: isFar ? Fmt.dayName(start, now: app.ui.now) : "别的日子", isOn: isFar) { showsCalendar = true }
                    .popover(isPresented: $showsCalendar) {
                        DatePicker("日期", selection: Binding { start } set: { start = move(to: $0); showsCalendar = false }, displayedComponents: .date)
                            .datePickerStyle(.graphical)
                            .labelsHidden()
                            .frame(width: 380)
                            .padding(20)
                    }
            }

            Text("几点到").font(.title3.weight(.semibold)).foregroundStyle(Theme.ink)
            HStack(spacing: 0) {
                wheel(selection: hour, values: Array(6...21)) { Self.hourName($0) }
                wheel(selection: minute, values: [0, 15, 30, 45]) { $0 == 0 ? "整" : "\($0) 分" }
            }
            .frame(height: 170)
            .background(Theme.slip, in: .rect(cornerRadius: 18))

            Text("做多久").font(.title3.weight(.semibold)).foregroundStyle(Theme.ink)
            HStack(spacing: 14) {
                step("minus", -0.5, isOff: hours <= 0.5)
                Text(verbatim: "\(Fmt.number(hours)) 小时，到\(Fmt.spokenClock(start.addingTimeInterval(hours * 3600)))")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .contentTransition(.numericText())
                    .frame(maxWidth: .infinity)
                step("plus", 0.5, isOff: hours >= 24)
            }
        }
    }

    private var calendar: Calendar { .china }

    private var days: [Date] {
        let today = calendar.startOfDay(for: app.ui.now)
        return (0..<5).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
    }

    private var isFar: Bool { !days.contains { calendar.isDate($0, inSameDayAs: start) } }

    private func move(to day: Date) -> Date {
        let parts = calendar.dateComponents([.hour, .minute], from: start)
        return calendar.date(bySettingHour: parts.hour ?? 9, minute: parts.minute ?? 0, second: 0, of: day) ?? start
    }

    private var hour: Binding<Int> {
        Binding { min(21, max(6, calendar.component(.hour, from: start))) } set: { value in
            start = calendar.date(bySettingHour: value, minute: minute.wrappedValue, second: 0, of: start) ?? start
        }
    }

    private var minute: Binding<Int> {
        Binding { calendar.component(.minute, from: start) / 15 * 15 } set: { value in
            start = calendar.date(bySettingHour: hour.wrappedValue, minute: value, second: 0, of: start) ?? start
        }
    }

    /// 滚轮上写“下午 2 点”，不用在心里换算 14 点
    private static func hourName(_ hour: Int) -> String {
        let half = hour < 12 ? "上午" : hour == 12 ? "中午" : hour < 18 ? "下午" : "晚上"
        return "\(half) \(hour > 12 ? hour - 12 : hour) 点"
    }

    private func wheel(selection: Binding<Int>, values: [Int], title: @escaping (Int) -> String) -> some View {
        Picker("", selection: selection) {
            ForEach(values, id: \.self) { value in
                Text(verbatim: title(value)).font(.title2.weight(.medium)).tag(value)
            }
        }
        .pickerStyle(.wheel)
        .frame(maxWidth: .infinity)
    }

    private func step(_ icon: String, _ change: Double, isOff: Bool) -> some View {
        Button {
            withAnimation(Motion.tap) { hours = min(24, max(0.5, hours + change)) }
        } label: {
            Image(systemName: icon)
                .font(.title2.weight(.bold))
                .foregroundStyle(Theme.blue)
                .frame(width: 64, height: 60)
                .background(Theme.press, in: .rect(cornerRadius: 16))
        }
        .buttonStyle(PressStyle())
        .disabled(isOff)
        .opacity(isOff ? 0.4 : 1)
        .accessibilityLabel(change > 0 ? "加半小时" : "减半小时")
    }
}

/// 收到钱了：点怎么给的
struct PaySheet: View {
    let orderID: UUID
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    private let ways = [
        (name: "微信", icon: "message.fill"), (name: "现金", icon: "banknote.fill"),
        (name: "支付宝", icon: "qrcode"), (name: "银行转账", icon: "building.columns.fill"),
    ]

    var body: some View {
        if let order = app.store.order(orderID) {
            VStack(spacing: 0) {
                SheetTitle(title: "收到 \(Fmt.number(order.price ?? 0)) 元", detail: "\(order.customerName) \(order.serviceName)，怎么给的？")
                // 四个按钮把整张纸铺满，闭着眼也点得中
                Grid(horizontalSpacing: 14, verticalSpacing: 14) {
                    ForEach([0, 2], id: \.self) { first in
                        GridRow {
                            button(ways[first], order)
                            button(ways[first + 1], order)
                        }
                    }
                }
                .padding(20)
            }
            .background(Theme.paper)
        }
    }

    private func button(_ way: (name: String, icon: String), _ order: Order) -> some View {
        Button {
            app.store.pay(order.id, by: way.name)
            dismiss()
            app.ui.say("\(way.name)收到 \(Fmt.number(order.price ?? 0)) 元，记好了", undo: true)
        } label: {
            VStack(spacing: 14) {
                Image(systemName: way.icon).font(.system(size: 50))
                Text(verbatim: way.name).font(.title2.weight(.semibold))
            }
            .foregroundStyle(Theme.blue)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.slip, in: .rect(cornerRadius: 20))
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
    }
}

/// 固定客户：每周、每两周来一次的
struct PlansView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(spacing: 0) {
            SheetTitle(title: "固定客户", detail: "到日子自动排单，提前三周就能看到")
            ScrollView {
                VStack(spacing: 14) {
                    if app.store.data.plans.isEmpty {
                        Text("还没有固定客户。新增订单时，在“多久来一次”里选每周或每两周。")
                            .font(.title3)
                            .foregroundStyle(Theme.soft)
                            .padding(.vertical, 40)
                    }
                    ForEach(app.store.data.plans) { plan in row(plan) }
                }
                .padding(20)
            }
        }
        .background(Theme.paper)
    }

    private func row(_ plan: Plan) -> some View {
        let order = plan.template
        let names = order.staffIDs.compactMap { app.store.staff($0)?.name }.joined(separator: "、")
        return HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text(verbatim: "\(plan.rhythm)\(Fmt.weekday(order.start)) \(Fmt.spokenClock(order.start))")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(Theme.ink)
                Text(verbatim: "\(order.customerName) \(order.place.text)，\(order.serviceName)")
                    .font(.body)
                    .foregroundStyle(Theme.soft)
                Text(verbatim: names.isEmpty ? "还没定谁去" : "固定\(names)去")
                    .font(.body.weight(.medium))
                    .foregroundStyle(names.isEmpty ? Theme.yellowText : Theme.ink)
            }
            Spacer(minLength: 0)
            Button("不来了") { app.stopPlan(plan.id) }
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.redText)
                .padding(.horizontal, 16)
                .frame(minHeight: 52)
                .background(Theme.press, in: .rect(cornerRadius: 14))
        }
        .padding(18)
        .background(Theme.slip, in: .rect(cornerRadius: 20))
    }
}
