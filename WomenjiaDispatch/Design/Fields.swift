import SwiftUI
import UIKit

/// 大输入框：上面写着填什么，框有 56 高
struct BigField: View {
    let title: String
    var prompt = ""
    @Binding var text: String
    var keyboard = UIKeyboardType.default
    var suffix = ""
    var lines = 1...1

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: title)
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.soft)
            HStack(spacing: 8) {
                TextField(prompt, text: $text, axis: lines.upperBound > 1 ? .vertical : .horizontal)
                    .lineLimit(lines)
                    .keyboardType(keyboard)
                    .font(.title3)
                    .foregroundStyle(Theme.ink)
                if !suffix.isEmpty {
                    Text(verbatim: suffix).font(.title3).foregroundStyle(Theme.soft)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .frame(minHeight: 56)
            .background(Theme.press, in: .rect(cornerRadius: 14))
        }
    }
}

/// 一块内容，白底圆角
struct Card<Content: View>: View {
    var title = ""
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !title.isEmpty {
                Text(verbatim: title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(Theme.ink)
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(Theme.slip, in: .rect(cornerRadius: 20))
    }
}

/// 列表里能点进去的一行
struct BigRow: View {
    let icon: String
    let title: String
    var detail = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(systemName: icon)
                    .font(.title2)
                    .foregroundStyle(Theme.blue)
                    .frame(width: 38)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: title).font(.body.weight(.semibold)).foregroundStyle(Theme.ink)
                    if !detail.isEmpty {
                        Text(verbatim: detail)
                            .font(.subheadline)
                            .foregroundStyle(Theme.soft)
                            .multilineTextAlignment(.leading)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.body.weight(.semibold)).foregroundStyle(Theme.line)
            }
            .frame(minHeight: 60)
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
    }
}
