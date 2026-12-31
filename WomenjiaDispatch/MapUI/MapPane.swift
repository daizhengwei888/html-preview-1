import MapKit
import SwiftUI

/// 同一栋楼的几张单合成一个图钉
struct Pin: Identifiable {
    let id: String
    let coordinate: CLLocationCoordinate2D
    var orders: [Order]
}

struct MapPane: View {
    @Environment(AppModel.self) private var app
    private static let covered = EdgeInsets(top: 110, leading: 130, bottom: 188, trailing: 100)

    var body: some View {
        @Bindable var ui = app.ui
        MapReader { proxy in
            GeometryReader { geo in
                // 只留拖动和缩放。旋转和倾斜关掉，免得地图转歪了找不着北
                Map(position: $ui.camera, bounds: Area.limits, interactionModes: [.pan, .zoom]) {
                    if route.count > 1 {
                        MapPolyline(coordinates: route)
                            .stroke(Theme.blueFill, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round, dash: [2, 11]))
                    }
                    ForEach(pins) { pin in
                        Annotation("", coordinate: pin.coordinate, anchor: .bottom) {
                            PinView(
                                pin: pin,
                                stop: app.ui.mapStop,
                                now: app.ui.now,
                                isSelected: pin.orders.contains { $0.id == app.ui.selectedOrderID },
                                step: step(of: pin),
                                names: names(in: pin),
                                action: { tap(pin) }
                            )
                        }
                    }
                    if let spot = app.ui.spotlight {
                        Marker(spot.name, systemImage: "magnifyingglass", coordinate: spot.coordinate)
                            .tint(Theme.redFill)
                    }
                }
                .mapStyle(style)
                .mapControls { }
                // 上下左右都浮着东西，让地图把要看的地方摆在露出来的那一块中间
                .safeAreaPadding(app.ui.pickingOrderID == nil ? Self.covered : EdgeInsets())
                .onMapCameraChange(frequency: .onEnd) { context in
                    app.ui.visible = context.region
                    let stop = MapStop(span: context.region.span.latitudeDelta)
                    if app.ui.mapStop != stop {
                        withAnimation(Motion.paper) { app.ui.mapStop = stop }
                    }
                }
                .overlay {
                    if app.ui.pickingOrderID != nil {
                        Crosshair()
                            .allowsHitTesting(false)
                            .transition(.scale(scale: 1.6).combined(with: .opacity))
                    }
                }
                .overlay(alignment: .center) {
                    if app.ui.pickingOrderID != nil {
                        PickBar(
                            confirm: {
                                let middle = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
                                app.finishPicking(at: proxy.convert(middle, from: .local))
                            },
                            cancel: { withAnimation(Motion.paper) { app.ui.pickingOrderID = nil } }
                        )
                        .offset(y: 150)
                        .transition(.opacity)
                    }
                }
            }
        }
    }

    private var style: MapStyle {
        switch app.ui.look {
        case .plain:
            // 地图颜色放淡，图钉才跳得出来
            return .standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .all, showsTraffic: app.ui.showsTraffic)
        case .satellite:
            return .hybrid(elevation: .flat, pointsOfInterest: .all, showsTraffic: app.ui.showsTraffic)
        }
    }

    private var pins: [Pin] {
        var result: [Pin] = []
        for order in app.shownOrders where order.state != .cancelled {
            guard let point = order.place.coordinate else { continue }
            let key = String(format: "%.4f,%.4f", point.latitude, point.longitude)
            if let index = result.firstIndex(where: { $0.id == key }) {
                result[index].orders.append(order)
            } else {
                result.append(Pin(id: key, coordinate: point, orders: [order]))
            }
        }
        return result
    }

    /// 只看一个人时，把他今天跑的几个地方按先后连起来
    private var route: [CLLocationCoordinate2D] {
        guard app.ui.focusStaffID != nil else { return [] }
        return app.shownOrders.filter { $0.state != .cancelled }.compactMap(\.place.coordinate)
    }

    /// 路线上的第几站
    private func step(of pin: Pin) -> Int? {
        guard app.ui.focusStaffID != nil else { return nil }
        let stops = app.shownOrders.filter { $0.state != .cancelled && $0.place.coordinate != nil }
        return stops.firstIndex { order in pin.orders.contains { $0.id == order.id } }.map { $0 + 1 }
    }

    private func names(in pin: Pin) -> [UUID: [String]] {
        var names: [UUID: [String]] = [:]
        for order in pin.orders { names[order.id] = app.store.staffNames(of: order) }
        return names
    }

    /// 一个图钉有几张单时，每点一下换下一张
    private func tap(_ pin: Pin) {
        let index = pin.orders.firstIndex { $0.id == app.ui.selectedOrderID }
        let next = index.map { ($0 + 1) % pin.orders.count } ?? 0
        withAnimation(Motion.paper) { app.ui.selectedOrderID = pin.orders[next].id }
    }
}

/// 图钉就是左边那张票根的缩小版，同样的颜色、同样的时间，一眼能对上。
struct PinView: View {
    let pin: Pin
    let stop: MapStop
    let now: Date
    let isSelected: Bool
    let step: Int?
    let names: [UUID: [String]]
    let action: () -> Void

    @State private var hasLanded = false
    private let stub: CGFloat = 64

    var body: some View {
        Button(action: action) {
            VStack(spacing: 0) {
                switch stop {
                case .city: dot
                case .block, .downtown, .district: ticket
                }
                PinTail()
                    .fill(stage.fill)
                    .frame(width: 14, height: 8)
            }
            .scaleEffect(isSelected ? 1.16 : 1, anchor: .bottom)
            .animation(Motion.drop, value: isSelected)
        }
        .buttonStyle(PressStyle())
        // 新图钉从上面落下来
        .offset(y: hasLanded || Motion.isReduced ? 0 : -46)
        .opacity(hasLanded ? 1 : 0)
        .onAppear { withAnimation(Motion.drop) { hasLanded = true } }
        .dynamicTypeSize(.large)
        .accessibilityLabel(Text(verbatim: spoken))
    }

    /// 几张单合在一起时，显示最要紧的那张；选中了就显示选中的
    private var front: Order {
        let urgency: [Stage] = [.overtime, .waiting, .working, .assigned, .done, .cancelled]
        return pin.orders.min { a, b in
            let first = urgency.firstIndex(of: a.stage(at: now)) ?? 9
            let second = urgency.firstIndex(of: b.stage(at: now)) ?? 9
            return first < second
        } ?? pin.orders[0]
    }

    private var stage: Stage { front.stage(at: now) }
    private var staff: [String] { names[front.id] ?? [] }

    private var spoken: String {
        let who = staff.isEmpty ? "还没派人" : staff.joined(separator: "、")
        return "\(Fmt.spokenClock(front.start)) \(front.place.text) \(stage.rawValue) \(who)"
    }

    private var dot: some View {
        Text(verbatim: staff.first.map { String($0.prefix(1)) } ?? "派")
            .font(.system(size: 18, weight: .bold))
            .foregroundStyle(stage.onFill)
            .frame(width: 40, height: 40)
            .background(stage.fill, in: .circle)
            .overlay { Circle().stroke(.white, lineWidth: 2.5) }
            .overlay(alignment: .topTrailing) { badge }
    }

    private var ticket: some View {
        HStack(spacing: 0) {
            Text(verbatim: Fmt.clock(front.start))
                .font(.custom("DINAlternate-Bold", fixedSize: 21))
                .foregroundStyle(stage.onFill)
                .frame(width: stub)
                .frame(maxHeight: .infinity)
                .background(stage.fill)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: staff.isEmpty ? "没派人" : staff.joined(separator: "、"))
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(staff.isEmpty ? Theme.yellowText : Theme.ink)
                if stop == .block {
                    Text(verbatim: front.place.full)
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.soft)
                }
            }
            .lineLimit(1)
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
        }
        .fixedSize()
        .background(Theme.slip)
        .clipShape(TicketShape(stub: stub, radius: 11, notch: 4))
        .overlay {
            TicketShape(stub: stub, radius: 11, notch: 4)
                .stroke(isSelected ? Theme.ink : stage.fill, lineWidth: isSelected ? 2.5 : 1.5)
        }
        .overlay(alignment: .topTrailing) { badge }
        .animation(Motion.paper, value: stage)
    }

    /// 看路线时写第几站，平时写这里有几张单
    @ViewBuilder
    private var badge: some View {
        if let number = step ?? (pin.orders.count > 1 ? pin.orders.count : nil) {
            Text(verbatim: step == nil ? "\(number)单" : "\(number)")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 7)
                .frame(minWidth: 24, minHeight: 24)
                .background(Theme.redFill, in: .capsule)
                .offset(x: 10, y: -11)
        }
    }
}

struct PinTail: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// 改位置时，地图正中间的准星
private struct Crosshair: View {
    var body: some View {
        ZStack {
            Circle().stroke(.white, lineWidth: 7).frame(width: 58, height: 58)
            Circle().stroke(Theme.redFill, lineWidth: 3.5).frame(width: 58, height: 58)
            Rectangle().fill(Theme.redFill).frame(width: 3, height: 82)
            Rectangle().fill(Theme.redFill).frame(width: 82, height: 3)
        }
    }
}

private struct PickBar: View {
    let confirm: () -> Void
    let cancel: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Text("用手指拖地图，让红圈对准那栋楼")
                .font(.title3.weight(.semibold))
                .foregroundStyle(Theme.ink)
            HStack(spacing: 12) {
                BigButton(title: "不改了", look: .soft, action: cancel)
                BigButton(title: "就在这里", action: confirm)
            }
        }
        .frame(maxWidth: 420)
        .padding(18)
        .solidPanel()
    }
}
