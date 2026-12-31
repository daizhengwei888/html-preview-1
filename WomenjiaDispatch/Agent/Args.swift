import Foundation

/// 取 AI 传来的参数。数字写成文字、文字写成数字都能认。
struct Args {
    let raw: [String: Any]

    func text(_ key: String) -> String {
        if let value = raw[key] as? String { return value.trimmed }
        if let value = raw[key] as? NSNumber { return value.stringValue }
        return ""
    }

    /// 没传就是 nil，传了空文字算“清空”
    func textIfGiven(_ key: String) -> String? {
        guard let value = raw[key], !(value is NSNull) else { return nil }
        return text(key)
    }

    func number(_ key: String) -> Double? {
        if let value = raw[key] as? NSNumber { return value.doubleValue }
        if let value = raw[key] as? String { return Double(value.trimmed) }
        return nil
    }

    func whole(_ key: String) -> Int? {
        guard let value = number(key), value.isFinite, abs(value) < 1_000_000_000 else { return nil }
        return Int(value)
    }

    func flag(_ key: String) -> Bool? {
        if let value = raw[key] as? NSNumber { return value.boolValue }
        switch text(key).lowercased() {
        case "true", "是": return true
        case "false", "否": return false
        default: return nil
        }
    }

    func list(_ key: String) -> [String] {
        if let values = raw[key] as? [String] {
            return values.map(\.trimmed).filter { !$0.isEmpty }
        }
        return text(key)
            .components(separatedBy: CharacterSet(charactersIn: "、,，和 "))
            .map(\.trimmed)
            .filter { !$0.isEmpty }
    }
}
