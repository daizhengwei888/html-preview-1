import SwiftUI

extension View {
    /// 要她拿主意时弹出来的大字框。系统自带的弹框字小，也不跟着 App 里的字号变，所以自己画一个。
    /// - Parameters:
    ///   - keep: 左边的按钮，按了什么都不动
    ///   - go: 右边的按钮，按了真的去做
    func bigAsk(
        _ title: String,
        detail: String = "",
        keep: String,
        go: String,
        isDanger: Bool = true,
        isShown: Binding<Bool>,
        action: @escaping () -> Void
    ) -> some View {
        modifier(BigAsk(title: title, detail: detail, keep: keep, go: go, isDanger: isDanger, isShown: isShown, action: action))
    }
}

private struct BigAsk: ViewModifier {
    let title: String
    let detail: String
    let keep: String
    let go: String
    let isDanger: Bool
    @Binding var isShown: Bool
    let action: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var isUp = false
    @State private var isAgreed = false

    func body(content: Content) -> some View {
        content
            .onChange(of: isShown) { _, now in
                // 整屏往上滑的系统动画关掉，让卡片自己弹出来
                var quiet = Transaction()
                quiet.disablesAnimations = true
                withTransaction(quiet) { isUp = now }
            }
            .fullScreenCover(isPresented: $isUp, onDismiss: finish) {
                AskCard(title: title, detail: detail, keep: keep, go: go, isDanger: isDanger) { agreed in
                    isAgreed = agreed
                    isShown = false
                }
                .dynamicTypeSize(typeSize)
                .presentationBackground(.clear)
            }
    }

    /// 等框收干净了再动手，免得和关页面撞在一起
    private func finish() {
        isShown = false
        guard isAgreed else { return }
        isAgreed = false
        action()
    }
}

private struct AskCard: View {
    let title: String
    let detail: String
    let keep: String
    let go: String
    let isDanger: Bool
    let answer: (Bool) -> Void
    @State private var isIn = false

    var body: some View {
        ZStack {
            Color.black.opacity(isIn ? 0.45 : 0).ignoresSafeArea()
            VStack(spacing: 24) {
                VStack(spacing: 10) {
                    Text(verbatim: title)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(Theme.ink)
                    if !detail.isEmpty {
                        Text(verbatim: detail)
                            .font(.title3)
                            .foregroundStyle(Theme.soft)
                    }
                }
                .multilineTextAlignment(.center)
                HStack(spacing: 14) {
                    BigButton(title: keep, look: .soft) { answer(false) }
                    BigButton(title: go, look: isDanger ? .danger : .main) { answer(true) }
                }
            }
            .padding(26)
            .frame(maxWidth: 520)
            .solidPanel(28)
            .padding(24)
            .scaleEffect(isIn || Motion.isReduced ? 1 : 0.9)
            .opacity(isIn ? 1 : 0)
        }
        .onAppear { withAnimation(Motion.paper) { isIn = true } }
    }
}
