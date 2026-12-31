import CoreLocation
import Foundation

/// 每条指令具体怎么做
extension Agent {
    func perform(_ call: ToolCall) async -> Outcome {
        store.hand = "助手"
        defer { store.hand = "手动" }
        let args = Args(raw: call.arguments)
        switch call.name {
        case "add_order": return await addOrder(args)
        case "assign_staff": return assignStaff(args)
        case "edit_order": return await editOrder(args)
        case "extend_order": return extendOrder(args)
        case "set_order_state": return setState(args)
        case "set_paid": return setPaid(args)
        case "delete_order": return deleteOrder(args)
        case "stop_repeat": return stopRepeat(args)
        case "find_orders": return findOrders(args)
        case "money_report": return moneyReport(args)
        case "undo": return undo()
        case "answer_pending": return answerPending(args)
        case "send_dispatch": return sendDispatch(args)
        case "customer_message": return customerMessage(args)
        case "add_staff": return addStaff(args)
        case "add_customer": return await addCustomer(args)
        case "find_customers": return findCustomers(args)
        case "edit_person": return await editPerson(args)
        case "set_leave": return setLeave(args)
        case "free_staff": return freeStaff(args)
        case "read_day": return readDay(args)
        case "check_issues": return checkIssues()
        case "focus_staff": return focusStaff(args)
        case "show_map": return await showMap(args)
        case "open_page": return openPage(args)
        default: return Outcome("没有 \(call.name) 这个工具。")
        }
    }

    static let noOrder = Outcome("找不到这张单。先用 find_orders 查一下单号，或者问老板是哪一张。")
    static let badTime = Outcome("时间写法不对，要写成 2027-01-02 14:00。")

    func target(_ args: Args) -> Order? {
        if let no = args.whole("order_no") { return store.order(no: no) }
        return store.order(ui.selectedOrderID)
    }

    /// 明天下午两点，张女士 丹溪路
    func short(_ order: Order) -> String {
        let who = [order.customerName, order.place.text].filter { !$0.isEmpty }.joined(separator: " ")
        return "\(Fmt.dayName(order.start))\(Fmt.spokenClock(order.start))，\(who)"
    }

    // MARK: 新增

    private func addOrder(_ args: Args) async -> Outcome {
        guard let start = Fmt.parse(args.text("start")) else { return Self.badTime }
        var order = Order()
        if let service = store.matchService(args.text("service")) ?? store.activeServices.first { order.use(service) }
        order.start = start
        order.customerName = args.text("customer")
        order.phone = args.text("phone")
        order.note = args.text("note")
        order.care = args.list("care").filter(Customer.careChoices.contains)
        if let hours = args.number("hours") { order.hours = min(24, max(0.5, hours)) }
        if order.unit != .hour, let quantity = args.number("quantity") { order.quantity = quantity }

        let address = args.text("address")
        guard !order.customerName.isEmpty || !address.isEmpty else { return Outcome("缺客户和地址，先问老板。") }
        if address.isEmpty {
            // 老客户没说地址，就用档案里的
            let known = store.matchCustomers(order.customerName).filter { !$0.place.text.isEmpty }
            guard known.count == 1, let customer = known.first else {
                return Outcome(known.isEmpty
                    ? "没有这位客户的地址，先问老板地址在哪。"
                    : "叫这个名字的客户有 \(known.count) 位：\(known.prefix(5).map { $0.name + " " + $0.place.text }.joined(separator: "、"))。先问老板是哪一位。")
            }
            order.customerName = customer.name
            order.place = customer.place
            if order.phone.isEmpty { order.phone = customer.phone }
            if order.care.isEmpty { order.care = customer.care }
        } else {
            order.place = await locate(address, room: args.text("room"))
        }

        let (people, unknown) = staff(named: args.list("staff"))
        var priced = order
        priced.staffIDs = people.map(\.id)
        order.price = args.number("price") ?? store.suggestedPrice(for: priced)
        let weeks = min(8, max(0, args.whole("repeat_weeks") ?? 0))

        if let twin = store.twin(of: order) {
            let draft = order
            return ask(PendingStep(
                title: "还要再加一单",
                detail: short(order),
                warning: "这位客户那个时间已经有 \(twin.no) 号单了。",
                run: { [weak self] in self?.save(draft, weeks: weeks, people: people, unknown: unknown, saidHours: true).forBoss ?? "" }
            ))
        }
        return save(order, weeks: weeks, people: people, unknown: unknown, saidHours: args.number("hours") != nil)
    }

    private func save(_ draft: Order, weeks: Int, people: [Staff], unknown: [String], saidHours: Bool) -> Outcome {
        let saved = store.add(draft, everyWeeks: weeks)
        ui.reveal(saved)
        ui.say("加好了，\(saved.no) 号单", undo: true)

        var ai = "已新增：\(Briefing.describe(saved, store))。"
        var boss = "加好了，\(short(saved))。"
        if weeks > 0 { boss += weeks == 1 ? "以后每周都排上了。" : "以后每 \(weeks) 周都排上了。" }
        if saved.unit == .square, saved.quantity == nil {
            ai += "还不知道多少平方，问老板。"
            boss += "多少平方还没说。"
        } else if !saidHours, saved.unit == .hour {
            boss += "先按 \(Fmt.number(saved.hours)) 小时算。"
        }
        if let price = saved.price { boss += "一共 \(Fmt.number(price)) 元。" }
        if saved.place.coordinate == nil {
            ai += "地图上没找到这个地址，提醒老板在单子里点“去点位置”。"
            boss += "地图上没找到这个地方，等下你在地图上点一下。"
        }
        if !unknown.isEmpty {
            let names = unknown.joined(separator: "、")
            ai += "员工名单里没有\(names)，问老板是谁。"
            boss += "名单里没有\(names)，是谁呀？"
            return Outcome(ai, say: boss)
        }

        if !people.isEmpty {
            let next = askToAssign(saved, people)
            return Outcome(ai + next.forAI, say: boss + (next.forBoss ?? ""))
        }
        // 没说派给谁，就推荐一个最合适的
        guard let best = store.candidates(for: saved).first(where: \.isFree) else {
            boss += store.activeStaff.isEmpty ? "" : "那个时间大家都有事，看看派给谁。"
            return Outcome(ai + "那个时间没有人有空。", say: boss)
        }
        let next = askToAssign(saved, [best.person], reason: best.reason, isSuggestion: true)
        return Outcome(ai + next.forAI, say: boss + (next.forBoss ?? ""))
    }

    // MARK: 派人

    private func assignStaff(_ args: Args) -> Outcome {
        guard let order = target(args) else { return Self.noOrder }
        let (people, unknown) = staff(named: args.list("staff"))
        guard !people.isEmpty else {
            let all = store.activeStaff.map(\.name).joined(separator: "、")
            return Outcome("员工名单里没有\(unknown.joined(separator: "、"))。现在的员工：\(all.isEmpty ? "还没有录入" : all)。")
        }
        let next = askToAssign(order, people)
        guard !unknown.isEmpty else { return next }
        return Outcome(next.forAI + "名单里没有\(unknown.joined(separator: "、"))，问老板是谁。")
    }

    private func askToAssign(_ order: Order, _ people: [Staff], reason: String = "", isSuggestion: Bool = false) -> Outcome {
        let names = people.map(\.name).joined(separator: "、")
        let ids = people.map(\.id)
        let id = order.id
        return ask(PendingStep(
            title: "派给\(names)",
            detail: reason.isEmpty ? "\(order.no) 号单，\(short(order))" : reason,
            warning: trouble(for: people, start: order.start, end: order.end, ignoring: id),
            isSuggestion: isSuggestion,
            assignsOrderID: id,
            run: { [weak self] in self?.assign(id, to: ids, names: names) ?? "" }
        ))
    }

    /// 派好以后，接着问要不要发微信。老板一路说“好”就能办完
    private func assign(_ id: UUID, to ids: [UUID], names: String) -> String {
        store.assign(id, to: ids)
        guard let order = store.order(id) else { return "" }
        ui.reveal(order)
        ui.say("派给\(names)了", undo: true)
        guard ids.count == 1, order.start > Date(), let person = store.staff(ids[0]) else { return "派给\(names)了。" }
        let next = ask(PendingStep(
            title: "现在发微信告诉\(names)",
            detail: "内容会复制好，打开微信粘贴就行",
            isSuggestion: true,
            run: { [weak self] in
                guard let self, let current = self.store.order(id) else { return "" }
                self.hands?.copyForStaff(person, [current])
                self.hands?.openWeChat()
                return "复制好了，在微信里粘贴给\(names)就行。"
            }
        ))
        return "派给\(names)了。" + (next.forBoss ?? "")
    }

    /// 撞单、请假，一句话说清楚
    private func trouble(for people: [Staff], start: Date, end: Date, ignoring id: UUID?) -> String {
        people.compactMap { person -> String? in
            if person.isOff(on: start) { return "\(person.name)那天请假。" }
            guard let first = store.clashes(staff: person.id, start: start, end: end, ignoring: id).first else { return nil }
            return "\(person.name)那时候在\(first.place.text)，要到\(Fmt.spokenClock(first.end))。"
        }
        .joined()
    }

    // MARK: 改

    private func editOrder(_ args: Args) async -> Outcome {
        guard let order = target(args) else { return Self.noOrder }
        // 记下“怎么改”，确认时再改到最新的订单上。这样同时等着的派单不会被旧内容盖掉。
        var edits: [(inout Order) -> Void] = []
        var changes: [String] = []

        if let written = args.textIfGiven("start") {
            guard let start = Fmt.parse(written) else { return Self.badTime }
            edits.append { $0.start = start }
            changes.append("改到\(Fmt.dayName(start))\(Fmt.spokenClock(start))")
        }
        if let name = args.textIfGiven("service"), let service = store.matchService(name), service.id != order.serviceID {
            edits.append { order in
                let hours = order.hours
                order.use(service)
                order.hours = hours
            }
            changes.append("改做\(service.name)")
        }
        if let number = args.number("hours") {
            let hours = min(24, max(0.5, number))
            edits.append { $0.hours = hours }
            changes.append("做 \(Fmt.number(hours)) 小时")
        }
        if let quantity = args.number("quantity") {
            edits.append { $0.quantity = quantity }
            changes.append("数量改成 \(Fmt.number(quantity)) \(order.unit.rawValue)")
        }
        if let price = args.number("price") {
            edits.append { $0.price = price }
            changes.append("总价从 \(order.price.map(Fmt.number) ?? "没填") 改成 \(Fmt.number(price)) 元")
        }
        if let name = args.textIfGiven("customer") {
            edits.append { $0.customerName = name }
            changes.append("客户改成\(name)")
        }
        if let phone = args.textIfGiven("phone") {
            edits.append { $0.phone = phone }
            changes.append("电话改成 \(phone)")
        }
        if let address = args.textIfGiven("address"), !address.isEmpty {
            let place = await locate(address, room: args.textIfGiven("room") ?? order.place.room)
            edits.append { $0.place = place }
            changes.append("地址改成\(place.full)")
        } else if let room = args.textIfGiven("room") {
            edits.append { $0.place.room = room }
            changes.append("房号改成 \(room)")
        }
        let care = args.list("care").filter(Customer.careChoices.contains)
        if !care.isEmpty {
            edits.append { $0.care = care }
            changes.append("注意：\(care.joined(separator: "、"))")
        }
        if let note = args.textIfGiven("note") {
            edits.append { $0.note = note }
            changes.append(note.isEmpty ? "清空备注" : "备注改成“\(note)”")
        }
        guard !changes.isEmpty else { return Outcome("没说要改什么，问一下老板。") }

        // 改了时间或时长，看看已经派的人会不会撞单
        var preview = order
        for edit in edits { edit(&preview) }
        let people = order.staffIDs.compactMap { store.staff($0) }
        let finalEdits = edits
        let keepsPrice = args.number("price") != nil
        let id = order.id
        return ask(PendingStep(
            title: "把 \(order.no) 号单\(changes.joined(separator: "，"))",
            detail: short(order),
            warning: trouble(for: people, start: preview.start, end: preview.end, ignoring: id),
            run: { [store, ui] in
                guard let old = store.order(id) else { return "这张单已经不在了。" }
                var current = old
                for edit in finalEdits { edit(&current) }
                if !keepsPrice { current.price = store.repriced(from: old, to: current) }
                store.save(current)
                ui.reveal(store.order(id) ?? current)
                ui.say("\(current.no) 号单改好了", undo: true)
                return "改好了。"
            }
        ))
    }

    private func extendOrder(_ args: Args) -> Outcome {
        guard let order = target(args) else { return Self.noOrder }
        guard let hours = args.number("hours"), hours > 0, hours <= 12 else { return Outcome("要说清楚加几小时。") }
        let people = order.staffIDs.compactMap { store.staff($0) }
        let end = order.end.addingTimeInterval(hours * 3600)
        let id = order.id
        return ask(PendingStep(
            title: "\(order.no) 号单加 \(Fmt.number(hours)) 小时，做到\(Fmt.spokenClock(end))",
            detail: short(order),
            warning: trouble(for: people, start: order.start, end: end, ignoring: id),
            run: { [weak self] in
                guard let self, let current = self.store.order(id) else { return "这张单已经不在了。" }
                self.hands?.extend(current, hours: hours)
                let price = self.store.order(id)?.price.map { "，一共 \(Fmt.number($0)) 元" } ?? ""
                return "加好了\(price)。"
            }
        ))
    }

    private func setState(_ args: Args) -> Outcome {
        guard let order = target(args) else { return Self.noOrder }
        let id = order.id
        switch args.text("state") {
        case "完成":
            return ask(PendingStep(title: "\(order.no) 号单做完了", detail: short(order), run: { [weak self] in
                guard let self, let current = self.store.order(id) else { return "" }
                self.hands?.finish(current)
                let owes = !current.isPaid && (current.price ?? 0) > 0
                return owes ? "记好了。钱收到了吗？" : "记好了。"
            }))
        case "取消":
            return ask(PendingStep(title: "取消 \(order.no) 号单", detail: short(order), isRisky: true, run: { [weak self] in
                guard let self, let current = self.store.order(id) else { return "" }
                self.hands?.cancel(current)
                return current.staffIDs.isEmpty ? "取消了。" : "取消了。记得跟\(self.store.staffNames(of: current).joined(separator: "、"))说一声。"
            }))
        case "恢复":
            return ask(PendingStep(title: "恢复 \(order.no) 号单", detail: short(order), run: { [weak self] in
                guard let self, let current = self.store.order(id) else { return "" }
                self.hands?.restore(current)
                return "恢复了。"
            }))
        default:
            return Outcome("state 只能是 完成、取消、恢复。")
        }
    }

    private func setPaid(_ args: Args) -> Outcome {
        guard let order = target(args) else { return Self.noOrder }
        guard let isPaid = args.flag("paid") else { return Outcome("要说明是收到了还是没收到。") }
        let method = args.text("method")
        let money = order.price.map { "\(Fmt.number($0)) 元" } ?? "钱"
        let id = order.id
        return ask(PendingStep(
            title: isPaid ? "\(order.no) 号单\(method)收到 \(money)" : "\(order.no) 号单改成还没收钱",
            detail: short(order),
            run: { [store, ui] in
                if isPaid {
                    store.pay(id, by: method)
                } else {
                    store.edit(id, "\(order.no) 号单改成没收款") { order in
                        order.isPaid = false
                        order.payMethod = ""
                        order.paidAt = nil
                    }
                }
                ui.say(isPaid ? "收到 \(money)，记好了" : "改成还没收钱了", undo: true)
                return isPaid ? "收款记好了。" : "改好了。"
            }
        ))
    }

    private func deleteOrder(_ args: Args) -> Outcome {
        guard let order = target(args) else { return Self.noOrder }
        let id = order.id
        return ask(PendingStep(title: "删掉 \(order.no) 号单", detail: short(order), isRisky: true, run: { [weak self] in
            guard let self, let current = self.store.order(id) else { return "" }
            self.hands?.trash(current)
            return "删掉了，30 天内还能找回来。"
        }))
    }

    private func stopRepeat(_ args: Args) -> Outcome {
        guard let order = target(args) else { return Self.noOrder }
        guard let plan = order.planID else { return Outcome("这张单不是固定客户的。", say: "这张单不是固定客户的。") }
        return ask(PendingStep(
            title: "\(order.customerName)以后不固定来了",
            detail: "\(short(order))这次照做，后面的单会一起删掉",
            isRisky: true,
            run: { [weak self] in
                self?.hands?.stopPlan(plan, after: order)
                return "好，这次照做，以后不排了。"
            }
        ))
    }

    private func undo() -> Outcome {
        guard let label = store.undo() else { return Outcome("没有可以撤销的。", say: "没有可以撤销的了。") }
        ui.say("撤销了：\(label)")
        return Outcome("已撤销：\(label)。", say: "撤销了，\(label)。")
    }

    private func answerPending(_ args: Args) -> Outcome {
        guard let agree = args.flag("agree") else { return Outcome("要说明老板是同意还是不同意。") }
        return settle(agree: agree)
    }

    // MARK: 发微信

    private func sendDispatch(_ args: Args) -> Outcome {
        let day = Fmt.parseDay(args.text("date")) ?? ui.day
        let who = args.text("staff")
        let orders = store.orders(on: day).filter { $0.state == .open && !$0.staffIDs.isEmpty }
        guard !orders.isEmpty else { return Outcome("那天没有派好的单。", say: "\(Fmt.dayName(day))没有派好的单。") }
        guard !who.isEmpty else {
            ui.show(day: day)
            ui.sheet = .tell
            return Outcome("已打开发派单的页面。", say: "打开了，一个人一条，点了去微信粘贴。")
        }
        guard let person = store.matchStaff(who) else { return Outcome("员工名单里没有\(who)。") }
        let own = orders.filter { $0.staffIDs.contains(person.id) }
        guard !own.isEmpty else { return Outcome("\(person.name)那天没有单。", say: "\(person.name)\(Fmt.dayName(day))没有单。") }
        hands?.copyForStaff(person, own)
        ui.say("\(person.name)的 \(own.count) 单复制好了", weChat: true)
        return Outcome("已复制\(person.name)的 \(own.count) 单。", say: "复制好了，去微信粘贴给\(person.name)就行。")
    }

    private func customerMessage(_ args: Args) -> Outcome {
        guard let order = target(args) else { return Self.noOrder }
        let kind: CustomerText
        switch args.text("kind") {
        case "约好了": kind = .booked
        case "提醒上门": kind = .remind
        case "提醒付款": kind = .owed
        case "问满不满意": kind = .thanks
        default: return Outcome("kind 只能是 约好了、提醒上门、提醒付款、问满不满意。")
        }
        hands?.copyForCustomer(kind, order)
        return Outcome("已复制给客户的话。", say: "复制好了，去微信粘贴给\(order.customerName)就行。")
    }
}
