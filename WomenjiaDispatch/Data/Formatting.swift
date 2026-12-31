import Foundation

// iPad 的时区就算设错，派单时间也一律按北京时间算。
extension TimeZone {
    static let china = TimeZone(identifier: "Asia/Shanghai") ?? .current
}

extension Calendar {
    static let china: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .china
        calendar.locale = Locale(identifier: "zh_CN")
        calendar.firstWeekday = 2
        return calendar
    }()
}

enum Fmt {
    private static func formatter(_ pattern: String, _ locale: String = "en_US_POSIX") -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = .china
        formatter.timeZone = .china
        formatter.locale = Locale(identifier: locale)
        formatter.dateFormat = pattern
        return formatter
    }

    private static let clockFormatter = formatter("HH:mm")
    private static let dayFormatter = formatter("M月d日")
    private static let weekdayFormatter = formatter("EEE", "zh_CN")
    private static let machineFormatter = formatter("yyyy-MM-dd HH:mm")
    private static let machineDayFormatter = formatter("yyyy-MM-dd")

    /// 14:00
    static func clock(_ date: Date) -> String { clockFormatter.string(from: date) }
    /// 1月2日
    static func day(_ date: Date) -> String { dayFormatter.string(from: date) }
    /// 周五
    static func weekday(_ date: Date) -> String { weekdayFormatter.string(from: date) }
    /// 2027-01-02 14:00，给 AI 看的
    static func machine(_ date: Date) -> String { machineFormatter.string(from: date) }
    /// 2027-01-02
    static func machineDay(_ date: Date) -> String { machineDayFormatter.string(from: date) }

    /// 14:00–17:00
    static func span(_ start: Date, _ end: Date) -> String {
        clock(start) + "–" + clock(end)
    }

    /// 那天零点。北京时间没有夏令时，直接按秒算，比查日历快得多，几千张单也不卡
    static func startOfDay(_ date: Date) -> Date {
        let shift = 8 * 3600.0
        let days = ((date.timeIntervalSince1970 + shift) / 86_400).rounded(.down)
        return Date(timeIntervalSince1970: days * 86_400 - shift)
    }

    /// 念出来的时间：上午九点、下午两点半
    static func spokenClock(_ date: Date) -> String {
        let parts = Calendar.china.dateComponents([.hour, .minute], from: date)
        let hour = parts.hour ?? 0
        let minute = parts.minute ?? 0
        let half = hour < 6 ? "凌晨" : hour < 12 ? "上午" : hour == 12 ? "中午" : hour < 18 ? "下午" : "晚上"
        let tail = minute == 0 ? "" : minute == 30 ? "半" : "\(minute)分"
        return "\(half)\(hour > 12 ? hour - 12 : hour)点\(tail)"
    }

    /// 日历格子上的短名：今天、明天、周六
    static func shortDay(_ date: Date, now: Date) -> String {
        let name = dayName(date, now: now)
        return name.count == 2 ? name : weekday(date)
    }

    /// 今天、明天、1月3日 周日
    static func dayName(_ date: Date, now: Date = Date()) -> String {
        let calendar = Calendar.china
        let from = calendar.startOfDay(for: now)
        let to = calendar.startOfDay(for: date)
        let gap = calendar.dateComponents([.day], from: from, to: to).day ?? 0
        switch gap {
        case -1: return "昨天"
        case 0: return "今天"
        case 1: return "明天"
        case 2: return "后天"
        default: return day(date) + " " + weekday(date)
        }
    }

    /// 认得 2027-01-02 14:00、2027-01-02T14:00、2027-01-02T14:00:00
    static func parse(_ text: String) -> Date? {
        let plain = text.trimmed.replacingOccurrences(of: "T", with: " ")
        guard plain.count >= 16 else { return nil }
        return machineFormatter.date(from: String(plain.prefix(16)))
    }

    static func parseDay(_ text: String) -> Date? {
        let plain = text.trimmed
        guard plain.count >= 10 else { return nil }
        return machineDayFormatter.date(from: String(plain.prefix(10)))
    }

    /// 3 显示成 3，2.5 显示成 2.5
    static func number(_ value: Double) -> String {
        guard value.isFinite, abs(value) < 1_000_000_000 else { return "?" }
        return value.rounded() == value ? String(Int(value)) : String(format: "%.1f", value)
    }

    static func money(_ value: Double) -> String { "¥" + number(value) }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }

    /// 去声调的拼音，用来纠正同音字。小家、小佳、晓嘉都会变成 xiaojia。
    var pinyin: String {
        let text = NSMutableString(string: self)
        CFStringTransform(text as CFMutableString, nil, kCFStringTransformMandarinLatin, false)
        CFStringTransform(text as CFMutableString, nil, kCFStringTransformStripDiacritics, false)
        return String(text).lowercased().replacingOccurrences(of: " ", with: "")
    }

    /// 138 0000 0000，分成三段好念也好核对
    var spacedPhone: String {
        let digits = Array(self)
        guard digits.count == 11, digits.allSatisfy(\.isNumber) else { return self }
        return String(digits[0..<3]) + " " + String(digits[3..<7]) + " " + String(digits[7...])
    }

    /// 只留汉字、字母、数字
    var bare: String {
        String(unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }
}
