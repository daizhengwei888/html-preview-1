import SwiftUI
import UIKit

/// 全 App 的动画都从这里拿，快慢和弹性才一致。
/// 系统里开了“减弱动态效果”时，位移和弹跳都换成很短的淡入。
@MainActor
enum Motion {
    static var isReduced: Bool { UIAccessibility.isReduceMotionEnabled }

    /// 按下、勾选这类小动作
    static var tap: Animation { isReduced ? .easeOut(duration: 0.12) : .spring(response: 0.28, dampingFraction: 0.82) }
    /// 单子展开、滑入
    static var paper: Animation { isReduced ? .easeOut(duration: 0.2) : .spring(response: 0.46, dampingFraction: 0.8) }
    /// 盖章：快、有一点回弹
    static var stamp: Animation { isReduced ? .easeOut(duration: 0.2) : .spring(response: 0.3, dampingFraction: 0.52) }
    /// 图钉落下
    static var drop: Animation { isReduced ? .easeOut(duration: 0.2) : .spring(response: 0.5, dampingFraction: 0.6) }
    /// 地图飞过去
    static var fly: Animation { isReduced ? .easeOut(duration: 0.25) : .smooth(duration: 0.95) }
}

/// 新单从左边滑进来，像把一张纸放到桌上
private struct PaperIn: ViewModifier {
    let isAway: Bool

    func body(content: Content) -> some View {
        content
            .opacity(isAway ? 0 : 1)
            .offset(x: isAway && !Motion.isReduced ? -70 : 0)
            .rotationEffect(.degrees(isAway && !Motion.isReduced ? -4 : 0), anchor: .bottomLeading)
    }
}

/// 印章从高处落下
private struct StampIn: ViewModifier {
    let isAway: Bool

    func body(content: Content) -> some View {
        content
            .opacity(isAway ? 0 : 1)
            .scaleEffect(isAway && !Motion.isReduced ? 2.1 : 1)
            .rotationEffect(.degrees(isAway && !Motion.isReduced ? 10 : 0))
    }
}

extension AnyTransition {
    @MainActor static var paper: AnyTransition {
        .asymmetric(
            insertion: .modifier(active: PaperIn(isAway: true), identity: PaperIn(isAway: false)),
            removal: .opacity.combined(with: .scale(scale: 0.96))
        )
    }

    /// 同一个地方换一段内容：旧的很快淡掉，新的再出来，两段字不会叠在一起
    @MainActor static var swap: AnyTransition {
        .asymmetric(
            insertion: .opacity.animation(.easeOut(duration: 0.22).delay(0.1)),
            removal: .opacity.animation(.easeOut(duration: 0.1))
        )
    }

    @MainActor static var stamp: AnyTransition {
        .modifier(active: StampIn(isAway: true), identity: StampIn(isAway: false))
    }
}

/// 所有按钮按下去都会轻轻陷一下，手指一碰就有反应
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !Motion.isReduced ? 0.965 : 1)
            .opacity(configuration.isPressed ? 0.86 : 1)
            .animation(Motion.tap, value: configuration.isPressed)
    }
}

/// 大按钮：至少 56 高，字写清楚按了会怎样
struct BigButton: View {
    enum Look { case main, soft, yellow, danger }

    let title: String
    var icon: String?
    var look = Look.main
    /// 占满一整行
    var fills = true
    /// 还不能按。变成灰底灰字，字照样看得清，写明还差什么
    var isOff = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let icon { Image(systemName: icon) }
                Text(verbatim: title).lineLimit(2).multilineTextAlignment(.center)
            }
            .font(.body.weight(.semibold))
            .foregroundStyle(ink)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .frame(maxWidth: fills ? .infinity : nil, minHeight: 56)
            .background(paint, in: .rect(cornerRadius: 16))
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .disabled(isOff)
        .animation(Motion.tap, value: isOff)
    }

    private var paint: Color {
        if isOff { return Theme.press }
        switch look {
        case .main: return Theme.blueFill
        case .soft: return Theme.press
        case .yellow: return Theme.yellowFill
        case .danger: return Theme.redFill
        }
    }

    private var ink: Color {
        if isOff { return Theme.soft }
        switch look {
        case .main, .danger: return .white
        case .soft: return Theme.blue
        case .yellow: return Theme.onYellow
        }
    }
}

/// 图标下面一定有字，不用猜
struct LabeledIcon: View {
    let icon: String
    let title: String
    var badge = 0

    var body: some View {
        VStack(spacing: 5) {
            Image(systemName: icon)
                .font(.title2.weight(.medium))
                .frame(height: 28)
                .overlay(alignment: .topTrailing) {
                    if badge > 0 {
                        Text(verbatim: "\(badge)")
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .frame(minWidth: 22, minHeight: 22)
                            .background(Theme.redFill, in: .capsule)
                            .offset(x: 14, y: -8)
                    }
                }
            Text(verbatim: title)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
        }
        .foregroundStyle(Theme.ink)
        .frame(minWidth: 72, minHeight: 66)
        .contentShape(.rect)
    }
}

/// 员工的圆形姓氏章
struct StaffBadge: View {
    let name: String
    var size: CGFloat = 34
    var fill: Color = Theme.blueFill

    var body: some View {
        Text(verbatim: String(name.prefix(1)))
            .font(.system(size: size * 0.52, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(fill, in: .circle)
            .accessibilityHidden(true)
    }
}

/// 红色印章
struct StampMark: View {
    let text: String
    var size: CGFloat = 22

    var body: some View {
        Text(verbatim: text)
            .font(.system(size: size, weight: .heavy))
            .tracking(2)
            .foregroundStyle(Theme.redText)
            .padding(.horizontal, size * 0.45)
            .padding(.vertical, size * 0.18)
            .overlay {
                RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
                    .stroke(Theme.redText, lineWidth: max(2, size * 0.12))
            }
            .rotationEffect(.degrees(-9))
            .opacity(0.88)
            .accessibilityHidden(true)
    }
}

/// 可以多选的小标签
struct ChipToggle: View {
    let title: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if isOn { Image(systemName: "checkmark").font(.footnote.weight(.bold)) }
                Text(verbatim: title)
            }
            .font(.body.weight(isOn ? .semibold : .regular))
            .foregroundStyle(isOn ? Color.white : Theme.ink)
            .padding(.horizontal, 16)
            .frame(minHeight: 48)
            .background(isOn ? Theme.blueFill : Theme.press, in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// 自动换行的排列，放标签用
struct WrapLayout: Layout {
    var spacing: CGFloat = 10

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews, width: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let spots = arrange(subviews, width: bounds.width).spots
        for (view, spot) in zip(subviews, spots) {
            view.place(at: CGPoint(x: bounds.minX + spot.x, y: bounds.minY + spot.y), proposal: .unspecified)
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (size: CGSize, spots: [CGPoint]) {
        var spots: [CGPoint] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var row: CGFloat = 0
        var widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += row + spacing
                row = 0
            }
            spots.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            row = max(row, size.height)
            widest = max(widest, x - spacing)
        }
        return (CGSize(width: widest, height: y + row), spots)
    }
}
