import CoreLocation
import Foundation

/// 练习用的假数据，地点用的是金华的公共场所。故意留了几件要处理的事，好让人一样样试。
@MainActor
enum SampleData {
    private struct Spot {
        let text: String
        let room: String
        let latitude: Double
        let longitude: Double
    }

    private static let spots = [
        Spot(text: "浙江师范大学", room: "行政楼 201", latitude: 29.136, longitude: 119.643),
        Spot(text: "金华站", room: "南广场办公室", latitude: 29.1125, longitude: 119.6308),
        Spot(text: "中国婺剧院", room: "后台休息室", latitude: 29.099, longitude: 119.664),
        Spot(text: "婺城区人民政府", room: "3 楼会议室", latitude: 29.088, longitude: 119.573),
        Spot(text: "白龙桥镇", room: "临江路仓库", latitude: 29.078, longitude: 119.558),
    ]

    static func load(into store: Store, ui: UIState) async {
        let data = make(now: Date())
        store.replaceAll(with: data, label: "放入练习的单子")
        ui.showToday()
        ui.fit(data.orders.filter { Calendar.china.isDateInToday($0.start) })

        // 上面的坐标是大概的，能搜到就换成准的
        for sample in data.orders {
            guard let hit = await PlaceSearch.find(sample.place.text).first, store.data.isSample else { continue }
            store.pin(sample.id, to: hit.coordinate, needsCheck: false)
        }
    }

    static func make(now: Date) -> AppData {
        var data = AppData()
        data.isSample = true
        data.staff = [
            Staff(name: "李阿姨", phone: "13800000001", note: "细心，客户都夸"),
            Staff(name: "王姐", phone: "13800000002", note: "会擦高层玻璃"),
            Staff(name: "陈师傅", phone: "13800000003", note: "开荒"),
            Staff(name: "小周", phone: "13800000004"),
        ]
        let li = data.staff[0].id
        let wang = data.staff[1].id
        let chen = data.staff[2].id

        // 以现在的整点为准，保证打开就能看到“正在做”和“还没派人”
        let hour = Calendar.china.dateInterval(of: .hour, for: now)?.start ?? now
        func add(
            _ spot: Int, _ customer: String, _ service: Int, from offset: Double, hours: Double,
            quantity: Double? = nil, staff: [UUID], price: Double, care: [String] = [], isPaid: Bool = false, isDone: Bool = false
        ) {
            var order = Order()
            let place = spots[spot]
            order.no = data.nextNo
            data.nextNo += 1
            order.customerName = customer
            order.phone = "1390000000\(data.nextNo % 10)"
            order.place = Place(text: place.text, room: place.room, latitude: place.latitude, longitude: place.longitude)
            order.use(data.services[service])
            order.start = hour.addingTimeInterval(offset * 3600)
            order.hours = hours
            order.quantity = quantity
            order.staffIDs = staff
            order.price = price
            order.care = care
            order.isPaid = isPaid
            order.payMethod = isPaid ? "微信" : ""
            order.state = isDone ? .done : .open
            data.orders.append(order)
        }
        add(0, "周老师", 0, from: -4, hours: 2, staff: [wang], price: 80, isPaid: true, isDone: true)
        add(1, "赵主任", 0, from: -1, hours: 3, staff: [li], price: 120)
        add(2, "孙经理", 1, from: -1, hours: 6, quantity: 160, staff: [chen, wang], price: 960)
        add(3, "钱女士", 0, from: 3, hours: 2, staff: [li], price: 80, care: ["有宝宝"])
        add(4, "吴老板", 1, from: 4, hours: 5, quantity: 120, staff: [], price: 720)
        add(2, "郑老师", 0, from: 23, hours: 3, staff: [li], price: 120)
        add(0, "冯阿姨", 0, from: 25, hours: 2, staff: [], price: 80, care: ["有老人"])

        // 已经开工的，当时肯定都通知过
        for index in data.orders.indices where data.orders[index].start < now {
            for id in data.orders[index].staffIDs {
                data.orders[index].told[id.uuidString] = data.orders[index].notice
            }
        }
        return data
    }
}
