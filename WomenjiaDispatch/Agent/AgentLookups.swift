import CoreLocation
import Foundation

/// 查东西、管人、看地图
extension Agent {
    // MARK: 查

    func findOrders(_ args: Args) -> Outcome {
        var hits = store.data.orders.filter(\.isLive)
        if let from = Fmt.parseDay(args.text("from")) {
            hits = hits.filter { $0.start >= from }
        }
        if let to = Fmt.parseDay(args.text("to")), let next = Calendar.china.date(byAdding: .day, value: 1, to: to) {
            hits = hits.filter { $0.start < next }
        }
        let who = args.text("staff")
        if !who.isEmpty {
            guard let person = store.matchStaff(who) else { return Outcome("员工名单里没有\(who)。") }
            hits = hits.filter { $0.staffIDs.contains(person.id) }
        }
        let customer = args.text("customer")
        if !customer.isEmpty {
            let ids = Set(store.matchCustomers(customer).map(\.id))
            hits = hits.filter { order in
                order.customerName.contains(customer) || order.place.text.contains(customer)
                    || (order.customerID.map { ids.contains($0) } ?? false)
            }
        }
        if args.flag("unpaid_only") == true {
            hits = hits.filter { !$0.isPaid && $0.state == .done }
        }
        guard !hits.isEmpty else { return Outcome("没查到。") }

        let sorted = hits.sorted(by: Checkup.earlier)
        let total = hits.compactMap(\.price).reduce(0, +)
        let lines = sorted.suffix(40).map { Briefing.describe($0, store) }.joined(separator: "\n")
        return Outcome("共 \(hits.count) 张，金额合计 \(Fmt.number(total)) 元。\n\(lines)")
    }

    func moneyReport(_ args: Args) -> Outcome {
        let month = Fmt.parseDay(args.text("month") + "-01") ?? Date()
        let report = MonthReport.make(store.data, month: month)
        ui.sheet = .ledger
        let unpaid = report.unpaid.map { "\($0.no) 号 \($0.customerName) \(Fmt.number($0.price ?? 0)) 元" }.joined(separator: "；")
        let workers = report.workers.map { "\($0.name) \(Fmt.number($0.hours)) 小时" }.joined(separator: "；")
        return Outcome("""
        做完 \(report.done.count) 单，收到 \(Fmt.number(report.received)) 元，还有 \(Fmt.number(report.owed)) 元没收。
        没收的：\(unpaid.isEmpty ? "没有" : unpaid)
        员工工时：\(workers.isEmpty ? "没有" : workers)
        账本已经打开。
        """)
    }

    func checkIssues() -> Outcome {
        let issues = Checkup.run(store.data, now: Date())
        guard !issues.isEmpty else { return Outcome("没有要处理的事。", say: "没有要处理的事，都安排好了。") }
        return Outcome(issues.prefix(20).map(\.text).joined(separator: "\n"))
    }

    func readDay(_ args: Args) -> Outcome {
        guard let day = Fmt.parseDay(args.text("date")) else { return Outcome("日期写法不对，要写成 2027-01-02。") }
        ui.show(day: day)
        let list = store.orders(on: day).map { Briefing.describe($0, store) }.joined(separator: "\n")
        return Outcome(
            "已经切到 \(Fmt.dayName(day))。\n" + (list.isEmpty ? "这天没有单子。" : list),
            say: hands?.dayInWords(day)
        )
    }

    func freeStaff(_ args: Args) -> Outcome {
        guard let start = Fmt.parse(args.text("start")) else { return Self.badTime }
        guard !store.activeStaff.isEmpty else { return Outcome("还没有录入员工。") }
        var order = args.whole("order_no").flatMap { store.order(no: $0) } ?? Order()
        order.start = start
        if let hours = args.number("hours") { order.hours = min(24, max(0.5, hours)) }
        let list = store.candidates(for: order).map { "\($0.person.name)：\($0.reason)" }.joined(separator: "\n")
        return Outcome("越靠前越合适：\n" + list)
    }

    // MARK: 人

    func addStaff(_ args: Args) -> Outcome {
        let name = args.text("name")
        guard !name.isEmpty else { return Outcome("缺名字。") }
        if store.activeStaff.contains(where: { $0.name == name }) {
            return Outcome("已经有\(name)了。", say: "已经有\(name)了。")
        }
        store.save(Staff(name: name, phone: args.text("phone"), note: args.text("note")))
        ui.say("加好了，员工\(name)", undo: true)
        return Outcome("已新增员工\(name)。", say: "加好了，员工\(name)。")
    }

    func addCustomer(_ args: Args) async -> Outcome {
        let name = args.text("name")
        guard !name.isEmpty else { return Outcome("缺称呼。") }
        var person = Customer(name: name, phone: args.text("phone"), note: args.text("note"))
        person.care = args.list("care").filter(Customer.careChoices.contains)
        let address = args.text("address")
        if !address.isEmpty { person.place = await locate(address, room: args.text("room")) }
        store.save(person)
        ui.say("加好了，客户\(name)", undo: true)
        return Outcome("已新增客户\(name)。", say: "加好了，客户\(name)。")
    }

    func findCustomers(_ args: Args) -> Outcome {
        let hits = store.matchCustomers(args.text("keyword"))
        guard !hits.isEmpty else { return Outcome("没有这位客户。") }
        return Outcome(hits.prefix(12).map { person -> String in
            let last = store.data.orders.filter { $0.isLive && $0.customerID == person.id }.max(by: Checkup.earlier)
            let history = last.map { "最近一次 \(Fmt.machineDay($0.start)) \($0.serviceName) \($0.amountText)" } ?? "还没做过"
            let place = person.place.text.isEmpty ? "没填地址" : person.place.full
            let care = person.care.joined(separator: "、")
            return [person.name, place, history, care, person.note].filter { !$0.isEmpty }.joined(separator: "，")
        }
        .joined(separator: "\n"))
    }

    func setLeave(_ args: Args) -> Outcome {
        let who = args.text("staff")
        guard let person = store.matchStaff(who) else { return Outcome("员工名单里没有\(who)。") }
        guard let from = Fmt.parseDay(args.text("from")) else { return Outcome("日期写法不对，要写成 2027-01-02。") }
        let to = Fmt.parseDay(args.text("to")) ?? from
        let days = from == to ? Fmt.dayName(from) : "\(Fmt.dayName(from))到\(Fmt.dayName(to))"
        // 请假那几天已经派出去的单，要换人
        let leave = Leave(from: min(from, to), to: max(from, to))
        let hit = store.data.orders.filter {
            $0.isLive && $0.state == .open && $0.staffIDs.contains(person.id) && leave.covers($0.start)
        }
        let id = person.id
        return ask(PendingStep(
            title: "\(person.name)\(days)请假",
            detail: hit.isEmpty ? "那几天没有派给\(person.name)的单" : "有 \(hit.count) 单要换人，会列在左边最上面",
            run: { [store, ui] in
                store.addLeave(id, from: from, to: to)
                ui.say("记下了，\(person.name)\(days)请假", undo: true)
                return hit.isEmpty ? "记下了。" : "记下了，有 \(hit.count) 单要换人，左边最上面能看到。"
            }
        ))
    }

    func editPerson(_ args: Args) async -> Outcome {
        args.text("kind") == "员工" ? editStaff(args) : await editCustomer(args)
    }

    private func editStaff(_ args: Args) -> Outcome {
        let spoken = args.text("name")
        guard let person = store.matchStaff(spoken) else { return Outcome("员工名单里没有\(spoken)。") }
        let id = person.id
        if args.flag("left") == true {
            return ask(PendingStep(
                title: "\(person.name)不做了",
                detail: "移出名单，以前的单子还留着",
                isRisky: true,
                run: { [store] in
                    store.remove(person)
                    return "\(person.name)移出名单了。"
                }
            ))
        }

        let name = args.text("new_name")
        let phone = args.textIfGiven("phone")
        let note = args.textIfGiven("note")
        var changes: [String] = []
        if !name.isEmpty { changes.append("改名叫\(name)") }
        if let phone { changes.append("电话改成 \(phone)") }
        if let note { changes.append("备注改成“\(note)”") }
        guard !changes.isEmpty else { return Outcome("没说要改什么，问一下老板。") }

        return ask(PendingStep(
            title: "\(person.name)\(changes.joined(separator: "，"))",
            detail: "改员工资料",
            run: { [store] in
                guard var current = store.staff(id) else { return "这位员工已经不在名单里了。" }
                if !name.isEmpty { current.name = name }
                if let phone { current.phone = phone }
                if let note { current.note = note }
                store.save(current)
                return "改好了。"
            }
        ))
    }

    private func editCustomer(_ args: Args) async -> Outcome {
        let spoken = args.text("name")
        let hits = store.matchCustomers(spoken)
        guard let person = hits.first else { return Outcome("没有\(spoken)这位客户。") }
        guard hits.count == 1 else {
            return Outcome("叫\(spoken)的客户有 \(hits.count) 位，先问老板是哪个小区的，再用小区名来查。")
        }
        let id = person.id
        let name = args.text("new_name")
        let phone = args.textIfGiven("phone")
        let note = args.textIfGiven("note")
        let room = args.textIfGiven("room")
        let address = args.text("address")
        var place: Place?
        if !address.isEmpty {
            place = await locate(address, room: room ?? person.place.room)
        } else if let room {
            var same = person.place
            same.room = room
            place = same
        }

        var changes: [String] = []
        if !name.isEmpty { changes.append("改名叫\(name)") }
        if let phone { changes.append("电话改成 \(phone)") }
        if let place { changes.append("地址改成\(place.full)") }
        if let note { changes.append("备注改成“\(note)”") }
        guard !changes.isEmpty else { return Outcome("没说要改什么，问一下老板。") }

        let newPlace = place
        return ask(PendingStep(
            title: "\(person.name)\(changes.joined(separator: "，"))",
            detail: "改客户资料",
            run: { [store] in
                guard var current = store.customer(id) else { return "这位客户已经不在名单里了。" }
                if !name.isEmpty { current.name = name }
                if let phone { current.phone = phone }
                if let newPlace { current.place = newPlace }
                if let note { current.note = note }
                store.save(current)
                return "改好了。"
            }
        ))
    }

    /// 语音里的名字对上名单，对不上的单独列出来
    func staff(named names: [String]) -> (found: [Staff], unknown: [String]) {
        var found: [Staff] = []
        var unknown: [String] = []
        for name in names {
            if let person = store.matchStaff(name) {
                if !found.contains(where: { $0.id == person.id }) { found.append(person) }
            } else {
                unknown.append(name)
            }
        }
        return (found, unknown)
    }

    // MARK: 地图和页面

    /// 找到地址的坐标。自动找的都标上“待核对”，以前核对过的地方直接用。
    func locate(_ address: String, room: String) async -> Place {
        var place = Place(text: address, room: room)
        if let point = store.knownPoint(of: address) {
            place.pin(to: point, needsCheck: false)
            return place
        }
        if let hit = await PlaceSearch.find(address).first {
            place.pin(to: hit.coordinate, needsCheck: true)
        }
        return place
    }

    func showMap(_ args: Args) async -> Outcome {
        if let no = args.whole("order_no") {
            guard let order = store.order(no: no) else { return Self.noOrder }
            ui.reveal(order, meters: 450)
            return order.place.coordinate == nil
                ? Outcome("这张单还没定位。", say: "这张单还没有位置，点开它，在地图上点一下。")
                : Outcome("地图已经移到 \(no) 号单。", say: "\(no) 号单在这里。")
        }
        let place = args.text("place")
        switch place {
        case "": return Outcome("没说要看哪里。")
        case "金华市", "金华", "全市": ui.go(to: Area.city)
        case "婺城区", "婺城": ui.go(to: Area.district)
        case "市区", "城区": ui.go(to: Area.downtown)
        case "当天的单", "今天的单", "所有单子": hands?.showDayOnMap()
        default:
            guard let hit = await PlaceSearch.find(place).first else {
                return Outcome("地图上没找到\(place)。", say: "地图上没找到\(place)。")
            }
            ui.spotlight = hit
            ui.fly(to: hit.coordinate, meters: 700)
            return Outcome("地图已经移到\(hit.name)。", say: "\(hit.name)在这里。")
        }
        return Outcome("地图已经移到\(place)。", say: "好了。")
    }

    func focusStaff(_ args: Args) -> Outcome {
        let who = args.text("staff")
        guard who != "全部", !who.isEmpty else {
            hands?.focus(nil)
            return Outcome("已经看全部。", say: "好，看全部的单。")
        }
        guard let person = store.matchStaff(who) else { return Outcome("员工名单里没有\(who)。") }
        hands?.focus(person.id)
        let count = hands?.shownOrders.count ?? 0
        return Outcome(
            "只看\(person.name)，那天 \(count) 单。",
            say: count == 0 ? "\(person.name)\(Fmt.dayName(ui.day))没有单。" : "\(person.name)\(Fmt.dayName(ui.day)) \(count) 单，路线连好了。"
        )
    }

    func openPage(_ args: Args) -> Outcome {
        switch args.text("page") {
        case "新增订单": ui.sheet = .newOrder
        case "发派单": ui.sheet = .tell
        case "账本": ui.sheet = .ledger
        case "员工和客户": ui.sheet = .people
        case "固定客户": ui.sheet = .plans
        case "拍本子录入": ui.sheet = .scan
        case "设置": ui.sheet = .settings
        default: return Outcome("没有这个页面。")
        }
        return Outcome("已经打开。", say: "打开了。")
    }
}
