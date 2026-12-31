import MapKit
import Observation
import SwiftUI

enum MapLook: String, CaseIterable, Identifiable {
    case plain = "普通地图"
    case satellite = "卫星照片"
    var id: String { rawValue }
}

enum Sheet: Identifiable, Equatable {
    case newOrder
    /// 照着以前的一张单再来一次
    case again(UUID)
    case editOrder(UUID)
    case changeTime(UUID)
    case assign(UUID)
    case pay(UUID)
    case tell
    case ledger
    case people
    case scan
    case plans
    case settings
    /// 设置里“家里人来设”那一页
    case family

    var id: String {
        switch self {
        case .newOrder: return "newOrder"
        case .again(let id): return "again-" + id.uuidString
        case .editOrder(let id): return "edit-" + id.uuidString
        case .changeTime(let id): return "time-" + id.uuidString
        case .assign(let id): return "assign-" + id.uuidString
        case .pay(let id): return "pay-" + id.uuidString
        case .tell: return "tell"
        case .ledger: return "ledger"
        case .people: return "people"
        case .scan: return "scan"
        case .plans: return "plans"
        case .settings: return "settings"
        case .family: return "family"
        }
    }
}

struct Toast: Identifiable, Equatable {
    let id = UUID()
    let text: String
    var canUndo = false
    /// 带一个“打开微信”的按钮
    var opensWeChat = false
    /// 带一个“收钱”的按钮
    var payOrderID: UUID?
}

/// 界面上的状态。手点和助手改的是同一份，所以说话和动手效果一样。
@MainActor
@Observable
final class UIState {
    var now = Date()
    var day = Calendar.china.startOfDay(for: Date())
    /// 往后翻还是往前翻，决定单子从哪边滑进来
    private(set) var dayStep = 1
    /// 展开的那张单
    var selectedOrderID: UUID?
    /// 刚标成做完的单。先盖上章给她看一眼，再收进“做完的”里
    var stampedOrderID: UUID?
    /// 只看这个员工的单和路线
    var focusStaffID: UUID?
    /// 正在给哪张单手动定位
    var pickingOrderID: UUID?
    var sheet: Sheet?
    var toast: Toast?
    /// 正在打字，键盘占了半屏
    var isTyping = false

    var camera: MapCameraPosition = .region(Area.district)
    /// 地图现在看到哪一级：小区、市区、婺城区、金华市
    var mapStop = MapStop.district
    var look = MapLook.plain
    var showsTraffic = false
    /// 语音搜到的地点
    var spotlight: PlaceHit?
    /// 地图现在露出来的范围，放大缩小按钮要用
    @ObservationIgnored var visible = Area.district

    /// 每隔一会儿更新现在几点。过了零点，自动翻到新的一天。返回是不是换了一天
    @discardableResult
    func tick() -> Bool {
        let calendar = Calendar.china
        let wasToday = calendar.isDate(day, inSameDayAs: now)
        let old = now
        now = Date()
        let isNewDay = !calendar.isDate(old, inSameDayAs: now)
        if isNewDay, wasToday { day = calendar.startOfDay(for: now) }
        return isNewDay
    }

    func show(day new: Date) {
        let target = Calendar.china.startOfDay(for: new)
        guard target != day else { return }
        dayStep = target > day ? 1 : -1
        withAnimation(Motion.paper) {
            day = target
            selectedOrderID = nil
        }
    }

    func showToday() { show(day: Date()) }

    // MARK: 地图

    func go(to region: MKCoordinateRegion) {
        withAnimation(Motion.fly) { camera = .region(region) }
    }

    func fly(to point: CLLocationCoordinate2D, meters: Double = 1100) {
        go(to: MKCoordinateRegion(center: point, latitudinalMeters: meters, longitudinalMeters: meters))
    }

    func zoom(by factor: Double) {
        let now = visible
        let height = min(Area.city.span.latitudeDelta, max(0.0015, now.span.latitudeDelta * factor))
        let width = min(Area.city.span.longitudeDelta, max(0.0015, now.span.longitudeDelta * factor))
        let span = MKCoordinateSpan(latitudeDelta: height, longitudeDelta: width)
        withAnimation(Motion.paper) {
            camera = .region(MKCoordinateRegion(center: now.center, span: span))
        }
    }

    @discardableResult
    func fit(_ orders: [Order]) -> Bool {
        let points = orders.filter { $0.state != .cancelled }.compactMap(\.place.coordinate)
        guard let region = Area.fitting(points) else { return false }
        go(to: region)
        return true
    }

    /// 左边翻到那一天、展开这张单，地图飞过去
    func reveal(_ order: Order, meters: Double = 1100) {
        let target = Calendar.china.startOfDay(for: order.start)
        if target != day { dayStep = target > day ? 1 : -1 }
        withAnimation(Motion.paper) {
            day = target
            selectedOrderID = order.id
            spotlight = nil
            if let focus = focusStaffID, !order.staffIDs.contains(focus) { focusStaffID = nil }
        }
        if let point = order.place.coordinate { fly(to: point, meters: meters) }
    }

    func say(_ text: String, undo: Bool = false, weChat: Bool = false, pay: UUID? = nil) {
        withAnimation(Motion.paper) {
            toast = Toast(text: text, canUndo: undo, opensWeChat: weChat, payOrderID: pay)
        }
    }
}
