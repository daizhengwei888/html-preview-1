import CoreLocation
import XCTest
@testable import WomenjiaDispatch

@MainActor
final class DispatchTests: XCTestCase {
    /// 2027-01-04 是周一
    private let monday = Fmt.parse("2027-01-04 08:00")!

    private func at(_ text: String) -> Date { Fmt.parse(text)! }

    private func makeStore() -> Store {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return Store(folder: folder)
    }

    private func order(_ start: String, hours: Double = 3, customer: String = "张女士", place: String = "丹溪路", staff: [UUID] = []) -> Order {
        var order = Order()
        order.start = at(start)
        order.hours = hours
        order.customerName = customer
        order.place = Place(text: place, room: "1 栋", latitude: 29.10, longitude: 119.64)
        order.staffIDs = staff
        return order
    }

    // MARK: 时间和文字

    func testSpokenTime() {
        XCTAssertEqual(Fmt.spokenClock(at("2027-01-04 14:00")), "下午2点")
        XCTAssertEqual(Fmt.spokenClock(at("2027-01-04 09:30")), "上午9点半")
        XCTAssertEqual(Fmt.spokenClock(at("2027-01-04 12:15")), "中午12点15分")
        XCTAssertEqual(Fmt.spokenClock(at("2027-01-04 19:00")), "晚上7点")
    }

    func testStartOfDayMatchesCalendar() {
        for text in ["2027-01-04 00:00", "2027-01-04 07:59", "2027-01-04 08:00", "2027-01-04 23:59", "2026-12-31 16:00"] {
            XCTAssertEqual(Fmt.startOfDay(at(text)), Calendar.china.startOfDay(for: at(text)), text)
        }
    }

    func testDayNames() {
        XCTAssertEqual(Fmt.dayName(at("2027-01-05 23:59"), now: monday), "明天")
        XCTAssertEqual(Fmt.dayName(at("2027-01-06 00:00"), now: monday), "后天")
        XCTAssertEqual(Fmt.dayName(at("2027-01-09 10:00"), now: monday), "1月9日 周六")
        XCTAssertEqual(Fmt.shortDay(at("2027-01-09 10:00"), now: monday), "周六")
    }

    func testPhoneAndNumber() {
        XCTAssertEqual("13812345678".spacedPhone, "138 1234 5678")
        XCTAssertEqual("057983111203".spacedPhone, "057983111203")
        XCTAssertEqual(Fmt.number(2.5), "2.5")
        XCTAssertEqual(Fmt.number(120), "120")
    }

    // MARK: 听话

    func testWakeWord() {
        XCTAssertEqual(WakeWord.cut("小家", from: "小家，明天谁有空"), "明天谁有空")
        XCTAssertEqual(WakeWord.cut("小家", from: "小佳明天谁有空"), "明天谁有空")
        XCTAssertEqual(WakeWord.cut("小家", from: "小家"), "")
        XCTAssertNil(WakeWord.cut("小家", from: "那个小家电坏了"))
        XCTAssertNil(WakeWord.cut("小家", from: "今天天气不错"))
    }

    func testYesAndNo() {
        for word in ["好的", "行吧", "可以的", "嗯嗯", "好嘞", "要", "发吧", "就她"] { XCTAssertEqual(Agent.yesOrNo(word), true, word) }
        for word in ["不要", "不用了", "算了", "等一下", "先不要"] { XCTAssertEqual(Agent.yesOrNo(word), false, word) }
        for word in ["对了", "明天谁有空", "派给王姐"] { XCTAssertNil(Agent.yesOrNo(word), word) }
    }

    func testSingleRequest() {
        XCTAssertTrue(Agent.isSingle("明天下午两点给张女士加一单保洁"))
        XCTAssertFalse(Agent.isSingle("把七号单取消，然后加一单"))
    }

    // MARK: 订单

    func testAddLinksCustomerAndUndo() {
        let store = makeStore()
        let first = store.add(order("2027-01-04 14:00"))
        XCTAssertEqual(first.no, 1)
        XCTAssertEqual(store.data.customers.count, 1)
        var again = order("2027-01-08 09:00")
        again.place = Place()
        let second = store.add(again)
        XCTAssertEqual(second.place.text, "丹溪路", "老客户没说地址，要用上次的")
        XCTAssertEqual(store.data.customers.count, 1)
        XCTAssertNotNil(store.undo())
        XCTAssertEqual(store.data.orders.count, 1)
    }

    func testTwinIsFound() {
        let store = makeStore()
        store.add(order("2027-01-04 14:00"))
        XCTAssertNotNil(store.twin(of: order("2027-01-04 14:30")))
        XCTAssertNil(store.twin(of: order("2027-01-05 14:00")))
    }

    func testPriceFollowsHoursAndPeople() {
        let store = makeStore()
        store.save(Staff(name: "李阿姨"))
        store.save(Staff(name: "王姐"))
        var draft = order("2027-01-04 14:00")
        draft.price = store.suggestedPrice(for: draft)
        let saved = store.add(draft)
        XCTAssertEqual(saved.price, 120)
        store.assign(saved.id, to: store.activeStaff.map(\.id))
        XCTAssertEqual(store.order(saved.id)?.price, 240, "两个人去，钱算两份")
        store.extend(saved.id, hours: 1)
        XCTAssertEqual(store.order(saved.id)?.price, 320)
        store.edit(saved.id, "手填") { $0.price = 300 }
        store.assign(saved.id, to: [store.activeStaff[0].id])
        XCTAssertEqual(store.order(saved.id)?.price, 300, "手填过的价钱不能动")
    }

    func testRepeatingCustomer() {
        let store = makeStore()
        store.save(Staff(name: "李阿姨"))
        let li = store.activeStaff[0].id
        var draft = order("2027-01-04 14:00")
        draft.start = Date().addingTimeInterval(3600)
        let first = store.add(draft, everyWeeks: 1)
        XCTAssertEqual(store.data.orders.count, 3, "这次，加上三周之内的后两次")
        store.assign(first.id, to: [li])
        XCTAssertTrue(store.data.orders.allSatisfy { $0.staffIDs == [li] }, "派一次，后面几次也派给她")
        store.stopPlan(first.planID!, after: first.start)
        XCTAssertEqual(store.data.orders.filter(\.isLive).map(\.id), [first.id], "这次照做，后面的都删掉")
    }

    func testPinOnceForSameAddress() {
        let store = makeStore()
        var draft = order("2027-01-04 14:00")
        draft.place = Place(text: "丹溪路")
        let first = store.add(draft)
        draft.id = UUID()
        draft.start = at("2027-01-05 14:00")
        let second = store.add(draft)
        store.pin(first.id, to: CLLocationCoordinate2D(latitude: 29.1, longitude: 119.6), needsCheck: false)
        XCTAssertEqual(store.order(second.id)?.place.latitude, 29.1)
        XCTAssertNotNil(store.knownPoint(of: "丹溪路"))
    }

    // MARK: 找问题

    func testCheckup() {
        let store = makeStore()
        store.save(Staff(name: "李阿姨"))
        let li = store.activeStaff[0].id
        store.add(order("2027-01-04 09:00", staff: [li]))
        store.add(order("2027-01-04 11:00", customer: "王先生", place: "江北", staff: [li]))
        store.add(order("2027-01-04 15:00", customer: "赵主任", place: "江南"))
        store.addLeave(li, from: at("2027-01-05 00:00"), to: at("2027-01-05 00:00"))
        store.add(order("2027-01-05 09:00", customer: "钱女士", place: "秋滨", staff: [li]))
        let kinds = Checkup.run(store.data, now: monday).map(\.kind)
        XCTAssertTrue(kinds.contains(.clash))
        XCTAssertTrue(kinds.contains(.unassigned))
        XCTAssertTrue(kinds.contains(.away))
        XCTAssertTrue(kinds.contains(.tell))
        XCTAssertEqual(kinds, kinds.sorted(), "急的排前面")
    }

    func testToldAgainAfterChange() {
        let store = makeStore()
        store.save(Staff(name: "李阿姨"))
        let li = store.activeStaff[0].id
        let saved = store.add(order("2027-01-04 14:00", staff: [li]))
        store.markTold([saved.id], staff: li)
        XCTAssertTrue(store.order(saved.id)!.hasTold(li))
        store.edit(saved.id, "改时间") { $0.start = self.at("2027-01-04 16:00") }
        XCTAssertFalse(store.order(saved.id)!.hasTold(li))
        XCTAssertTrue(store.order(saved.id)!.wasToldBefore(li))
    }

    func testRanking() {
        let store = makeStore()
        for name in ["李阿姨", "王姐", "陈师傅"] { store.save(Staff(name: name)) }
        let li = store.activeStaff[0].id
        let wang = store.activeStaff[1].id
        store.add(order("2027-01-04 13:00", staff: [li]))
        store.addLeave(wang, from: monday, to: monday)
        let list = store.candidates(for: order("2027-01-04 14:00", customer: "孙经理", place: "江北"))
        XCTAssertEqual(list.first?.person.name, "陈师傅")
        XCTAssertFalse(list.first { $0.id == li }!.isFree)
        XCTAssertEqual(list.first { $0.id == wang }?.reason, "这天请假")
    }

    // MARK: 账、文字、提醒

    func testLedger() {
        let store = makeStore()
        store.save(Staff(name: "李阿姨"))
        var paid = order("2027-01-04 14:00", staff: [store.activeStaff[0].id])
        paid.price = 120
        var owed = order("2027-01-05 14:00", customer: "王,先生")
        owed.price = 80
        let a = store.add(paid)
        let b = store.add(owed)
        store.finish(a.id)
        store.pay(a.id, by: "微信")
        store.finish(b.id)
        let report = MonthReport.make(store.data, month: monday)
        XCTAssertEqual(report.received, 120)
        XCTAssertEqual(report.owed, 80)
        XCTAssertEqual(report.workers.first?.hours, 3)
        XCTAssertTrue(report.csv { _ in "" }.contains("\"王,先生\""))
    }

    func testStaffTextLeavesOutUncheckedLink() {
        let li = Staff(name: "李阿姨")
        var job = order("2027-01-04 14:00")
        job.care = ["有宝宝"]
        XCTAssertTrue(StaffText.make([job], for: li) { _ in ["李阿姨"] }.contains("uri.amap.com"))
        XCTAssertTrue(StaffText.make([job], for: li) { _ in ["李阿姨"] }.contains("温和的清洁剂"))
        job.place.needsCheck = true
        XCTAssertFalse(StaffText.make([job], for: li) { _ in ["李阿姨"] }.contains("uri.amap.com"))
    }

    func testReminders() {
        let store = makeStore()
        store.add(order("2027-01-04 14:00"))
        store.add(order("2027-01-05 09:00", customer: "王先生", place: "江北"))
        let list = ReminderPlan.make(store.data, now: monday, expiry: nil)
        XCTAssertTrue(list.contains { $0.id.hasPrefix("waiting-") && $0.date == at("2027-01-04 13:00") })
        XCTAssertTrue(list.contains { $0.id == "tomorrow-2027-01-05" && $0.date == at("2027-01-04 17:30") })
        XCTAssertLessThanOrEqual(list.count, ReminderPlan.most)
    }

    // MARK: 数据文件

    func testOldFileStillOpens() throws {
        let old = """
        {"version":1,"nextNo":2,"pricePerHour":45,"orders":[{"no":1,"kind":"开荒保洁","area":120,"start":"2027-01-04T06:00:00Z","hours":8}]}
        """
        let data = try Disk.decode(Data(old.utf8))
        XCTAssertEqual(data.orders[0].serviceName, "开荒保洁")
        XCTAssertEqual(data.orders[0].quantity, 120)
        XCTAssertEqual(data.service("daily")?.price, 45)
    }

    func testSavedFileOpensAgain() throws {
        // 存盘时秒后面的零头会去掉，所以存两遍再比
        let once = try Disk.decode(Disk.encode(SampleData.make(now: monday)))
        let twice = try Disk.decode(Disk.encode(once))
        XCTAssertEqual(once.orders, twice.orders)
        XCTAssertEqual(once.staff, twice.staff)
        XCTAssertEqual(once.services, twice.services)
    }

    // MARK: 快不快

    /// 五千张单大约是十来年的量。改一张单要在一帧（16 毫秒）里办完，手感才不顿
    func testChangeIsFastWithManyOrders() {
        let store = makeStore()
        var data = AppData()
        data.staff = (0..<12).map { Staff(name: "员工\($0)") }
        for index in 0..<5000 {
            var one = order("2027-01-04 08:00", customer: "客户\(index % 400)", staff: [data.staff[index % 12].id])
            one.no = index + 1
            one.start = monday.addingTimeInterval(Double(index - 4800) * 2 * 3600)
            data.orders.append(one)
        }
        data.nextNo = 5001
        store.replaceAll(with: data, label: "很多单")
        let id = store.data.orders[4900].id
        let clock = ContinuousClock()
        var slowest = Duration.zero
        for round in 0..<20 {
            slowest = max(slowest, clock.measure { store.edit(id, "改") { $0.hours = Double(round % 5 + 1) } })
        }
        print("改一张单最慢 \(slowest)")
        XCTAssertLessThan(slowest, .milliseconds(60), "调试版放宽到 60 毫秒，正式版会快好几倍")
        let check = clock.measure { _ = Checkup.run(store.data, now: monday) }
        print("找一遍问题 \(check)")
        XCTAssertLessThan(check, .milliseconds(120))
    }
}
