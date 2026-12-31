import SwiftUI

/// 自动挑出来要处理的事。平时只露最急的一件，不占单子的地方
struct AttentionList: View {
    @Environment(AppModel.self) private var app
    @State private var showsAll = false

    var body: some View {
        let issues = app.issues
        let notes = app.familyNotes
        if !issues.isEmpty || !notes.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(verbatim: "要处理 \(issues.count + notes.count) 件")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(Theme.ink)
                        .contentTransition(.numericText())
                    Spacer()
                    if issues.count > 1 {
                        Button(showsAll ? "收起" : "都看看") {
                            withAnimation(Motion.paper) { showsAll.toggle() }
                        }
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.blue)
                        .frame(minHeight: 44)
                    }
                }
                ForEach(notes) { note in
                    row(
                        icon: note.kind == .cloud ? "icloud.slash" : "clock.badge.exclamationmark",
                        tint: Theme.redText,
                        text: note.text,
                        button: note.kind == .cloud ? "去看看" : nil
                    ) { app.ui.sheet = .family }
                }
                ForEach(showsAll ? issues : Array(issues.prefix(1))) { issue in
                    row(icon: issue.icon, tint: issue.tint, text: issue.text, button: issue.button) {
                        app.handle(issue)
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
                }
            }
            .animation(Motion.paper, value: issues)
            .padding(.bottom, 4)
        }
    }

    private func row(icon: String, tint: Color, text: String, button: String?, action: @escaping () -> Void) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(tint)
                .frame(width: 34)
            Text(verbatim: text)
                .font(.body.weight(.medium))
                .foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let button {
                Button(action: action) {
                    Text(verbatim: button)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 48)
                        .background(Theme.blueFill, in: .rect(cornerRadius: 14))
                }
                .buttonStyle(PressStyle())
                .fixedSize()
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 10)
        .padding(.vertical, 10)
        .background(Theme.slip, in: .rect(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(tint.opacity(0.45), lineWidth: 1.5)
        }
    }
}

private extension Issue {
    var icon: String {
        switch kind {
        case .overtime: return "checkmark.circle"
        case .clash: return "exclamationmark.triangle.fill"
        case .away: return "person.slash.fill"
        case .unassigned: return "person.fill.questionmark"
        case .travel: return "figure.walk.motion"
        case .retell, .tell: return "paperplane.fill"
        case .place: return "mappin.and.ellipse"
        case .unpaid: return "yensign.circle.fill"
        }
    }

    var tint: Color {
        switch kind {
        case .overtime, .clash, .away: return Theme.redText
        case .unassigned, .travel, .place: return Theme.yellowText
        case .retell, .tell, .unpaid: return Theme.blue
        }
    }

    var button: String {
        switch kind {
        case .overtime: return "做完了"
        case .clash, .travel: return "去看看"
        case .away: return "换人"
        case .unassigned: return "派人"
        case .retell, .tell: return "去发"
        case .place: return "看位置"
        case .unpaid: return "去账本"
        }
    }
}
