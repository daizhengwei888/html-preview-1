import SwiftUI

/// 手动新增和修改。一屏从上往下填，字大框大，能点的就不用打字
struct OrderEditor: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    private let isNew: Bool
    private let original: Order
    @State private var draft: Order
    @State private var amount: String
    @State private var price: String
    @State private var everyWeeks = 0
    @State private var hits: [PlaceHit] = []
    @State private var isSearching = false
    @State private var placeNote = ""
    /// 目前的定位是给哪段地址的。地址改了，旧定位就作废。
    @State private var pinnedText: String
    @State private var twin: Order?

    init(order: Order, isNew: Bool) {
        self.isNew = isNew
        original = order
        _draft = State(initialValue: order)
        _amount = State(initialValue: order.quantity.map(Fmt.number) ?? "")
        _price = State(initialValue: order.price.map(Fmt.number) ?? "")
        _pinnedText = State(initialValue: order.place.text)
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetTitle(title: isNew ? "新增订单" : "修改 \(draft.no) 号单", isDirty: isDirty)
            ScrollView {
                VStack(spacing: 16) {
                    customer
                    place
                    service
                    Card { TimePicker(start: $draft.start, hours: $draft.hours) }
                    if isNew { rhythm }
                    care
                    money
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            BigButton(title: isBlank ? "先填客户称呼或地址" : isNew ? "保存，下一步派人" : "保存", isOff: isBlank) { check() }
                .padding(20)
                .background(Theme.slip)
        }
        .background(Theme.paper)
        .alert("可能重复了", isPresented: Binding { twin != nil } set: { if !$0 { twin = nil } }, presenting: twin) { _ in
            Button("不加了", role: .cancel) { }
            Button("还是要加") { save() }
        } message: { other in
            Text(verbatim: "\(other.customerName)那天\(Fmt.spokenClock(other.start))已经有 \(other.no) 号单。")
        }
    }

    private var isBlank: Bool { draft.customerName.trimmed.isEmpty && draft.place.text.trimmed.isEmpty }

    private var isDirty: Bool {
        draft != original || everyWeeks > 0
            || amount != (original.quantity.map(Fmt.number) ?? "")
            || price != (original.price.map(Fmt.number) ?? "")
    }

    // MARK: 客户

    private var customer: some View {
        Card(title: "客户") {
            HStack(alignment: .top, spacing: 14) {
                BigField(title: "称呼", prompt: "例如 张女士", text: $draft.customerName)
                BigField(title: "电话", prompt: "没有可以不填", text: $draft.phone, keyboard: .phonePad)
            }
            if !known.isEmpty {
                WrapLayout(spacing: 10) {
                    ForEach(known) { person in
                        Button { fill(from: person) } label: {
                            Text(verbatim: [person.name, person.place.text].filter { !$0.isEmpty }.joined(separator: "，"))
                                .font(.body.weight(.medium))
                                .foregroundStyle(Theme.blue)
                                .padding(.horizontal, 16)
                                .frame(minHeight: 48)
                                .background(Theme.press, in: .capsule)
                        }
                        .buttonStyle(PressStyle())
                    }
                }
            }
        }
    }

    /// 边打边列出老客户，点一下就填好电话和地址
    private var known: [Customer] {
        let key = draft.customerName.trimmed
        guard !key.isEmpty, draft.customerID == nil else { return [] }
        return Array(app.store.matchCustomers(key).prefix(4))
    }

    private func fill(from person: Customer) {
        withAnimation(Motion.paper) {
            pinnedText = person.place.text
            draft.customerName = person.name
            draft.phone = person.phone
            draft.place = person.place
            draft.care = person.care
            draft.customerID = person.id
        }
    }

    // MARK: 地址

    private var place: some View {
        Card(title: "地址") {
            BigField(title: "小区、路名或单位", prompt: "例如 丹溪路 100 号", text: $draft.place.text)
                .onSubmit { search() }
                .onChange(of: draft.place.text) { _, text in
                    guard text != pinnedText else { return }
                    pinnedText = text
                    draft.place.unpin()
                    hits = []
                    placeNote = ""
                }
            BigField(title: "几栋几单元几室", prompt: "例如 3 栋 2 单元 501", text: $draft.place.room)
            BigButton(
                title: isSearching ? "正在找" : "在地图上找一找",
                icon: "magnifyingglass",
                look: .soft,
                isOff: isSearching || draft.place.text.trimmed.isEmpty
            ) { search() }
            ForEach(hits.prefix(5)) { hit in
                let isPicked = draft.place.latitude == hit.latitude && draft.place.longitude == hit.longitude
                Button { choose(hit) } label: {
                    HStack(spacing: 14) {
                        Image(systemName: isPicked ? "checkmark.circle.fill" : "mappin.circle")
                            .font(.title2)
                            .foregroundStyle(isPicked ? Theme.greenText : Theme.blue)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(verbatim: hit.name).font(.body.weight(.semibold)).foregroundStyle(Theme.ink)
                            Text(verbatim: hit.address).font(.subheadline).foregroundStyle(Theme.soft)
                        }
                        .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 56)
                    .contentShape(.rect)
                }
                .buttonStyle(PressStyle())
            }
            if !placeNote.isEmpty {
                Text(verbatim: placeNote).font(.body).foregroundStyle(Theme.soft)
            }
        }
    }

    private func search() {
        let text = draft.place.text
        guard !text.trimmed.isEmpty else { return }
        isSearching = true
        placeNote = ""
        Task {
            let found = await PlaceSearch.find(text)
            withAnimation(Motion.paper) {
                hits = found
                isSearching = false
                if found.isEmpty { placeNote = "没找到。不要紧，先保存，再到地图上点一下位置。" }
            }
        }
    }

    private func choose(_ hit: PlaceHit) {
        pinnedText = draft.place.text
        withAnimation(Motion.tap) {
            draft.place.pin(to: hit.coordinate, needsCheck: false)
            placeNote = "位置定在\(hit.name)。"
        }
    }

    // MARK: 服务

    private var service: some View {
        Card(title: "做什么") {
            WrapLayout(spacing: 10) {
                ForEach(app.store.activeServices) { item in
                    ChipToggle(title: item.name, isOn: draft.serviceID == item.id) {
                        withAnimation(Motion.tap) {
                            draft.use(item)
                            amount = draft.quantity.map(Fmt.number) ?? ""
                        }
                    }
                }
            }
            if draft.unit != .hour {
                BigField(title: draft.unit == .square ? "多少平方" : "数量", prompt: "例如 120", text: $amount, keyboard: .decimalPad, suffix: draft.unit.rawValue)
            }
        }
    }

    private var rhythm: some View {
        Card(title: "多久来一次") {
            WrapLayout(spacing: 10) {
                ForEach([0, 1, 2, 4], id: \.self) { weeks in
                    let title = weeks == 0 ? "就这一次" : weeks == 1 ? "每周" : weeks == 2 ? "每两周" : "每四周"
                    ChipToggle(title: title, isOn: everyWeeks == weeks) {
                        withAnimation(Motion.tap) { everyWeeks = weeks }
                    }
                }
            }
            if everyWeeks > 0 {
                Text(verbatim: "以后\(Fmt.weekday(draft.start))\(Fmt.spokenClock(draft.start))自动排单，不用再加。")
                    .font(.body)
                    .foregroundStyle(Theme.soft)
            }
        }
    }

    // MARK: 注意、金额

    private var care: some View {
        Card(title: "家里要注意的") {
            WrapLayout(spacing: 10) {
                ForEach(Customer.careChoices, id: \.self) { choice in
                    let isOn = draft.care.contains(choice)
                    ChipToggle(title: choice, isOn: isOn) {
                        withAnimation(Motion.tap) {
                            if isOn { draft.care.removeAll { $0 == choice } } else { draft.care.append(choice) }
                        }
                    }
                }
            }
            BigField(title: "别的要交代的", prompt: "例如 带玻璃刮，门锁密码问客户", text: $draft.note, lines: 1...4)
        }
    }

    private var money: some View {
        Card(title: "多少钱") {
            BigField(title: "总价", prompt: suggestion.map { "不填就按单价算，\(Fmt.number($0)) 元" } ?? "没定就空着", text: $price, keyboard: .decimalPad, suffix: "元")
        }
    }

    /// 界面上填的数字放回订单里
    private var filled: Order {
        var order = draft
        order.customerName = order.customerName.trimmed
        order.phone = order.phone.trimmed
        order.note = order.note.trimmed
        order.place.text = order.place.text.trimmed
        order.place.room = order.place.room.trimmed
        order.quantity = order.unit == .hour ? nil : Double(amount.trimmed)
        return order
    }

    private var suggestion: Double? { app.store.suggestedPrice(for: filled) }

    // MARK: 保存

    private func check() {
        if isNew, let other = app.store.twin(of: filled) {
            twin = other
        } else {
            save()
        }
    }

    private func save() {
        var order = filled
        let typed = Double(price.trimmed)
        if isNew {
            order.price = typed ?? suggestion
            let saved = app.store.add(order, everyWeeks: everyWeeks)
            app.ui.reveal(saved)
            app.locateIfNeeded(saved.id)
            // 接着就派人，一口气办完
            app.ui.sheet = app.store.activeStaff.isEmpty ? nil : .assign(saved.id)
        } else {
            // 没动过价钱、只改了时长的，跟着重新算
            order.price = typed == original.price ? app.store.repriced(from: original, to: order) : typed
            app.store.save(order)
            dismiss()
            app.locateIfNeeded(order.id)
            if let saved = app.store.order(order.id) { app.ui.reveal(saved) }
            app.ui.say("\(order.no) 号单改好了", undo: true)
        }
    }
}
