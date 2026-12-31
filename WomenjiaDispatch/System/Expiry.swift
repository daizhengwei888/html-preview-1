import Foundation

/// 用免费 Apple ID 装的 App 7 天后会打不开，付费账号是一年。到期时间写在安装包里，读出来提前提醒。
enum Expiry {
    static let date: Date? = {
        guard let file = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let bytes = try? Data(contentsOf: file) else { return nil }
        return read(bytes)
    }()

    static func read(_ bytes: Data) -> Date? {
        guard let head = bytes.range(of: Data("<?xml".utf8)),
              let tail = bytes.range(of: Data("</plist>".utf8), in: head.lowerBound..<bytes.endIndex) else { return nil }
        let list = try? PropertyListSerialization.propertyList(from: bytes.subdata(in: head.lowerBound..<tail.upperBound), format: nil)
        return (list as? [String: Any])?["ExpirationDate"] as? Date
    }

    /// 剩两天以内才说
    static func note(now: Date) -> String? {
        guard let date else { return nil }
        let left = date.timeIntervalSince(now)
        guard left < 2 * 86_400 else { return nil }
        if left <= 0 { return "App 已经到期，关掉就打不开了。让家里人连电脑续一下。" }
        let hours = Int(left / 3600)
        return hours < 24 ? "App 还有 \(max(1, hours)) 小时到期，让家里人连电脑续一下。" : "App 明天到期，让家里人连电脑续一下。"
    }
}
