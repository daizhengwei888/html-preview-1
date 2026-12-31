import SwiftUI

/// 一张派单联。合着时是一张票，点一下原地展开，要用的按钮都在里面
struct SlipView: View {
    let order: Order
    let isOpen: Bool
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .title2) private var stub: CGFloat = 82

    var body: some View {
        let stage = order.stage(at: app.ui.now)
        VStack(spacing: 0) {
            Button { app.toggle(order) } label: { face(stage) }
                .buttonStyle(PressStyle())
                .accessibilityHint(isOpen ? "收起" : "展开")
            if isOpen {
                SlipDetails(order: order, stage: stage)
                    .transition(.opacity)
            }
        }
        .background(Theme.slip)
        .clipShape(SlipShape(stub: stub, foot: isOpen ? 0 : 6))
        .overlay {
            SlipShape(stub: stub, foot: isOpen ? 0 : 6)
                .stroke(isOpen ? Theme.blue : Theme.line, lineWidth: isOpen ? 2.5 : 1.2)
        }
        // 上面的单子收起来时，这张连同里面的字一起往上走
        .geometryGroup()
        .animation(Motion.paper, value: stage)
    }

    private func face(_ stage: Stage) -> some View {
        HStack(spacing: 0) {
            VStack(spacing: 4) {
                Text(verbatim: Fmt.clock(order.start))
                    .font(.ticket(27))
                    .contentTransition(.numericText())
                Text(verbatim: order.amountText)
                    .font(.subheadline.weight(.medium))
                    .contentTransition(.numericText())
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(stage.onFill)
            .padding(.horizontal, 4)
            .frame(width: stub)
            .frame(maxHeight: .infinity)
            .background(stage.fill)

            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: order.place.text.isEmpty ? "还没填地址" : order.place.text)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(isOpen ? 3 : 1)
                    .multilineTextAlignment(.leading)
                Text(verbatim: subtitle)
                    .font(.body)
                    .foregroundStyle(Theme.soft)
                    .lineLimit(1)
                staffLine(stage)
            }
            .padding(.leading, 16)
            .padding(.trailing, 14)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .bottomTrailing) {
                if stage == .done {
                    StampMark(text: "做完了")
                        .padding(12)
                        .transition(.stamp)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .overlay {
            Perforation(x: stub)
                .stroke(Theme.slip, style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [2, 6]))
        }
        .contentShape(.rect)
    }

    private var subtitle: String {
        [order.customerName, order.serviceName].filter { !$0.isEmpty }.joined(separator: "，")
            + (order.planID == nil ? "" : "，固定")
    }

    private func staffLine(_ stage: Stage) -> some View {
        let people = order.staffIDs.compactMap { app.store.staff($0) }
        return HStack(spacing: 8) {
            if people.isEmpty {
                Text("还没派人")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.yellowText)
            } else {
                // 字调到特大时，两个人的圆章就不画了，地方让给名字
                if people.count == 1 || !typeSize.isAccessibilitySize {
                    ForEach(people) { person in
                        StaffBadge(name: person.name, size: 28, fill: stage.fill)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                Text(verbatim: people.map(\.name).joined(separator: "、"))
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            Spacer(minLength: 0)
            if stage != .waiting, stage != .done {
                Text(verbatim: stage.rawValue)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(stage.text)
            }
        }
        .animation(Motion.paper, value: order.staffIDs)
    }
}

/// 票的外形。展开时，下面那两个缺口慢慢收平
private struct SlipShape: Shape {
    var stub: CGFloat
    var foot: CGFloat

    var animatableData: CGFloat {
        get { foot }
        set { foot = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let paper = Path(roundedRect: rect, cornerRadius: 18, style: .continuous)
        var holes = Path()
        holes.addEllipse(in: CGRect(x: rect.minX + stub - 6, y: rect.minY - 6, width: 12, height: 12))
        if foot > 0.1 {
            holes.addEllipse(in: CGRect(x: rect.minX + stub - foot, y: rect.maxY - foot, width: foot * 2, height: foot * 2))
        }
        return paper.subtracting(holes)
    }
}

/// 展开后的内容：该做的下一步是最大的按钮
private struct SlipDetails: View {
    let order: Order
    let stage: Stage
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Line()
                .stroke(Theme.line, style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [2, 6]))
                .frame(height: 2)
            if order.place.coordinate == nil || order.place.needsCheck { placeCheck }
            facts
            mainStep
            HStack(spacing: 10) {
                if order.state == .open {
                    BigButton(title: "改时间", look: .soft) { app.ui.sheet = .changeTime(order.id) }
                    if !order.staffIDs.isEmpty {
                        BigButton(title: "换人", look: .soft) { app.ui.sheet = .assign(order.id) }
                    }
                }
                Menu {
                    OrderMenu(order: order, app: app)
                } label: {
                    Text("更多")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.blue)
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .background(Theme.press, in: .rect(cornerRadius: 16))
                        .contentShape(.rect)
                }
                .buttonStyle(PressStyle())
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
    }

    // MARK: 位置

    /// 自动搜出来的位置要人看一眼，不然员工可能跑错地方
    private var placeCheck: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: order.place.coordinate == nil
                ? "地图上没找到这个地方，你在地图上点一下。"
                : "地图上这个位置对吗？")
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.ink)
            HStack(spacing: 10) {
                if order.place.coordinate != nil {
                    BigButton(title: "对") { app.confirmPlace(order) }
                }
                BigButton(title: order.place.coordinate == nil ? "去点位置" : "不对，我来点", look: .soft) {
                    app.startPicking(order)
                }
            }
        }
        .padding(14)
        .background(Theme.yellowFill.opacity(0.28), in: .rect(cornerRadius: 16))
    }

    // MARK: 内容

    private var facts: some View {
        VStack(alignment: .leading, spacing: 10) {
            fact("时间", Fmt.spokenClock(order.start) + "到" + Fmt.spokenClock(order.end))
            if !order.place.room.isEmpty { fact("门牌", order.place.room) }
            if !order.phone.isEmpty { phoneRow }
            if !order.care.isEmpty { fact("注意", StaffText.careNote(order.care)) }
            if !order.note.isEmpty { fact("备注", order.note) }
            if order.price != nil { fact("金额", money) }
            ForEach(order.staffIDs, id: \.self) { id in
                if order.state == .open, order.start > app.ui.now, let person = app.store.staff(id), !order.hasTold(id) {
                    fact("通知", order.wasToldBefore(id) ? "改过了，要重新告诉\(person.name)" : "还没告诉\(person.name)")
                }
            }
        }
    }

    private var money: String {
        let total = Fmt.number(order.price ?? 0) + " 元，"
        guard order.isPaid else { return total + "还没收" }
        return order.payMethod.isEmpty ? total + "已收" : total + order.payMethod + "已收"
    }

    private func fact(_ name: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text(verbatim: name).foregroundStyle(Theme.soft)
            Text(verbatim: value)
                .foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.body)
    }

    private var phoneRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text("电话").foregroundStyle(Theme.soft)
            Button {
                if let url = URL(string: "tel:" + order.phone.bare) { openURL(url) }
            } label: {
                Label { Text(verbatim: order.phone.spacedPhone) } icon: { Image(systemName: "phone.fill") }
                    .foregroundStyle(Theme.blue)
                    .frame(minHeight: 44)
            }
            .buttonStyle(PressStyle())
        }
        .font(.body.weight(.medium))
    }

    // MARK: 下一步

    @ViewBuilder
    private var mainStep: some View {
        switch stage {
        case .waiting:
            BigButton(title: "派人", icon: "person.badge.plus", look: .yellow) { app.ui.sheet = .assign(order.id) }
        case .assigned:
            if order.staffIDs.contains(where: { !order.hasTold($0) }) {
                BigButton(title: "发微信告诉\(names)", icon: "paperplane.fill") { app.tellFirst(order) }
            }
        case .working, .overtime:
            HStack(spacing: 10) {
                BigButton(title: "做完了", icon: "checkmark") { app.finish(order) }
                BigButton(title: "加 1 小时", icon: "plus", look: .soft) { app.extend(order) }
            }
        case .done:
            if !order.isPaid, (order.price ?? 0) > 0 {
                BigButton(title: "收到钱了", icon: "yensign") { app.ui.sheet = .pay(order.id) }
            }
        case .cancelled:
            BigButton(title: "恢复这张单", look: .soft) { app.restore(order) }
        }
    }

    private var names: String {
        order.staffIDs.filter { !order.hasTold($0) }.prefix(1).compactMap { app.store.staff($0)?.name }.joined()
    }
}

private struct Line: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return path
    }
}

/// “更多”里的操作
struct OrderMenu: View {
    let order: Order
    let app: AppModel

    var body: some View {
        Button("修改内容", systemImage: "pencil") { app.ui.sheet = .editOrder(order.id) }
        Menu("发给客户", systemImage: "message") {
            ForEach(CustomerText.allCases) { kind in
                Button(kind.rawValue) { app.copyForCustomer(kind, order) }
            }
        }
        if let plan = order.planID {
            Button("以后不用固定来了", systemImage: "calendar.badge.minus") { app.stopPlan(plan, after: order) }
        }
        if order.state == .open {
            if order.start > app.ui.now {
                Button("提前标成做完了", systemImage: "checkmark") { app.finish(order) }
            }
            Button("客户不来了，取消", systemImage: "xmark") { app.cancel(order) }
        } else if order.state == .done {
            Button("还没做完，改回去", systemImage: "arrow.uturn.backward") { app.restore(order) }
        }
        Button("删掉这张单", systemImage: "trash", role: .destructive) { app.trash(order) }
    }
}
