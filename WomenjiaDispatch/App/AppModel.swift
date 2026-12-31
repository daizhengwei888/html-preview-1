import CoreLocation
import Observation
import SwiftUI
import UIKit

/// 要家里人来弄的事：App 快到期、云盘放不进去
struct FamilyNote: Identifiable, Equatable {
    enum Kind { case expiry, cloud }

    let kind: Kind
    let text: String
    var id: Kind { kind }

    static func all(now: Date) -> [FamilyNote] {
        [
            Expiry.note(now: now).map { FamilyNote(kind: .expiry, text: $0) },
            CloudFolder.note(now: now).map { FamilyNote(kind: .cloud, text: $0) },
        ]
        .compactMap { $0 }
    }
}

/// 把数据、界面、语音和助手接在一起。界面上每个按钮按下去做什么，都在这里。
@MainActor
@Observable
final class AppModel {
    /// Siri 和界面用的是同一份
    static let shared: AppModel = {
        #if DEBUG
        if Demo.isOn { return AppModel(store: Store(folder: Demo.folder())) }
        #endif
        return AppModel(store: Store())
    }()

    let store: Store
    let ui: UIState
    let settings: AppSettings
    let agent: Agent
    let voice: Voice
    let reader: Reader
    let reminders: Reminders

    /// 要处理的事，数据变了或过了一会儿才重算
    private(set) var issues: [Issue] = []
    private(set) var familyNotes: [FamilyNote] = []

    @ObservationIgnored private var resumesMicrophone = false

    init(store: Store) {
        let ui = UIState()
        let settings = AppSettings()
        let reader = Reader(settings: settings)
        let voice = Voice(settings: settings, reader: reader)
        let agent = Agent(store: store, ui: ui, settings: settings)
        self.store = store
        self.ui = ui
        self.settings = settings
        self.reader = reader
        self.voice = voice
        self.agent = agent
        reminders = Reminders()

        voice.onCommand = { [weak agent] text in
            guard let agent else { return }
            Task { await agent.submit(text) }
        }
        agent.onReply = { [weak voice] text in voice?.answer(text) }
        agent.hands = self
        store.onChange = { [weak self] in self?.dataChanged() }
    }

    // MARK: 打开、切走、每隔一会儿

    func open() async {
        #if DEBUG
        Demo.begin(self)
        #endif
        SpokenVoice.warmUp()
        store.refreshDaily()
        refreshIssues()
        await refreshReminders()
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(20))
            if ui.tick() { store.refreshDaily() }
            refreshIssues()
        }
    }

    /// 在系统设置里开关过提醒，回来要重新排一遍
    private func refreshReminders() async {
        await reminders.refresh()
        reminders.plan(store.data, expiry: Expiry.date)
    }

    /// 点“打开提醒”。允许以后，已经录好的单子马上排上
    func turnOnReminders() {
        Task {
            await reminders.ask()
            reminders.plan(store.data, expiry: Expiry.date)
        }
    }

    private func dataChanged() {
        refreshIssues()
        reminders.plan(store.data, expiry: Expiry.date)
    }

    private func refreshIssues() {
        let fresh = Checkup.run(store.data, now: Date())
        if fresh != issues { issues = fresh }
        let notes = FamilyNote.all(now: Date())
        if notes != familyNotes { familyNotes = notes }
    }

    /// 切到微信粘贴时麦克风会停，切回来自动接着听
    func sceneChanged(to phase: ScenePhase) {
        switch phase {
        case .background:
            store.flush()
            if voice.isOn {
                resumesMicrophone = true
                voice.stop()
            }
        case .active:
            if ui.tick() { store.refreshDaily() }
            refreshIssues()
            Task { await refreshReminders() }
            if resumesMicrophone {
                resumesMicrophone = false
                startMicrophone()
            }
        default:
            break
        }
    }

    // MARK: 语音

    func toggleMicrophone() {
        #if DEBUG
        if Demo.isOn { return Demo.talk(self) }
        #endif
        if reader.isSpeaking, voice.isOn {
            reader.stop()
        } else if voice.isOn {
            voice.stop()
        } else {
            startMicrophone()
        }
    }

    func startMicrophone() {
        voice.start(words: store.spokenWords + [settings.wakeWord])
        // 提前把网络接通，说完第一句就不用等
        if settings.hasKey { Task { await settings.client.warmUp() } }
    }

    func readDayAloud() {
        if reader.isSpeaking {
            reader.stop()
        } else {
            reader.speak(dayInWords(ui.day))
        }
    }

    func dayInWords(_ day: Date) -> String {
        DayBriefing.make(store.orders(on: day), day: day, now: Date()) { store.staffNames(of: $0) }
    }

    // MARK: 看

    func toggle(_ order: Order) {
        if ui.selectedOrderID == order.id {
            withAnimation(Motion.paper) { ui.selectedOrderID = nil }
        } else {
            ui.reveal(order)
        }
    }

    /// 只看一个人。传 nil 就是看全部
    func focus(_ id: UUID?) {
        withAnimation(Motion.paper) {
            ui.focusStaffID = id
            ui.selectedOrderID = nil
        }
        ui.fit(shownOrders)
    }

    /// 左边和地图上现在露出来的单
    var shownOrders: [Order] {
        let all = store.orders(on: ui.day)
        guard let focus = ui.focusStaffID else { return all }
        return all.filter { $0.staffIDs.contains(focus) }
    }

    func goTo(_ stop: MapStop) {
        switch stop {
        case .city: ui.go(to: Area.city)
        case .district: ui.go(to: Area.district)
        case .downtown: ui.go(to: Area.downtown)
        case .block:
            // 去选中的那张单；没选中就去下一张要做的
            let next = shownOrders.first { $0.state == .open && $0.end > ui.now } ?? shownOrders.first
            let target = store.order(ui.selectedOrderID) ?? next
            ui.fly(to: target?.place.coordinate ?? ui.visible.center, meters: 500)
        }
    }

    func showDayOnMap() {
        if !ui.fit(shownOrders) { ui.say("这天没有定位好的单子") }
    }

    /// “要处理”里的按钮
    func handle(_ issue: Issue) {
        guard let order = store.order(issue.orderID) else {
            ui.sheet = .ledger
            return
        }
        switch issue.kind {
        case .overtime: finish(order)
        case .away, .unassigned:
            ui.reveal(order)
            ui.sheet = .assign(order.id)
        case .clash, .travel: ui.reveal(order)
        case .retell, .tell:
            ui.show(day: order.start)
            ui.sheet = .tell
        case .place: ui.reveal(order, meters: 500)
        case .unpaid: ui.sheet = .ledger
        }
    }

    // MARK: 订单上的动作

    /// 标成做完：先盖章，停一下，再收进“做完的”里
    func finish(_ order: Order) {
        withAnimation(Motion.stamp) {
            ui.stampedOrderID = order.id
            store.finish(order.id)
        }
        let owes = !order.isPaid && (order.price ?? 0) > 0
        ui.say(owes ? "\(order.no) 号单做完了，钱收到了吗？" : "\(order.no) 号单做完了", undo: true, pay: owes ? order.id : nil)
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            guard ui.stampedOrderID == order.id else { return }
            withAnimation(Motion.paper) {
                ui.stampedOrderID = nil
                if ui.selectedOrderID == order.id { ui.selectedOrderID = nil }
            }
        }
    }

    func extend(_ order: Order, hours: Double = 1) {
        withAnimation(Motion.paper) { store.extend(order.id, hours: hours) }
        guard let longer = store.order(order.id) else { return }
        ui.say("加了 \(Fmt.number(hours)) 小时，做到\(Fmt.spokenClock(longer.end))", undo: true)
    }

    func restore(_ order: Order) {
        withAnimation(Motion.paper) { store.edit(order.id, "\(order.no) 号单恢复") { $0.state = .open } }
        ui.say("\(order.no) 号单恢复了", undo: true)
    }

    func cancel(_ order: Order) {
        withAnimation(Motion.paper) { store.edit(order.id, "取消 \(order.no) 号单") { $0.state = .cancelled } }
        ui.say("\(order.no) 号单取消了", undo: true)
    }

    func trash(_ order: Order) {
        withAnimation(Motion.paper) {
            if ui.selectedOrderID == order.id { ui.selectedOrderID = nil }
            store.trash(order.id)
        }
        ui.say("\(order.no) 号单删掉了", undo: true)
    }

    /// 从这张单以后就不固定来了，这张单照做。不传单，就是从现在起都不来了
    func stopPlan(_ id: UUID, after order: Order? = nil) {
        withAnimation(Motion.paper) { store.stopPlan(id, after: order?.start ?? Date()) }
        ui.say(order == nil ? "不固定来了，后面的单都删掉了" : "这次照做，后面的单都删掉了", undo: true)
    }

    func undo() {
        let label = withAnimation(Motion.paper) { store.undo() }
        guard let label else { return }
        ui.say("撤销了：\(label)")
    }

    // MARK: 发微信

    func tellFirst(_ order: Order) {
        ui.show(day: order.start)
        ui.sheet = .tell
    }

    /// 复制给一个员工的派单，同时记下已经告诉过了
    func copyForStaff(_ person: Staff, _ orders: [Order]) {
        UIPasteboard.general.string = StaffText.make(orders, for: person) { store.staffNames(of: $0) }
        store.markTold(orders.map(\.id), staff: person.id)
    }

    func copyForCustomer(_ kind: CustomerText, _ order: Order) {
        UIPasteboard.general.string = kind.make(order, staff: store.staffNames(of: order), hotline: settings.hotline.trimmed)
        ui.say("复制好了，去微信粘贴给\(order.customerName.isEmpty ? "客户" : order.customerName)", weChat: true)
    }

    func openWeChat() {
        guard let url = URL(string: "weixin://") else { return }
        UIApplication.shared.open(url) { [ui] opened in
            if !opened { ui.say("这台 iPad 还没装微信") }
        }
    }

    // MARK: 位置

    /// 保存后还没有坐标的，自动搜一次
    func locateIfNeeded(_ id: UUID) {
        guard let order = store.order(id), order.place.coordinate == nil, !order.place.text.isEmpty else { return }
        Task {
            guard let hit = await PlaceSearch.find(order.place.text).first else {
                ui.say("地图上没找到“\(order.place.text)”，点开那张单，在地图上点一下")
                return
            }
            store.pin(id, to: hit.coordinate, needsCheck: true)
            if ui.selectedOrderID == id { ui.fly(to: hit.coordinate) }
        }
    }

    func confirmPlace(_ order: Order) {
        guard let point = order.place.coordinate else { return }
        withAnimation(Motion.paper) { store.pin(order.id, to: point, needsCheck: false) }
        ui.say("记住了，下次去\(order.place.text)不用再核对")
    }

    func startPicking(_ order: Order) {
        withAnimation(Motion.paper) { ui.pickingOrderID = order.id }
        if let point = order.place.coordinate {
            ui.fly(to: point, meters: 500)
        } else {
            ui.go(to: Area.downtown)
        }
    }

    func finishPicking(at point: CLLocationCoordinate2D?) {
        guard let point, let order = store.order(ui.pickingOrderID) else { return }
        withAnimation(Motion.paper) {
            ui.pickingOrderID = nil
            ui.selectedOrderID = order.id
            store.pin(order.id, to: point, needsCheck: false)
        }
        ui.say("位置放好了，下次不用再点")
    }

    // MARK: 练习

    func loadSample() {
        Task { await SampleData.load(into: store, ui: ui) }
    }

    func clearSample() {
        store.replaceAll(with: AppData(), label: "清空练习的单子")
        ui.selectedOrderID = nil
        ui.focusStaffID = nil
        ui.showToday()
        ui.go(to: Area.district)
    }
}
