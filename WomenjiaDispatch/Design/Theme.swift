import SwiftUI
import UIKit

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

/// 黄色来自“我们家”的招牌，蓝色来自小程序。黄色只用在一件事上：还没派人。
/// 所有文字和底色的对比度都在 5 以上，老花眼也看得清。
enum Theme {
    static let paper = Color(light: 0xF4F7FB, dark: 0x10161D)
    static let slip = Color(light: 0xFFFFFF, dark: 0x1B242E)
    static let ink = Color(light: 0x14243A, dark: 0xEEF3F8)
    static let soft = Color(light: 0x47586A, dark: 0xB4C3D1)
    static let line = Color(light: 0xCBD7E3, dark: 0x3A4856)
    static let press = Color(light: 0xE6EDF6, dark: 0x2A3744)

    /// 可以点的文字
    static let blue = Color(light: 0x2457AD, dark: 0x93B9F5)
    /// 实心按钮的底，上面放白字
    static let blueFill = Color(light: 0x2457AD, dark: 0x3268C4)
    static let yellowFill = Color(light: 0xFFC93C, dark: 0xFFCF4D)
    static let greenFill = Color(light: 0x177A54, dark: 0x1D805B)
    static let redFill = Color(light: 0xB93A26, dark: 0xC94A33)
    static let grayFill = Color(light: 0x5F6E7C, dark: 0x5A6978)

    static let yellowText = Color(light: 0x7A5700, dark: 0xFFD769)
    static let greenText = Color(light: 0x177A54, dark: 0x66CFA3)
    static let redText = Color(light: 0xB93A26, dark: 0xF59380)

    /// 黄底上的字，深浅模式都是墨色
    static let onYellow = Color(uiColor: UIColor(hex: 0x14243A))
}

extension Stage {
    /// 票根和地图图钉的底色
    var fill: Color {
        switch self {
        case .waiting: return Theme.yellowFill
        case .assigned: return Theme.blueFill
        case .working: return Theme.greenFill
        case .overtime: return Theme.redFill
        case .done, .cancelled: return Theme.grayFill
        }
    }

    var onFill: Color { self == .waiting ? Theme.onYellow : .white }

    /// 放在白底上的状态文字
    var text: Color {
        switch self {
        case .waiting: return Theme.yellowText
        case .assigned: return Theme.blue
        case .working: return Theme.greenText
        case .overtime: return Theme.redText
        case .done, .cancelled: return Theme.soft
        }
    }
}

extension Font {
    /// 票根上的时间，用车票上常见的 DIN 数字。跟着字号设置一起变大
    static func ticket(_ size: CGFloat) -> Font {
        .custom("DINAlternate-Bold", size: size, relativeTo: .title2)
    }
}

/// 派单联的外形：左边票根，虚线两头各咬掉半个圆
struct TicketShape: Shape {
    var stub: CGFloat
    var radius: CGFloat = 16
    var notch: CGFloat = 6

    func path(in rect: CGRect) -> Path {
        let paper = Path(roundedRect: rect, cornerRadius: radius, style: .continuous)
        var holes = Path()
        let size = CGSize(width: notch * 2, height: notch * 2)
        let left = rect.minX + stub - notch
        holes.addEllipse(in: CGRect(origin: CGPoint(x: left, y: rect.minY - notch), size: size))
        holes.addEllipse(in: CGRect(origin: CGPoint(x: left, y: rect.maxY - notch), size: size))
        return paper.subtracting(holes)
    }
}

/// 票根和正文之间的虚线
struct Perforation: Shape {
    var x: CGFloat
    var inset: CGFloat = 9

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + x, y: rect.minY + inset))
        path.addLine(to: CGPoint(x: rect.minX + x, y: rect.maxY - inset))
        return path
    }
}

/// 横着滑的一排：哪边还有东西，哪边就淡出去，看得出能接着滑
private struct FadesWhenMore: ViewModifier {
    @State private var more = [false, false]

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: [Bool].self) { geo in
                let left = geo.contentOffset.x
                return [left > 4, left + geo.containerSize.width < geo.contentSize.width - 4]
            } action: { _, now in
                withAnimation(Motion.tap) { more = now }
            }
            .mask {
                HStack(spacing: 0) {
                    edge(isFaded: more[0], from: .leading, to: .trailing)
                    Color.black
                    edge(isFaded: more[1], from: .trailing, to: .leading)
                }
            }
    }

    private func edge(isFaded: Bool, from: UnitPoint, to: UnitPoint) -> some View {
        LinearGradient(colors: [.black.opacity(isFaded ? 0 : 1), .black], startPoint: from, endPoint: to)
            .frame(width: 56)
    }
}

extension View {
    func fadesWhenMore() -> some View { modifier(FadesWhenMore()) }

    /// 浮在地图上的玻璃面板。全 App 只在这里用到玻璃效果
    func floatingPanel(_ radius: CGFloat = 22) -> some View {
        // 掺一点白，压在花花绿绿的地图上字也清楚
        glassEffect(.regular.tint(Theme.slip.opacity(0.62)), in: .rect(cornerRadius: radius))
    }

    /// 浮在地图上、要长时间看清文字的卡片
    func solidPanel(_ radius: CGFloat = 22) -> some View {
        // 影子只给底板，里面的按钮不带影子
        background {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(Theme.slip)
                .stroke(Theme.line, lineWidth: 1)
                .shadow(color: Color(uiColor: UIColor(hex: 0x14243A)).opacity(0.18), radius: 16, y: 6)
        }
    }
}
