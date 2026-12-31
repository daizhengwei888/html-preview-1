import SwiftUI

struct MainView: View {
    @Environment(AppModel.self) private var app
    @State private var showsMap = true

    var body: some View {
        @Bindable var ui = app.ui
        GeometryReader { geo in
            if geo.size.width >= 960 {
                HStack(spacing: 0) {
                    DayPane()
                        .frame(width: min(450, max(390, geo.size.width * 0.36)))
                        .ignoresSafeArea(.keyboard)
                    Rectangle()
                        .fill(Theme.line)
                        .frame(width: 1)
                        .ignoresSafeArea()
                    MapStage()
                        .overlay(alignment: .top) { ToastView().padding(.top, 104) }
                }
            } else {
                // 竖着拿、或者分屏变窄时，单子和地图轮流看
                VStack(spacing: 0) {
                    HStack(spacing: 10) {
                        ChipToggle(title: "看单子", isOn: !showsMap) { withAnimation(Motion.paper) { showsMap = false } }
                        ChipToggle(title: "看地图", isOn: showsMap) { withAnimation(Motion.paper) { showsMap = true } }
                    }
                    .padding(.vertical, 10)
                    if showsMap {
                        MapStage().transition(.opacity)
                    } else {
                        DayPane()
                            .safeAreaInset(edge: .bottom) { VoiceDock().padding(12) }
                            .transition(.opacity)
                    }
                }
                .overlay(alignment: .top) { ToastView().padding(.top, 72) }
            }
        }
        .background(Theme.paper.ignoresSafeArea())
        .sheet(item: $ui.sheet) { sheet in
            SheetContent(sheet: sheet)
                .presentationSizing(.page)
                .presentationBackground(Theme.paper)
                .dynamicTypeSize(app.settings.textSize.value)
        }
        .onChange(of: app.ui.pickingOrderID) { _, id in
            if id != nil { showsMap = true }
        }
        .task { await app.open() }
    }
}

private struct SheetContent: View {
    let sheet: Sheet
    @Environment(AppModel.self) private var app

    var body: some View {
        switch sheet {
        case .newOrder: OrderEditor(order: blank, isNew: true)
        case .again(let id):
            if let order = app.store.order(id) { OrderEditor(order: repeated(order), isNew: true) }
        case .editOrder(let id):
            if let order = app.store.order(id) { OrderEditor(order: order, isNew: false) }
        case .changeTime(let id): ChangeTimeSheet(orderID: id)
        case .assign(let id): AssignSheet(orderID: id)
        case .pay(let id): PaySheet(orderID: id)
        case .tell: TellSheet()
        case .ledger: LedgerView()
        case .people: PeopleView()
        case .scan: ScanView()
        case .plans: PlansView()
        case .settings: SettingsView()
        case .family: SettingsView(opensFamily: true)
        }
    }

    /// 新单默认在左边正在看的那天，时间取下一个整点
    private var blank: Order {
        let calendar = Calendar.china
        let hour = calendar.component(.hour, from: Date())
        let isToday = calendar.isDateInToday(app.ui.day)
        let start = isToday ? min(max(hour + 1, 8), 20) : 9
        var order = Order()
        if let service = app.store.activeServices.first { order.use(service) }
        order.start = calendar.date(bySettingHour: start, minute: 0, second: 0, of: app.ui.day) ?? Date()
        return order
    }

    /// 老客户再约一次：内容照旧，时间放到明天同一个钟点
    private func repeated(_ old: Order) -> Order {
        let calendar = Calendar.china
        var order = Order()
        order.customerID = old.customerID
        order.customerName = old.customerName
        order.phone = old.phone
        order.place = old.place
        order.serviceID = old.serviceID
        order.serviceName = old.serviceName
        order.unit = old.unit
        order.quantity = old.quantity
        order.hours = old.hours
        order.price = old.price
        order.note = old.note
        order.care = old.care
        let clock = calendar.dateComponents([.hour, .minute], from: old.start)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: Date())) ?? Date()
        order.start = calendar.date(bySettingHour: clock.hour ?? 9, minute: clock.minute ?? 0, second: 0, of: tomorrow) ?? tomorrow
        return order
    }
}

/// 做完一步后，顶上出现的一条话，带撤销。停 8 秒，看得完、也来得及反悔
private struct ToastView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        if let toast = app.ui.toast {
            HStack(spacing: 12) {
                Text(verbatim: toast.text)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .padding(.leading, 10)
                if let id = toast.payOrderID {
                    button("收到了") { app.ui.sheet = .pay(id) }
                }
                if toast.opensWeChat {
                    button("打开微信") { app.openWeChat() }
                }
                if toast.canUndo {
                    button("撤销", isMain: false) { app.undo() }
                }
            }
            .padding(10)
            .solidPanel(26)
            .padding(.horizontal, 20)
            .id(toast.id)
            .transition(.move(edge: .top).combined(with: .opacity))
            .task(id: toast.id) {
                try? await Task.sleep(for: .seconds(8))
                if !Task.isCancelled, app.ui.toast?.id == toast.id {
                    withAnimation(Motion.paper) { app.ui.toast = nil }
                }
            }
        }
    }

    private func button(_ title: String, isMain: Bool = true, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(Motion.paper) { app.ui.toast = nil }
            action()
        } label: {
            Text(verbatim: title)
                .font(.body.weight(.semibold))
                .foregroundStyle(isMain ? Color.white : Theme.blue)
                .padding(.horizontal, 18)
                .frame(minHeight: 50)
                .background(isMain ? Theme.blueFill : Theme.press, in: .capsule)
        }
        .buttonStyle(PressStyle())
    }
}
