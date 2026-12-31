import SwiftUI

/// 员工和客户
struct PeopleView: View {
    @Environment(AppModel.self) private var app
    @State private var showsStaff = true
    @State private var keyword = ""
    @State private var staff: Staff?
    @State private var customer: Customer?

    var body: some View {
        VStack(spacing: 0) {
            SheetTitle(title: "人员")
            HStack(spacing: 10) {
                ChipToggle(title: "员工", isOn: showsStaff) { withAnimation(Motion.paper) { showsStaff = true } }
                ChipToggle(title: "客户", isOn: !showsStaff) { withAnimation(Motion.paper) { showsStaff = false } }
                Spacer()
                BigButton(title: "拍本子录入", icon: "camera", look: .soft, fills: false) { app.ui.sheet = .scan }
                BigButton(title: showsStaff ? "加员工" : "加客户", icon: "plus", fills: false) {
                    if showsStaff { staff = Staff() } else { customer = Customer() }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 8)
            ScrollView {
                LazyVStack(spacing: 12) {
                    if showsStaff { staffRows } else { customerRows }
                }
                .padding(20)
            }
        }
        .background(Theme.paper)
        .sheet(item: $staff) { person in
            StaffForm(person: person).presentationSizing(.page)
        }
        .sheet(item: $customer) { person in
            CustomerForm(person: person).presentationSizing(.page)
        }
    }

    @ViewBuilder
    private var staffRows: some View {
        if app.store.activeStaff.isEmpty {
            empty("还没有员工。点右上角“加员工”，或者把本子拍下来。")
        }
        ForEach(app.store.activeStaff) { person in
            row(person.name, status(of: person), badge: person.isOff(on: app.ui.now) ? Theme.grayFill : Theme.blueFill) {
                staff = person
            }
        }
    }

    private func status(of person: Staff) -> String {
        let today = app.store.orders(on: app.ui.now).filter { $0.staffIDs.contains(person.id) && $0.state != .cancelled }
        let work = person.isOff(on: app.ui.now) ? "今天请假" : today.isEmpty ? "今天没单" : "今天 \(today.count) 单"
        return [work, person.phone.spacedPhone, person.note].filter { !$0.isEmpty }.joined(separator: "，")
    }

    @ViewBuilder
    private var customerRows: some View {
        BigField(title: "找客户", prompt: "打名字、电话或小区", text: $keyword)
        if shownCustomers.isEmpty {
            empty(keyword.trimmed.isEmpty ? "还没有客户。新增订单时会自动记下来。" : "没找到。")
        }
        ForEach(shownCustomers) { person in
            row(person.name, [person.place.full, person.phone.spacedPhone].filter { !$0.isEmpty }.joined(separator: "，"), badge: Theme.grayFill) {
                customer = person
            }
        }
    }

    private var shownCustomers: [Customer] {
        keyword.trimmed.isEmpty ? app.store.data.customers.reversed() : app.store.matchCustomers(keyword)
    }

    private func empty(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.title3)
            .foregroundStyle(Theme.soft)
            .multilineTextAlignment(.center)
            .padding(.vertical, 50)
    }

    private func row(_ name: String, _ detail: String, badge: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 16) {
                StaffBadge(name: name, size: 50, fill: badge)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: name).font(.title3.weight(.bold)).foregroundStyle(Theme.ink)
                    Text(verbatim: detail)
                        .font(.body)
                        .foregroundStyle(Theme.soft)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.body.weight(.semibold)).foregroundStyle(Theme.line)
            }
            .padding(16)
            .background(Theme.slip, in: .rect(cornerRadius: 18))
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
    }
}

// MARK: 员工

private struct StaffForm: View {
    @State var person: Staff
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var from = Date()
    @State private var to = Date()
    @State private var isAddingLeave = false
    @State private var asksToRemove = false

    var body: some View {
        VStack(spacing: 0) {
            SheetTitle(title: isNew ? "加员工" : person.name, isDirty: isDirty)
            ScrollView {
                VStack(spacing: 16) {
                    Card {
                        HStack(alignment: .top, spacing: 14) {
                            BigField(title: "名字", prompt: "例如 李阿姨", text: $person.name)
                            BigField(title: "电话", text: $person.phone, keyboard: .phonePad)
                        }
                        BigField(title: "备注", prompt: "例如 会擦高层玻璃", text: $person.note, lines: 1...3)
                    }
                    Card(title: "会做什么") {
                        WrapLayout(spacing: 10) {
                            ChipToggle(title: "都会", isOn: person.skills.isEmpty) {
                                withAnimation(Motion.tap) { person.skills = [] }
                            }
                            ForEach(app.store.activeServices) { service in
                                let isOn = person.skills.contains(service.id)
                                ChipToggle(title: service.name, isOn: isOn) {
                                    withAnimation(Motion.tap) {
                                        if isOn { person.skills.removeAll { $0 == service.id } } else { person.skills.append(service.id) }
                                    }
                                }
                            }
                        }
                    }
                    leaves
                    if !isNew {
                        BigButton(title: "\(person.name)不做了", look: .danger) { asksToRemove = true }
                    }
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            BigButton(title: isBlank ? "先填名字" : "保存", isOff: isBlank) {
                person.name = person.name.trimmed
                app.store.save(person)
                dismiss()
            }
            .padding(20)
            .background(Theme.slip)
        }
        .background(Theme.paper)
        .alert("\(person.name)真的不做了吗？", isPresented: $asksToRemove) {
            Button("还在做", role: .cancel) { }
            Button("不做了", role: .destructive) {
                app.store.remove(person)
                dismiss()
            }
        } message: {
            Text("会移出名单，以前的单子还留着。")
        }
    }

    private var isNew: Bool { app.store.staff(person.id) == nil }
    private var isBlank: Bool { person.name.trimmed.isEmpty }
    private var isDirty: Bool { app.store.staff(person.id).map { $0 != person } ?? !isBlank }

    private var leaves: some View {
        Card(title: "请假") {
            ForEach(person.leaves, id: \.self) { leave in
                HStack {
                    Text(verbatim: name(of: leave)).font(.body.weight(.medium)).foregroundStyle(Theme.ink)
                    Spacer()
                    Button("删掉") {
                        withAnimation(Motion.paper) { person.leaves.removeAll { $0 == leave } }
                    }
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.redText)
                    .frame(minHeight: 48)
                }
            }
            if isAddingLeave {
                HStack(spacing: 20) {
                    DatePicker("从", selection: $from, displayedComponents: .date)
                    DatePicker("到", selection: $to, in: from..., displayedComponents: .date)
                }
                .font(.body.weight(.medium))
                BigButton(title: "就这几天", look: .soft) {
                    withAnimation(Motion.paper) {
                        person.leaves.append(Leave(from: from, to: max(from, to)))
                        isAddingLeave = false
                    }
                }
            } else {
                BigButton(title: "加请假", icon: "calendar.badge.plus", look: .soft) {
                    withAnimation(Motion.paper) { isAddingLeave = true }
                }
            }
        }
    }

    private func name(of leave: Leave) -> String {
        let first = Fmt.day(leave.from)
        let last = Fmt.day(leave.to)
        return first == last ? first + " " + Fmt.weekday(leave.from) : "\(first) 到 \(last)"
    }
}

// MARK: 客户

private struct CustomerForm: View {
    @State var person: Customer
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var asksToRemove = false

    var body: some View {
        VStack(spacing: 0) {
            SheetTitle(title: saved == nil ? "加客户" : person.name, isDirty: isDirty)
            ScrollView {
                VStack(spacing: 16) {
                    if let last = history.last {
                        BigButton(title: "照上次再约一单", icon: "arrow.clockwise", look: .yellow) {
                            app.ui.sheet = .again(last.id)
                        }
                    }
                    Card {
                        HStack(alignment: .top, spacing: 14) {
                            BigField(title: "称呼", prompt: "例如 张女士", text: $person.name)
                            BigField(title: "电话", text: $person.phone, keyboard: .phonePad)
                        }
                        BigField(title: "小区、路名或单位", text: $person.place.text)
                        BigField(title: "几栋几单元几室", text: $person.place.room)
                        BigField(title: "备注", text: $person.note, lines: 1...3)
                    }
                    Card(title: "家里要注意的") {
                        WrapLayout(spacing: 10) {
                            ForEach(Customer.careChoices, id: \.self) { choice in
                                let isOn = person.care.contains(choice)
                                ChipToggle(title: choice, isOn: isOn) {
                                    withAnimation(Motion.tap) {
                                        if isOn { person.care.removeAll { $0 == choice } } else { person.care.append(choice) }
                                    }
                                }
                            }
                        }
                    }
                    if !history.isEmpty { past }
                    if saved != nil {
                        BigButton(title: "删掉这位客户", look: .danger) { asksToRemove = true }
                    }
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            BigButton(title: isBlank ? "先填称呼" : "保存", isOff: isBlank) { save() }
                .padding(20)
                .background(Theme.slip)
        }
        .background(Theme.paper)
        .alert("删掉\(person.name)？", isPresented: $asksToRemove) {
            Button("不删", role: .cancel) { }
            Button("删掉", role: .destructive) {
                app.store.remove(person)
                dismiss()
            }
        } message: {
            Text("只删客户资料，做过的单子还在。")
        }
    }

    private var saved: Customer? { app.store.customer(person.id) }
    private var isBlank: Bool { person.name.trimmed.isEmpty }
    private var isDirty: Bool { saved.map { $0 != person } ?? !isBlank }

    private var history: [Order] {
        app.store.data.orders.filter { $0.isLive && $0.customerID == person.id }.sorted(by: Checkup.earlier)
    }

    private var past: some View {
        Card(title: "做过 \(history.count) 次") {
            ForEach(history.suffix(6).reversed()) { order in
                HStack(alignment: .firstTextBaseline) {
                    Text(verbatim: Fmt.day(order.start)).foregroundStyle(Theme.soft)
                    Text(verbatim: "\(order.serviceName) \(order.amountText)").foregroundStyle(Theme.ink)
                    Spacer(minLength: 0)
                    Text(verbatim: app.store.staffNames(of: order).joined(separator: "、")).foregroundStyle(Theme.soft)
                }
                .font(.body)
            }
        }
    }

    private func save() {
        person.name = person.name.trimmed
        person.place.text = person.place.text.trimmed
        if let saved, saved.place.text != person.place.text { person.place.unpin() }
        app.store.save(person)
        dismiss()
    }
}
