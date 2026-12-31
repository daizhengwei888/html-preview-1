import MapKit
import SwiftUI

/// 右边整块：地图铺满，上面浮着员工、地图范围、常用功能和说话的大按钮
struct MapStage: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ZStack {
            MapPane()
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 12) {
                StaffStrip()
                HStack(alignment: .top) {
                    if !isBusy {
                        MapLadder()
                            .transition(.move(edge: .leading).combined(with: .opacity))
                        Spacer(minLength: 12)
                        ToolColumn()
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .ignoresSafeArea(.keyboard)

            VStack {
                Spacer(minLength: 0)
                if app.ui.pickingOrderID == nil {
                    VoiceDock()
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .padding(14)
        }
        .animation(Motion.paper, value: isBusy)
    }

    /// 打字、点位置、有事要老板点头时，两边的按钮先让开
    private var isBusy: Bool {
        app.ui.isTyping || app.ui.pickingOrderID != nil || !app.agent.pending.isEmpty
    }
}

/// 员工现在在哪：按派单时间推算。点谁就只看谁的单，地图上连出他今天跑的路线
private struct StaffStrip: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let people = app.store.activeStaff
        if !people.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(people) { person in StaffChip(person: person) }
                }
                .padding(8)
            }
            .scrollIndicators(.hidden)
            .fadesWhenMore()
            .clipShape(.rect(cornerRadius: 36))
            .floatingPanel(36)
        }
    }
}

private struct StaffChip: View {
    let person: Staff
    @Environment(AppModel.self) private var app

    var body: some View {
        let now = app.ui.now
        let current = app.store.currentOrder(of: person.id, at: now)
        let next = app.store.nextOrder(of: person.id, after: now)
        let isFocused = app.ui.focusStaffID == person.id
        let isOff = person.isOff(on: now)
        let badge: Color = current != nil ? Theme.greenFill : (isOff ? Theme.grayFill : Theme.blueFill)
        let detail: Color = current != nil ? Theme.greenText : Theme.soft
        Button { app.focus(isFocused ? nil : person.id) } label: {
            HStack(spacing: 10) {
                StaffBadge(name: person.name, size: 42, fill: badge)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: person.name)
                        .font(.body.weight(.bold))
                        .foregroundStyle(isFocused ? Color.white : Theme.ink)
                    Text(verbatim: whereabouts(isOff: isOff, current: current, next: next))
                        .font(.subheadline)
                        .foregroundStyle(isFocused ? Color.white : detail)
                }
                .lineLimit(1)
            }
            .padding(.leading, 8)
            .padding(.trailing, 18)
            .padding(.vertical, 6)
            .frame(minHeight: 60)
            .background(isFocused ? Theme.blueFill : Theme.slip.opacity(0.75), in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(PressStyle())
        .animation(Motion.tap, value: isFocused)
        .accessibilityAddTraits(isFocused ? .isSelected : [])
    }

    private func whereabouts(isOff: Bool, current: Order?, next: Order?) -> String {
        if let current { return "在\(current.place.text)，到 \(Fmt.clock(current.end))" }
        if isOff { return "今天请假" }
        if let next { return "空着，\(Fmt.clock(next.start)) 有下一单" }
        return "空着"
    }
}

/// 地图的梯子：小区、市区、婺城区、金华市，一级一级往外看。现在在哪一级就亮哪一级
private struct MapLadder: View {
    @Environment(AppModel.self) private var app
    @Namespace private var glide

    var body: some View {
        VStack(spacing: 0) {
            zoom("plus", "放大", 0.45)
            ForEach(MapStop.allCases) { stop in
                Button { app.goTo(stop) } label: {
                    Text(verbatim: stop.rawValue)
                        .font(.body.weight(app.ui.mapStop == stop ? .bold : .medium))
                        .foregroundStyle(app.ui.mapStop == stop ? Color.white : Theme.ink)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background {
                            if app.ui.mapStop == stop {
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(Theme.blueFill)
                                    .matchedGeometryEffect(id: "stop", in: glide)
                            }
                        }
                        .contentShape(.rect)
                }
                .buttonStyle(PressStyle())
            }
            zoom("minus", "缩小", 2.2)
            Rectangle().fill(Theme.line).frame(height: 1).padding(.vertical, 5)
            Button { app.showDayOnMap() } label: {
                Text("看全部单")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.blue)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .contentShape(.rect)
            }
            .buttonStyle(PressStyle())
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .padding(6)
        .frame(width: 108)
        .floatingPanel(20)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func zoom(_ icon: String, _ title: String, _ factor: Double) -> some View {
        Button { app.ui.zoom(by: factor) } label: {
            Image(systemName: icon)
                .font(.title2.weight(.bold))
                .foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity, minHeight: 50)
                .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(Text(verbatim: title))
    }
}

/// 常用功能，图标下面都写着字
private struct ToolColumn: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var ui = app.ui
        VStack(spacing: 2) {
            Button { app.undo() } label: { LabeledIcon(icon: "arrow.uturn.backward", title: "撤销") }
                .disabled(!app.store.canUndo)
                .opacity(app.store.canUndo ? 1 : 0.4)
            Button { app.ui.sheet = .ledger } label: { LabeledIcon(icon: "yensign.circle", title: "账本") }
            Button { app.ui.sheet = .people } label: { LabeledIcon(icon: "person.2", title: "人员") }
            Menu {
                Picker("地图样子", selection: $ui.look) {
                    ForEach(MapLook.allCases) { look in
                        Text(verbatim: look.rawValue).tag(look)
                    }
                }
                Toggle("显示堵不堵车", isOn: $ui.showsTraffic)
            } label: {
                LabeledIcon(icon: "map", title: "地图")
            }
            Button { app.ui.sheet = .settings } label: { LabeledIcon(icon: "gearshape", title: "设置") }
        }
        .buttonStyle(PressStyle())
        .padding(6)
        .floatingPanel(20)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}
