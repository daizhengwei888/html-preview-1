import SwiftUI

/// 派人：谁最合适排第一个，写明为什么。选好后下一步就是发微信
struct AssignSheet: View {
    let orderID: UUID
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var chosen: [UUID] = []
    @State private var isDone = false

    var body: some View {
        if let order = app.store.order(orderID) {
            VStack(spacing: 0) {
                SheetTitle(
                    title: isDone ? "派好了" : "派给谁？",
                    detail: "\(Fmt.dayName(order.start, now: app.ui.now)) \(Fmt.spokenClock(order.start))，\(order.place.text)"
                )
                if isDone { finished(order) } else { choices(order) }
            }
            .background(Theme.paper)
            .onAppear { chosen = order.staffIDs }
        }
    }

    private func choices(_ order: Order) -> some View {
        let people = app.store.candidates(for: order)
        return VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 12) {
                    if people.isEmpty {
                        Text("还没有录入员工。")
                            .font(.title3)
                            .foregroundStyle(Theme.soft)
                            .padding(.vertical, 40)
                        BigButton(title: "去录入员工", icon: "person.badge.plus") { app.ui.sheet = .people }
                    }
                    ForEach(people) { candidate in
                        row(candidate, isBest: candidate.id == people.first?.id && candidate.isFree)
                    }
                }
                .padding(20)
            }
            if !people.isEmpty {
                let isOff = chosen.isEmpty && order.staffIDs.isEmpty
                BigButton(title: isOff ? "先点一个人，点两个就是一起去" : buttonTitle, isOff: isOff) { assign(order) }
                    .padding(20)
                    .background(Theme.slip)
            }
        }
    }

    private func row(_ candidate: Candidate, isBest: Bool) -> some View {
        let isOn = chosen.contains(candidate.id)
        return Button {
            withAnimation(Motion.tap) {
                if isOn { chosen.removeAll { $0 == candidate.id } } else { chosen.append(candidate.id) }
            }
        } label: {
            HStack(spacing: 16) {
                StaffBadge(name: candidate.person.name, size: 52, fill: candidate.isFree ? Theme.blueFill : Theme.grayFill)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 10) {
                        Text(verbatim: candidate.person.name)
                            .font(.title3.weight(.bold))
                            .foregroundStyle(Theme.ink)
                        if isBest {
                            Text("最合适")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(Theme.onYellow)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 3)
                                .background(Theme.yellowFill, in: .capsule)
                        }
                    }
                    Text(verbatim: candidate.reason)
                        .font(.body)
                        .foregroundStyle(candidate.isFree ? Theme.soft : Theme.redText)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.largeTitle)
                    .foregroundStyle(isOn ? Theme.blue : Theme.line)
                    .contentTransition(.symbolEffect(.replace))
            }
            .padding(16)
            .background(Theme.slip, in: .rect(cornerRadius: 18))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(isOn ? Theme.blue : Theme.line, lineWidth: isOn ? 2.5 : 1)
            }
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var buttonTitle: String {
        let names = chosen.compactMap { app.store.staff($0)?.name }
        if names.isEmpty { return "先不派人" }
        return "派给" + names.joined(separator: "和")
    }

    private func assign(_ order: Order) {
        app.store.assign(order.id, to: chosen)
        if chosen.isEmpty {
            dismiss()
        } else {
            withAnimation(Motion.paper) { isDone = true }
        }
    }

    private func finished(_ order: Order) -> some View {
        VStack(spacing: 18) {
            Spacer()
            StampMark(text: "派好了", size: 46)
                .transition(.stamp)
            Text("还差一步：告诉他们")
                .font(.title2.weight(.semibold))
                .foregroundStyle(Theme.ink)
            VStack(spacing: 12) {
                ForEach(order.staffIDs, id: \.self) { id in
                    if let person = app.store.staff(id) {
                        TellRow(person: person, orders: [order])
                    }
                }
            }
            Spacer()
            BigButton(title: "好了", look: .soft) { dismiss() }
        }
        .padding(20)
    }
}

/// 弹出页顶上的标题，字大，右上角有“关掉”
struct SheetTitle: View {
    let title: String
    var detail = ""
    /// 填了东西还没保存。点“关掉”先问一声，往下划也关不掉
    var isDirty = false
    @Environment(\.dismiss) private var dismiss
    @State private var asksToLeave = false

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: title)
                    .font(.title.weight(.bold))
                    .foregroundStyle(Theme.ink)
                if !detail.isEmpty {
                    Text(verbatim: detail)
                        .font(.body)
                        .foregroundStyle(Theme.soft)
                }
            }
            Spacer(minLength: 12)
            Button { if isDirty { asksToLeave = true } else { dismiss() } } label: {
                Text("关掉")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.blue)
                    .padding(.horizontal, 18)
                    .frame(minHeight: 48)
                    .background(Theme.press, in: .capsule)
            }
            .buttonStyle(PressStyle())
        }
        .padding(.horizontal, 22)
        .padding(.top, 22)
        .padding(.bottom, 14)
        .interactiveDismissDisabled(isDirty)
        .alert("刚填的还没保存", isPresented: $asksToLeave) {
            Button("接着填", role: .cancel) { }
            Button("不要了", role: .destructive) { dismiss() }
        }
    }
}
