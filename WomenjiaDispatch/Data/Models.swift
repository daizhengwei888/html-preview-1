import CoreLocation
import Foundation

// MARK: 服务

enum ServiceUnit: String, Codable, CaseIterable, Identifiable {
    case hour = "小时"
    case square = "平方"
    case visit = "次"
    case month = "个月"
    case project = "项"

    var id: String { rawValue }
}

struct Service: Codable, Identifiable, Hashable {
    var id = UUID().uuidString
    var name = ""
    var unit = ServiceUnit.hour
    /// 一个单位多少钱。按小时的，是每人每小时
    var price: Double?
    /// 一般做多久，新增订单时先填这个
    var hours = 3.0
    var isActive = true

    /// 开张时的清单，名字和价格来自“我们家”网页。保姆、维修、承包先关着，用得上再到设置里打开。
    static let starters = [
        Service(id: "daily", name: "日常保洁", unit: .hour, price: 40, hours: 3),
        Service(id: "deep", name: "开荒保洁", unit: .square, price: nil, hours: 8),
        Service(id: "repair", name: "家电维修", unit: .visit, price: 80, hours: 1, isActive: false),
        Service(id: "nanny", name: "保姆月嫂", unit: .month, price: 6800, hours: 8, isActive: false),
        Service(id: "contract", name: "承包合作", unit: .project, price: 1999, hours: 8, isActive: false),
    ]
}

// MARK: 地点

struct Place: Codable, Hashable {
    /// 小区、路名或单位名，地图靠它定位
    var text = ""
    /// 楼栋、单元、房号
    var room = ""
    var latitude: Double?
    var longitude: Double?
    /// 位置是自动搜出来的，还没人核对
    var needsCheck = false

    var full: String { room.isEmpty ? text : text + " " + room }

    var coordinate: CLLocationCoordinate2D? {
        guard let latitude, let longitude else { return nil }
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    mutating func pin(to point: CLLocationCoordinate2D, needsCheck: Bool) {
        latitude = point.latitude
        longitude = point.longitude
        self.needsCheck = needsCheck
    }

    mutating func unpin() {
        latitude = nil
        longitude = nil
        needsCheck = false
    }

    /// 两地直线距离，米
    func distance(to other: Place) -> Double? {
        guard let a = coordinate, let b = other.coordinate else { return nil }
        return CLLocation(latitude: a.latitude, longitude: a.longitude)
            .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
    }
}

// MARK: 人

/// 请假，按整天算，头尾都包括
struct Leave: Codable, Hashable {
    var from = Date()
    var to = Date()

    func covers(_ date: Date) -> Bool {
        let calendar = Calendar.china
        let day = calendar.startOfDay(for: date)
        return calendar.startOfDay(for: from) <= day && day <= calendar.startOfDay(for: to)
    }
}

struct Staff: Codable, Identifiable, Hashable {
    var id = UUID()
    var name = ""
    var phone = ""
    var note = ""
    /// 会做哪些服务。空着就是都会
    var skills: [String] = []
    var leaves: [Leave] = []
    /// 离职后设为 false，历史订单里仍能看到名字
    var isActive = true

    func isOff(on date: Date) -> Bool { leaves.contains { $0.covers(date) } }
    func can(_ serviceID: String) -> Bool { skills.isEmpty || skills.contains(serviceID) }
}

struct Customer: Codable, Identifiable, Hashable {
    var id = UUID()
    var name = ""
    var phone = ""
    var place = Place()
    var note = ""
    /// 家里有宝宝、有宠物这类，派单时要提醒阿姨
    var care: [String] = []

    static let careChoices = ["有宝宝", "有孕妇", "有老人", "有宠物", "怕吵", "自己开门"]
}

// MARK: 订单

/// 存在数据里的状态，只有三种
enum OrderState: String, Codable {
    case open, done, cancelled
}

/// 显示用的阶段，由“派了谁、现在几点”推算出来，不用员工手机配合
enum Stage: String, CaseIterable, Identifiable {
    case waiting = "还没派人"
    case assigned = "派好了"
    case working = "正在做"
    case overtime = "到点了"
    case done = "做完了"
    case cancelled = "取消了"

    var id: String { rawValue }
}

struct Order: Codable, Identifiable, Hashable {
    var id = UUID()
    /// 单号，从 1 往上排，说话时用“12 号单”来指
    var no = 0
    var customerID: UUID?
    var customerName = ""
    var phone = ""
    var place = Place()
    var serviceID = "daily"
    var serviceName = "日常保洁"
    var unit = ServiceUnit.hour
    /// 平方数、次数这类。按小时的服务用 hours，不用它
    var quantity: Double?
    var start = Date()
    var hours = 3.0
    var staffIDs: [UUID] = []
    var price: Double?
    var isPaid = false
    var payMethod = ""
    var paidAt: Date?
    var state = OrderState.open
    var note = ""
    var care: [String] = []
    /// 通知过谁、当时通知的内容。内容变了，就要重新通知
    var told: [String: String] = [:]
    /// 属于哪个固定安排
    var planID: UUID?
    /// 删除的先留 30 天
    var deletedAt: Date?
    var createdAt = Date()

    var end: Date { start.addingTimeInterval(hours * 3600) }
    var isLive: Bool { deletedAt == nil }

    /// 3小时、120平方、1次
    var amountText: String {
        if unit == .hour { return Fmt.number(hours) + "小时" }
        guard let quantity else { return Fmt.number(hours) + "小时" }
        return Fmt.number(quantity) + unit.rawValue
    }

    func stage(at now: Date) -> Stage {
        switch state {
        case .done: return .done
        case .cancelled: return .cancelled
        case .open:
            if staffIDs.isEmpty { return .waiting }
            if now < start { return .assigned }
            return now < end ? .working : .overtime
        }
    }

    /// 员工需要知道的内容。这里面任何一项变了，都算“要重新通知”
    var notice: String {
        [Fmt.machine(start), Fmt.number(hours), place.full, serviceName, amountText, note, care.joined(separator: ",")]
            .joined(separator: "|")
    }

    func hasTold(_ staffID: UUID) -> Bool { told[staffID.uuidString] == notice }
    func wasToldBefore(_ staffID: UUID) -> Bool { told[staffID.uuidString] != nil }

    mutating func use(_ service: Service) {
        serviceID = service.id
        serviceName = service.name
        unit = service.unit
        hours = service.hours
        switch service.unit {
        case .hour, .square: quantity = nil
        case .visit, .month, .project: quantity = 1
        }
    }
}

/// 固定客户：每隔几周来一次
struct Plan: Codable, Identifiable, Hashable {
    var id = UUID()
    var template = Order()
    var everyWeeks = 1
    /// 下一次还没生成的时间
    var next = Date()
    var isPaused = false

    var rhythm: String {
        switch everyWeeks {
        case ...1: return "每周"
        case 2: return "每两周"
        case 3: return "每三周"
        default: return "每四周"
        }
    }
}

struct LogLine: Codable, Identifiable, Hashable {
    var id = UUID()
    var date = Date()
    var text = ""
    /// 手动，还是助手做的
    var by = "手动"
}

struct AppData: Codable {
    var version = 2
    var nextNo = 1
    var staff: [Staff] = []
    var customers: [Customer] = []
    var orders: [Order] = []
    var services: [Service] = Service.starters
    var plans: [Plan] = []
    var log: [LogLine] = []
    /// 正在看示例数据
    var isSample = false

    func service(_ id: String) -> Service? { services.first { $0.id == id } }
}

// MARK: 读旧数据

// 缺了哪一项就用默认值。这样以后加字段，旧数据照样能打开。
private extension KeyedDecodingContainer {
    func value<T: Decodable>(_ key: Key, or fallback: T) throws -> T {
        try decodeIfPresent(T.self, forKey: key) ?? fallback
    }
}

extension Service {
    init(from decoder: Decoder) throws {
        self.init()
        let box = try decoder.container(keyedBy: CodingKeys.self)
        id = try box.value(.id, or: id)
        name = try box.value(.name, or: name)
        unit = try box.value(.unit, or: unit)
        price = try box.decodeIfPresent(Double.self, forKey: .price)
        hours = try box.value(.hours, or: hours)
        isActive = try box.value(.isActive, or: isActive)
    }
}

extension Place {
    init(from decoder: Decoder) throws {
        self.init()
        let box = try decoder.container(keyedBy: CodingKeys.self)
        text = try box.value(.text, or: text)
        room = try box.value(.room, or: room)
        latitude = try box.decodeIfPresent(Double.self, forKey: .latitude)
        longitude = try box.decodeIfPresent(Double.self, forKey: .longitude)
        needsCheck = try box.value(.needsCheck, or: needsCheck)
    }
}

extension Staff {
    init(from decoder: Decoder) throws {
        self.init()
        let box = try decoder.container(keyedBy: CodingKeys.self)
        id = try box.value(.id, or: id)
        name = try box.value(.name, or: name)
        phone = try box.value(.phone, or: phone)
        note = try box.value(.note, or: note)
        skills = try box.value(.skills, or: skills)
        leaves = try box.value(.leaves, or: leaves)
        isActive = try box.value(.isActive, or: isActive)
    }
}

extension Customer {
    init(from decoder: Decoder) throws {
        self.init()
        let box = try decoder.container(keyedBy: CodingKeys.self)
        id = try box.value(.id, or: id)
        name = try box.value(.name, or: name)
        phone = try box.value(.phone, or: phone)
        place = try box.value(.place, or: place)
        note = try box.value(.note, or: note)
        care = try box.value(.care, or: care)
    }
}

/// 第一版用过、现在换了名字的字段
private enum OldKeys: String, CodingKey { case kind, area, pricePerHour, pricePerSquare }

extension Order {
    init(from decoder: Decoder) throws {
        self.init()
        let box = try decoder.container(keyedBy: CodingKeys.self)
        id = try box.value(.id, or: id)
        no = try box.value(.no, or: no)
        customerID = try box.decodeIfPresent(UUID.self, forKey: .customerID)
        customerName = try box.value(.customerName, or: customerName)
        phone = try box.value(.phone, or: phone)
        place = try box.value(.place, or: place)
        serviceID = try box.value(.serviceID, or: serviceID)
        serviceName = try box.value(.serviceName, or: serviceName)
        unit = try box.value(.unit, or: unit)
        quantity = try box.decodeIfPresent(Double.self, forKey: .quantity)
        start = try box.decode(Date.self, forKey: .start)
        hours = try box.value(.hours, or: hours)
        staffIDs = try box.value(.staffIDs, or: staffIDs)
        price = try box.decodeIfPresent(Double.self, forKey: .price)
        isPaid = try box.value(.isPaid, or: isPaid)
        payMethod = try box.value(.payMethod, or: payMethod)
        paidAt = try box.decodeIfPresent(Date.self, forKey: .paidAt)
        state = try box.value(.state, or: state)
        note = try box.value(.note, or: note)
        care = try box.value(.care, or: care)
        told = try box.value(.told, or: told)
        planID = try box.decodeIfPresent(UUID.self, forKey: .planID)
        deletedAt = try box.decodeIfPresent(Date.self, forKey: .deletedAt)
        createdAt = try box.value(.createdAt, or: createdAt)

        let old = try decoder.container(keyedBy: OldKeys.self)
        if let kind = try old.decodeIfPresent(String.self, forKey: .kind), let service = Service.starters.first(where: { $0.name == kind }) {
            serviceID = service.id
            serviceName = service.name
            unit = service.unit
            quantity = try old.decodeIfPresent(Double.self, forKey: .area)
        }
    }
}

extension AppData {
    init(from decoder: Decoder) throws {
        self.init()
        let box = try decoder.container(keyedBy: CodingKeys.self)
        version = try box.value(.version, or: version)
        nextNo = try box.value(.nextNo, or: nextNo)
        staff = try box.value(.staff, or: staff)
        customers = try box.value(.customers, or: customers)
        orders = try box.value(.orders, or: orders)
        services = try box.value(.services, or: services)
        plans = try box.value(.plans, or: plans)
        log = try box.value(.log, or: log)
        isSample = try box.value(.isSample, or: isSample)

        let old = try decoder.container(keyedBy: OldKeys.self)
        for (key, id) in [(OldKeys.pricePerHour, "daily"), (OldKeys.pricePerSquare, "deep")] {
            guard let price = try old.decodeIfPresent(Double.self, forKey: key),
                  let index = services.firstIndex(where: { $0.id == id }) else { continue }
            services[index].price = price
        }
        version = 2
    }
}
