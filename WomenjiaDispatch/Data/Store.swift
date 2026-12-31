import CoreLocation
import Foundation
import Observation

/// 全部数据都在这里，存在 iPad 本机。每次改动先留一份旧的，所以什么都能撤销。
@MainActor
@Observable
final class Store {
    private(set) var data = AppData()
    /// 按天分好的单子。切换日期、刷新地图都直接取，几千张单也不卡
    private(set) var byDay: [Date: [Order]] = [:]
    /// 读写出问题时给人看的话
    private(set) var problem: String?
    private(set) var canUndo = false

    @ObservationIgnored private var history: [Snapshot] = []
    @ObservationIgnored private var places: [UUID: Int] = [:]
    /// 现在是谁在改：手动，还是助手。写进操作记录
    @ObservationIgnored var hand = "手动"
    /// 每次改完叫一声，用来重排提醒
    @ObservationIgnored var onChange: (() -> Void)?

    private let disk: Disk

    private struct Snapshot {
        let label: String
        let data: AppData
    }

    init(folder: URL = .documentsDirectory) {
        disk = Disk(folder: folder)
        load()
    }

    // MARK: 改动和撤销

    @discardableResult
    func change<T>(_ label: String, _ work: (inout AppData) -> T) -> T {
        let before = data
        var after = data
        let result = work(&after)
        after.log.append(LogLine(text: label, by: hand))
        if after.log.count > 400 { after.log.removeFirst(after.log.count - 400) }
        history.append(Snapshot(label: label, data: before))
        if history.count > 20 { history.removeFirst() }
        settle(after)
        return result
    }

    /// 撤销上一步，返回撤掉的是什么
    func undo() -> String? {
        guard let last = history.popLast() else { return nil }
        settle(last.data)
        return last.label
    }

    private func settle(_ new: AppData) {
        data = new
        reindex()
        if canUndo == history.isEmpty { canUndo = !history.isEmpty }
        disk.save(new) { [weak self] trouble in
            Task { @MainActor [weak self] in
                guard let self, self.problem != trouble else { return }
                self.problem = trouble
            }
        }
        onChange?()
    }

    private func reindex() {
        var days: [Date: [Order]] = [:]
        var spots: [UUID: Int] = [:]
        spots.reserveCapacity(data.orders.count)
        for (index, order) in data.orders.enumerated() {
            spots[order.id] = index
            guard order.isLive else { continue }
            days[Fmt.startOfDay(order.start), default: []].append(order)
        }
        places = spots
        byDay = days.mapValues { $0.sorted(by: Checkup.earlier) }
    }

    /// 切到后台前写完
    func flush() { disk.saveNow(data) }

    // MARK: 查询

    var activeStaff: [Staff] { data.staff.filter(\.isActive) }
    var activeServices: [Service] { data.services.filter(\.isActive) }

    func staff(_ id: UUID) -> Staff? { data.staff.first { $0.id == id } }
    func customer(_ id: UUID?) -> Customer? {
        guard let id else { return nil }
        return data.customers.first { $0.id == id }
    }
    func staffNames(of order: Order) -> [String] { order.staffIDs.compactMap { staff($0)?.name } }

    func order(_ id: UUID?) -> Order? {
        guard let id, let index = places[id], data.orders.indices.contains(index) else { return nil }
        let order = data.orders[index]
        return order.isLive ? order : nil
    }

    func order(no: Int) -> Order? { data.orders.last { $0.no == no && $0.isLive } }

    func orders(on day: Date) -> [Order] { byDay[Fmt.startOfDay(day)] ?? [] }

    /// 这个人在这段时间里已经有的单
    func clashes(staff id: UUID, start: Date, end: Date, ignoring orderID: UUID?) -> [Order] {
        orders(on: start).filter { order in
            order.id != orderID && order.state == .open && order.staffIDs.contains(id)
                && order.start < end && start < order.end
        }
    }

    func currentOrder(of staffID: UUID, at now: Date) -> Order? {
        orders(on: now).first { $0.state == .open && $0.staffIDs.contains(staffID) && $0.start <= now && now < $0.end }
    }

    func nextOrder(of staffID: UUID, after now: Date) -> Order? {
        orders(on: now).first { $0.state == .open && $0.staffIDs.contains(staffID) && $0.start > now }
    }

    func candidates(for order: Order) -> [Candidate] { Ranking.candidates(for: order, in: data) }

    /// 按名字找员工，语音里的同音错字也认
    func matchStaff(_ spoken: String) -> Staff? {
        let key = spoken.trimmed
        guard !key.isEmpty else { return nil }
        let people = activeStaff
        if let hit = people.first(where: { $0.name == key }) { return hit }
        let loose = people.filter { $0.name.contains(key) || key.contains($0.name) }
        if loose.count == 1 { return loose[0] }
        let sound = key.pinyin
        let alike = people.filter { $0.name.pinyin == sound }
        return alike.count == 1 ? alike[0] : nil
    }

    func matchCustomers(_ spoken: String) -> [Customer] {
        let key = spoken.trimmed
        guard !key.isEmpty else { return [] }
        let hits = data.customers.filter { person in
            person.name.contains(key) || person.phone.contains(key) || person.place.text.contains(key)
        }
        if !hits.isEmpty { return hits }
        let sound = key.pinyin
        return data.customers.filter { $0.name.pinyin == sound }
    }

    func matchService(_ spoken: String) -> Service? {
        let key = spoken.trimmed
        guard !key.isEmpty else { return nil }
        return activeServices.first { $0.name == key }
            ?? activeServices.first { $0.name.contains(key) || key.contains($0.name) }
            ?? activeServices.first { $0.name.pinyin == key.pinyin }
    }

    /// 同一个客户、差不多同一时间已经有单，多半是说重了
    func twin(of order: Order) -> Order? {
        orders(on: order.start).first { other in
            other.id != order.id && other.state == .open && abs(other.start.timeIntervalSince(order.start)) < 3600
                && ((!order.customerName.isEmpty && other.customerName == order.customerName)
                    || (!order.place.text.isEmpty && other.place.full == order.place.full))
        }
    }

    /// 按单价算总价，没填单价就不算
    func suggestedPrice(for order: Order) -> Double? {
        guard let rate = data.service(order.serviceID)?.price else { return nil }
        if order.unit == .hour { return rate * order.hours * Double(max(1, order.staffIDs.count)) }
        return order.quantity.map { rate * $0 }
    }

    /// 语音识别的提示词，让人名和小区名更容易听对
    var spokenWords: [String] {
        var words = activeStaff.map(\.name)
        for customer in data.customers.suffix(120) {
            words.append(customer.name)
            words.append(customer.place.text)
        }
        words += activeServices.map(\.name)
        words += ["婺城区", "金东区", "金华市", "白龙桥", "派单", "派给", "号单", "平方", "加钟", "请假"]
        var seen = Set<String>()
        return words.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    // MARK: 订单

    @discardableResult
    func add(_ draft: Order, everyWeeks: Int = 0) -> Order {
        change("新增\(draft.customerName.isEmpty ? draft.place.text : draft.customerName)的单") { data in
            var order = draft
            order.no = data.nextNo
            data.nextNo += 1
            Self.link(&order, in: &data)
            data.orders.append(order)
            if everyWeeks > 0 {
                Planner.begin(with: order.id, everyWeeks: everyWeeks, in: &data, now: Date())
            }
            return data.orders.last { $0.id == order.id } ?? order
        }
    }

    func edit(_ id: UUID, _ label: String, _ work: (inout Order) -> Void) {
        guard let index = places[id] else { return }
        change(label) { data in
            work(&data.orders[index])
        }
    }

    /// 编辑页保存，客户资料一起更新
    func save(_ order: Order, label: String? = nil) {
        guard let index = places[order.id] else { return }
        change(label ?? "修改 \(order.no) 号单") { data in
            var updated = order
            Self.link(&updated, in: &data)
            data.orders[index] = updated
        }
    }

    func assign(_ id: UUID, to staffIDs: [UUID]) {
        guard let index = places[id] else { return }
        let order = data.orders[index]
        let names = staffIDs.compactMap { staff($0)?.name }.joined(separator: "、")
        var updated = order
        updated.staffIDs = staffIDs
        updated.price = repriced(from: order, to: updated)
        change(names.isEmpty ? "\(order.no) 号单不派人" : "\(order.no) 号单派给\(names)") { data in
            data.orders[index] = updated
            guard let planID = order.planID, !staffIDs.isEmpty else { return }
            // 固定客户：后面几次还没派人的，也派给同一个人
            if let plan = data.plans.firstIndex(where: { $0.id == planID }), data.plans[plan].template.staffIDs.isEmpty {
                data.plans[plan].template.staffIDs = staffIDs
                data.plans[plan].template.price = updated.price
            }
            for other in data.orders.indices {
                let later = data.orders[other]
                guard later.planID == planID, later.start > order.start, later.state == .open, later.isLive,
                      later.staffIDs.isEmpty else { continue }
                data.orders[other].staffIDs = staffIDs
                data.orders[other].price = updated.price
            }
        }
    }

    /// 改了时长、人数后重新算钱。原来的钱是手填的，就不动它
    func repriced(from old: Order, to new: Order) -> Double? {
        guard !old.isPaid, old.price == nil || old.price == suggestedPrice(for: old) else { return new.price }
        return suggestedPrice(for: new) ?? new.price
    }

    /// 以前核对过的地方，客户档案和做过的单子里都找一遍
    func knownPoint(of address: String) -> CLLocationCoordinate2D? {
        func isChecked(_ place: Place) -> Bool { place.text == address && !place.needsCheck && place.coordinate != nil }
        let place = data.customers.first { isChecked($0.place) }?.place ?? data.orders.last { isChecked($0.place) }?.place
        return place?.coordinate
    }

    /// 加钟：时间加长，按小时算的把钱也加上
    func extend(_ id: UUID, hours: Double) {
        guard let order = order(id) else { return }
        let rate = data.service(order.serviceID)?.price
        edit(id, "\(order.no) 号单加 \(Fmt.number(hours)) 小时") { order in
            order.hours += hours
            if order.unit == .hour, let rate, let price = order.price {
                order.price = price + rate * hours * Double(max(1, order.staffIDs.count))
            }
        }
    }

    func finish(_ id: UUID) {
        edit(id, "\(order(id)?.no ?? 0) 号单做完了") { $0.state = .done }
    }

    func pay(_ id: UUID, by method: String) {
        edit(id, "\(order(id)?.no ?? 0) 号单收款") { order in
            order.isPaid = true
            order.payMethod = method
            order.paidAt = Date()
        }
    }

    func trash(_ id: UUID) {
        edit(id, "删除 \(order(id)?.no ?? 0) 号单") { $0.deletedAt = Date() }
    }

    var trashed: [Order] {
        data.orders.filter { !$0.isLive }.sorted { ($0.deletedAt ?? .distantPast) > ($1.deletedAt ?? .distantPast) }
    }

    func untrash(_ id: UUID) {
        guard let index = places[id] else { return }
        change("找回 \(data.orders[index].no) 号单") { $0.orders[index].deletedAt = nil }
    }

    /// 定位。同一个地址的客户档案、其他单子一起更新，核对一次就够了。不占撤销
    func pin(_ id: UUID, to point: CLLocationCoordinate2D, needsCheck: Bool) {
        guard let index = places[id] else { return }
        var after = data
        let address = after.orders[index].place.text
        after.orders[index].place.pin(to: point, needsCheck: needsCheck)
        guard !address.isEmpty else { return settle(after) }
        for other in after.orders.indices where after.orders[other].place.text == address {
            if after.orders[other].place.coordinate == nil || after.orders[other].place.needsCheck {
                after.orders[other].place.pin(to: point, needsCheck: needsCheck)
            }
        }
        for other in after.customers.indices where after.customers[other].place.text == address {
            if after.customers[other].place.coordinate == nil || after.customers[other].place.needsCheck {
                after.customers[other].place.pin(to: point, needsCheck: needsCheck)
            }
        }
        for other in after.plans.indices where after.plans[other].template.place.text == address {
            after.plans[other].template.place.pin(to: point, needsCheck: needsCheck)
        }
        settle(after)
    }

    /// 记下已经通知了谁。不算一步改动，不占撤销
    func markTold(_ orderIDs: [UUID], staff id: UUID) {
        var after = data
        for orderID in orderIDs {
            guard let index = places[orderID] else { continue }
            after.orders[index].told[id.uuidString] = after.orders[index].notice
        }
        settle(after)
    }

    /// 从这个时间以后不再固定来。这个时间之前的单照做
    func stopPlan(_ planID: UUID, after date: Date) {
        change("停掉固定安排") { data in
            Planner.stop(planID, after: date, in: &data, now: Date())
        }
    }

    /// 每天打开时补排固定客户的单，顺便清掉删了 30 天的
    func refreshDaily() {
        var after = data
        let made = Planner.extend(&after, now: Date())
        let old = Date().addingTimeInterval(-30 * 86_400)
        let count = after.orders.count
        after.orders.removeAll { ($0.deletedAt ?? .distantFuture) < old }
        if made > 0 || after.orders.count != count { settle(after) }
    }

    /// 把订单和客户资料对上：老客户补全电话地址，新客户自动建档
    private static func link(_ order: inout Order, in data: inout AppData) {
        let name = order.customerName.trimmed
        guard !name.isEmpty else {
            order.customerID = nil
            return
        }
        let phone = order.phone
        let address = order.place.text
        let index = data.customers.firstIndex { customer in
            guard customer.name == name else { return false }
            if !customer.phone.isEmpty, !phone.isEmpty { return customer.phone == phone }
            return customer.place.text.isEmpty || address.isEmpty || customer.place.text == address
        }
        guard let index else {
            let customer = Customer(name: name, phone: phone, place: order.place, care: order.care)
            data.customers.append(customer)
            order.customerID = customer.id
            return
        }
        let filed = data.customers[index]
        order.customerID = filed.id
        if phone.isEmpty {
            order.phone = filed.phone
        } else if filed.phone.isEmpty {
            data.customers[index].phone = phone
        }
        if order.care.isEmpty {
            order.care = filed.care
        } else {
            data.customers[index].care = order.care
        }
        if address.isEmpty {
            order.place = filed.place
        } else {
            // 档案里没地址、没核对过，或者这次又核对了一遍，都以订单上的为准
            let isChecked = order.place.coordinate != nil && !order.place.needsCheck
            if filed.place.text.isEmpty || filed.place.needsCheck || (filed.place.text == address && isChecked) {
                data.customers[index].place = order.place
            }
        }
    }

    // MARK: 员工、客户、服务

    func save(_ person: Staff) {
        change("保存员工\(person.name)") { data in
            if let index = data.staff.firstIndex(where: { $0.id == person.id }) {
                data.staff[index] = person
            } else {
                data.staff.append(person)
            }
        }
    }

    /// 有历史订单的员工只标记离职，没有的才真正删除
    func remove(_ person: Staff) {
        change("\(person.name)离开") { data in
            let hasHistory = data.orders.contains { $0.staffIDs.contains(person.id) }
            if hasHistory, let index = data.staff.firstIndex(where: { $0.id == person.id }) {
                data.staff[index].isActive = false
            } else {
                data.staff.removeAll { $0.id == person.id }
            }
        }
    }

    func addLeave(_ id: UUID, from: Date, to: Date) {
        guard let person = staff(id) else { return }
        change("\(person.name)请假") { data in
            guard let index = data.staff.firstIndex(where: { $0.id == id }) else { return }
            data.staff[index].leaves.append(Leave(from: min(from, to), to: max(from, to)))
        }
    }

    func save(_ person: Customer) {
        change("保存客户\(person.name)") { data in
            if let index = data.customers.firstIndex(where: { $0.id == person.id }) {
                data.customers[index] = person
            } else {
                data.customers.append(person)
            }
        }
    }

    func remove(_ person: Customer) {
        change("删除客户\(person.name)") { data in
            data.customers.removeAll { $0.id == person.id }
        }
    }

    func save(_ services: [Service]) {
        change("修改服务项目") { data in
            data.services = services
        }
    }

    // MARK: 文件

    private func load() {
        let manager = FileManager.default
        guard manager.fileExists(atPath: disk.file.path(percentEncoded: false)) else { return }
        do {
            data = try Disk.decode(Data(contentsOf: disk.file))
            reindex()
        } catch {
            // 读不出来就另存一份，绝不覆盖原文件的内容
            let kept = disk.folder.appending(path: "读不出来的数据-\(Int(Date().timeIntervalSince1970)).json")
            try? manager.copyItem(at: disk.file, to: kept)
            problem = "原来的单子读不出来，已经另外存好了。请让家里人到设置里导入最近的备份。"
        }
    }

    /// 导出一份给“共享”用
    func exportFile() -> URL? {
        let url = URL.temporaryDirectory.appending(path: "我们家派单备份-\(Fmt.machineDay(Date())).json")
        guard let bytes = try? Disk.encode(data), (try? bytes.write(to: url, options: .atomic)) != nil else { return nil }
        return url
    }

    func importFile(_ bytes: Data) throws {
        let incoming = try Disk.decode(bytes)
        change("导入备份") { $0 = incoming }
    }

    func replaceAll(with data: AppData, label: String) {
        change(label) { $0 = data }
    }
}
