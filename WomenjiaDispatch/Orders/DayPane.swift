import SwiftUI

/// 左边一栏：这一天的单子，和要处理的事
struct DayPane: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(spacing: 0) {
            DayHeader()
            WeekStrip()
            SlipList()
            BottomBar()
        }
        .background(Theme.paper.ignoresSafeArea())
    }
}

// MARK: 顶上

private struct DayHeader: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .center, spacing: 12) {
                Text(verbatim: Fmt.dayName(app.ui.day, now: app.ui.now))
                    .font(.largeTitle.weight(.bold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Spacer(minLength: 0)
                readButton
            }
            Text(verbatim: summary)
                .font(.body)
                .foregroundStyle(Theme.soft)
                .contentTransition(.numericText())
                .animation(Motion.paper, value: summary)
        }
        .padding(.horizontal, 18)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }

    private var readButton: some View {
        Button { app.readDayAloud() } label: {
            HStack(spacing: 8) {
                Image(systemName: app.reader.isSpeaking ? "stop.fill" : "speaker.wave.2.fill")
                    .contentTransition(.symbolEffect(.replace))
                Text(app.reader.isSpeaking ? "停" : "念给我听")
            }
            .font(.body.weight(.semibold))
            .foregroundStyle(Theme.blue)
            .lineLimit(1)
            .padding(.horizontal, 16)
            .frame(minHeight: 52)
            .background(Theme.press, in: .capsule)
        }
        .buttonStyle(PressStyle())
        .fixedSize()
    }

    private var summary: String {
        let live = app.shownOrders.filter { $0.state != .cancelled }
        let who = app.ui.focusStaffID.flatMap { app.store.staff($0) }.map { $0.name + " " } ?? ""
        guard !live.isEmpty else { return who + "没有单子" }
        let waiting = live.filter { $0.stage(at: app.ui.now) == .waiting }.count
        let left = live.filter { $0.state == .open }.count
        if left == 0 { return who + "\(live.count) 单都做完了" }
        return who + "\(live.count) 单" + (waiting > 0 ? "，\(waiting) 单还没派人" : "，都派好了")
    }
}

/// 一排日子，点哪天看哪天。格子里的数字是那天有几单，黄点表示还有没派的
private struct WeekStrip: View {
    @Environment(AppModel.self) private var app
    @Namespace private var glide
    @State private var showsCalendar = false

    var body: some View {
        HStack(spacing: 4) {
            ForEach(days, id: \.self) { day in cell(day) }
            Button { showsCalendar = true } label: {
                VStack(spacing: 4) {
                    Image(systemName: "calendar").font(.title3.weight(.medium))
                    Text("选日子").font(.footnote.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
                }
                .foregroundStyle(Theme.blue)
                .frame(maxWidth: .infinity, minHeight: 70)
                .contentShape(.rect)
            }
            .buttonStyle(PressStyle())
            .popover(isPresented: $showsCalendar) {
                DatePicker("日期", selection: picked, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    .frame(width: 380)
                    .padding(20)
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
        .animation(Motion.paper, value: app.ui.day)
    }

    private var picked: Binding<Date> {
        Binding { app.ui.day } set: { day in
            showsCalendar = false
            app.ui.show(day: day)
        }
    }

    /// 平时从今天排起；选了别的日子，就把那天放在中间
    private var days: [Date] {
        let calendar = Calendar.china
        let today = calendar.startOfDay(for: app.ui.now)
        let gap = calendar.dateComponents([.day], from: today, to: app.ui.day).day ?? 0
        let first = (0..<6).contains(gap) ? today : (calendar.date(byAdding: .day, value: -2, to: app.ui.day) ?? today)
        return (0..<6).compactMap { calendar.date(byAdding: .day, value: $0, to: first) }
    }

    private func cell(_ day: Date) -> some View {
        let isPicked = day == app.ui.day
        let orders = app.store.orders(on: day).filter { $0.state != .cancelled }
        let hasWaiting = orders.contains { $0.stage(at: app.ui.now) == .waiting }
        return Button { app.ui.show(day: day) } label: {
            VStack(spacing: 4) {
                Text(verbatim: Fmt.shortDay(day, now: app.ui.now))
                    .font(.footnote.weight(.medium))
                Text(verbatim: orders.isEmpty ? "–" : "\(orders.count)")
                    .font(.ticket(26))
                    .contentTransition(.numericText())
                Circle()
                    .fill(hasWaiting ? Theme.yellowFill : Color.clear)
                    .frame(width: 8, height: 8)
            }
            .lineLimit(1)
            .foregroundStyle(isPicked ? Color.white : Theme.ink)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity)
            .background {
                if isPicked {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Theme.blueFill)
                        .matchedGeometryEffect(id: "picked", in: glide)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(Text(verbatim: "\(Fmt.dayName(day, now: app.ui.now))，\(orders.count) 单"))
    }
}

// MARK: 单子

private struct SlipList: View {
    @Environment(AppModel.self) private var app
    @State private var showsClosed = false
    private static let top = "最上面"

    var body: some View {
        ScrollViewReader { reader in
            ZStack {
                ScrollView { slips }
                    .id(app.ui.day)
                    .transition(.asymmetric(
                        insertion: .move(edge: app.ui.dayStep > 0 ? .trailing : .leading).combined(with: .opacity),
                        removal: .opacity
                    ))
            }
            .onChange(of: app.ui.selectedOrderID) { _, id in
                guard let id else { return }
                if closed.contains(where: { $0.id == id }) { showsClosed = true }
                Task {
                    // 换了一天时，等新的一页排好再滚过去
                    try? await Task.sleep(for: .milliseconds(80))
                    withAnimation(Motion.paper) { reader.scrollTo(id, anchor: .top) }
                }
            }
            .onChange(of: app.ui.stampedOrderID) { _, id in
                // 盖了章的单子收走以后，回到最上面，下一件要处理的事就在那儿
                guard id == nil, app.ui.selectedOrderID == nil else { return }
                withAnimation(Motion.paper) { reader.scrollTo(Self.top, anchor: .top) }
            }
        }
        .frame(maxHeight: .infinity)
        .clipped()
    }

    private var slips: some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 6) { notices }.id(Self.top)
            if let person = focused { focusBar(person) }
            if open.isEmpty && closed.isEmpty { EmptyDay() }
            ForEach(open) { order in
                SlipView(order: order, isOpen: app.ui.selectedOrderID == order.id)
                    .padding(.top, 8)
                    .id(order.id)
                    .transition(.paper)
            }
            if !closed.isEmpty { closedGroup }
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.bottom, 24)
        .animation(Motion.paper, value: open.map(\.id))
        .animation(Motion.paper, value: closed.map(\.id))
    }

    private var orders: [Order] { app.shownOrders }

    /// 刚做完的那张先留在原处，盖上章，过一会儿再收进“做完的”里
    private var open: [Order] { orders.filter { $0.state == .open || $0.id == app.ui.stampedOrderID } }
    private var closed: [Order] { orders.filter { $0.state != .open && $0.id != app.ui.stampedOrderID } }
    private var focused: Staff? { app.ui.focusStaffID.flatMap { app.store.staff($0) } }

    @ViewBuilder
    private var notices: some View {
        if app.store.data.isSample { SampleBar() }
        if let problem = app.store.problem {
            Text(verbatim: problem)
                .font(.body.weight(.medium))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(Theme.redFill, in: .rect(cornerRadius: 16))
        }
        AttentionList()
    }

    private func focusBar(_ person: Staff) -> some View {
        HStack(spacing: 12) {
            StaffBadge(name: person.name, size: 36)
            Text(verbatim: "只看\(person.name)的单")
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.ink)
            Spacer(minLength: 0)
            Button("看全部") { app.focus(nil) }
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.blue)
                .frame(minHeight: 48)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(Theme.press, in: .rect(cornerRadius: 16))
    }

    private var closedGroup: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(Motion.paper) { showsClosed.toggle() }
            } label: {
                HStack {
                    Text(verbatim: "做完的 \(closed.count) 单")
                    Spacer()
                    Image(systemName: "chevron.down")
                        .rotationEffect(.degrees(showsClosed ? 180 : 0))
                }
                .font(.body.weight(.medium))
                .foregroundStyle(Theme.soft)
                .frame(minHeight: 48)
                .padding(.horizontal, 6)
                .contentShape(.rect)
            }
            .buttonStyle(PressStyle())
            if showsClosed {
                ForEach(closed) { order in
                    SlipView(order: order, isOpen: app.ui.selectedOrderID == order.id)
                        .padding(.top, 8)
                        .id(order.id)
                        .transition(.opacity)
                }
            }
        }
    }
}

private struct SampleBar: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("现在看到的是练习用的假单子，随便点。")
                .font(.body.weight(.medium))
                .foregroundStyle(Theme.onYellow)
            BigButton(title: "练好了，清空开始用", look: .soft) { app.clearSample() }
        }
        .padding(16)
        .background(Theme.yellowFill, in: .rect(cornerRadius: 16))
    }
}

private struct EmptyDay: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if app.store.data.orders.isEmpty && !FirstSteps.isDone(app) {
                FirstSteps()
            } else {
                Text("这天还没有单子")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                Text("按下面的大麦克风，直接说：“明天下午两点，给张女士加一单日常保洁”。")
                    .font(.body)
                    .foregroundStyle(Theme.soft)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.slip, in: .rect(cornerRadius: 16))
        .padding(.top, 6)
    }
}

/// 第一次打开：家里人照着做四步就能交给老板用
private struct FirstSteps: View {
    @Environment(AppModel.self) private var app

    static func isDone(_ app: AppModel) -> Bool {
        !app.store.data.staff.isEmpty && app.settings.hasKey && app.reminders.isOn && app.settings.hasCloudFolder
    }

    var body: some View {
        Text("开始用之前，先设好四样")
            .font(.title3.weight(.semibold))
            .foregroundStyle(Theme.ink)
        // Key 放第一步，拍本子录员工也要用它
        step(1, "让助手能听懂话", "去设置", isDone: app.settings.hasKey) { app.ui.sheet = .family }
        step(2, "录入员工", "去录入", isDone: !app.store.data.staff.isEmpty) { app.ui.sheet = .people }
        step(3, "到点会提醒", "打开", isDone: app.reminders.isOn) { Task { await app.reminders.ask() } }
        step(4, "单子多存一份", "去选", isDone: app.settings.hasCloudFolder) { app.ui.sheet = .family }
        // 录过员工就不露了，免得假单子把真名单盖掉
        if app.store.data.staff.isEmpty {
            BigButton(title: "先用假单子练一练", icon: "hand.tap", look: .soft) { app.loadSample() }
        }
    }

    private func step(_ number: Int, _ title: String, _ todo: String, isDone: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: isDone ? "checkmark.circle.fill" : "\(number).circle.fill")
                    .font(.title)
                    .foregroundStyle(isDone ? Theme.greenText : Theme.blue)
                    .contentTransition(.symbolEffect(.replace))
                Text(verbatim: title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(Theme.ink)
                Spacer()
                if !isDone { Text(verbatim: todo).font(.body.weight(.semibold)).foregroundStyle(Theme.blue) }
            }
            .frame(minHeight: 56)
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .disabled(isDone)
    }
}

// MARK: 底下

private struct BottomBar: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        HStack(spacing: 12) {
            BigButton(title: "新增", icon: "plus") { app.ui.sheet = .newOrder }
            BigButton(title: untold > 0 ? "发派单 \(untold)" : "发派单", icon: "paperplane.fill", look: .soft) {
                app.ui.sheet = .tell
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Theme.paper)
        .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
    }

    /// 这天还有几个员工没通知到
    private var untold: Int {
        let orders = app.store.orders(on: app.ui.day).filter { $0.state == .open && $0.end > app.ui.now }
        let people = orders.flatMap { order in order.staffIDs.filter { !order.hasTold($0) } }
        return Set(people).count
    }
}
