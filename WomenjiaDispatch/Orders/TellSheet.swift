import SwiftUI

/// 发派单：一个员工一行，点一下复制好，去微信粘贴
struct TellSheet: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let day = app.ui.day
        let orders = app.store.orders(on: day).filter { $0.state == .open && !$0.staffIDs.isEmpty }
        VStack(spacing: 0) {
            SheetTitle(title: "发派单", detail: "\(Fmt.dayName(day, now: app.ui.now))，一个人一条，点了去微信粘贴")
            ScrollView {
                VStack(spacing: 14) {
                    ForEach(app.store.activeStaff) { person in
                        let own = orders.filter { $0.staffIDs.contains(person.id) }
                        if !own.isEmpty { TellRow(person: person, orders: own) }
                    }
                    if orders.isEmpty {
                        Text("这天还没有派好的单。")
                            .font(.title3)
                            .foregroundStyle(Theme.soft)
                            .padding(.vertical, 60)
                    }
                }
                .padding(20)
            }
        }
        .background(Theme.paper)
    }
}

struct TellRow: View {
    let person: Staff
    let orders: [Order]
    @Environment(AppModel.self) private var app
    @State private var isCopied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                StaffBadge(name: person.name, size: 48, fill: isTold ? Theme.greenFill : Theme.blueFill)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: "\(person.name)，\(orders.count) 单")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(Theme.ink)
                    Text(verbatim: status)
                        .font(.body)
                        .foregroundStyle(isTold ? Theme.greenText : Theme.yellowText)
                }
                Spacer(minLength: 0)
            }
            if isCopied {
                Text(verbatim: "复制好了。打开微信，找到\(person.name)，在打字的地方长按，点“粘贴”。")
                    .font(.body)
                    .foregroundStyle(Theme.ink)
                    .transition(.opacity)
                BigButton(title: "打开微信", icon: "arrow.up.forward.app") { app.openWeChat() }
                    .transition(.opacity)
            } else {
                BigButton(title: isTold ? "再复制一遍" : "复制给\(person.name)", icon: "doc.on.doc", look: isTold ? .soft : .main) {
                    app.copyForStaff(person, orders)
                    withAnimation(Motion.paper) { isCopied = true }
                }
            }
        }
        .padding(18)
        .background(Theme.slip, in: .rect(cornerRadius: 20))
        .animation(Motion.paper, value: isTold)
    }

    private var isTold: Bool { orders.allSatisfy { $0.hasTold(person.id) } }

    private var status: String {
        let id = person.id
        if isTold { return "已经告诉过了" }
        if orders.contains(where: { $0.wasToldBefore(id) && !$0.hasTold(id) }) { return "改过了，要重新发" }
        return orders.contains(where: { $0.hasTold(id) }) ? "又多了新的单，还没告诉" : "还没告诉"
    }
}
