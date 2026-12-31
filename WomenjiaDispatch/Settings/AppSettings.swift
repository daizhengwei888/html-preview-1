import Foundation
import Observation
import SwiftUI

/// 字号。默认就是“大”，不戴老花镜也能看
enum TextSize: String, CaseIterable, Identifiable {
    case standard = "标准"
    case large = "大"
    case huge = "特大"

    var id: String { rawValue }

    var value: DynamicTypeSize {
        switch self {
        case .standard: return .large
        case .large: return .xxLarge
        case .huge: return .accessibility1
        }
    }
}

@MainActor
@Observable
final class AppSettings {
    // 老板自己会用到的
    var textSize: TextSize { didSet { Self.keep(textSize.rawValue, "textSize") } }
    /// 把回复念出来
    var speaksReplies: Bool { didSet { Self.keep(speaksReplies, "speaksReplies") } }
    var speaksSlowly: Bool { didSet { Self.keep(speaksSlowly, "speaksSlowly") } }

    // 家里人来设的
    /// 写在发给客户的话里
    var hotline: String { didSet { Self.keep(hotline, "hotline") } }
    /// 要先喊名字才执行
    var needsWakeWord: Bool { didSet { Self.keep(needsWakeWord, "needsWakeWord") } }
    var wakeWord: String { didSet { Self.keep(wakeWord, "wakeWord") } }
    var baseURL: String { didSet { Self.keep(baseURL, "baseURL") } }
    var model: String { didSet { Self.keep(model, "model") } }
    /// 关掉思考模式，回答快很多
    var skipsThinking: Bool { didSet { Self.keep(skipsThinking, "skipsThinking") } }
    var apiKey: String { didSet { Keychain.save(apiKey.trimmed, as: "deepseek") } }
    /// 选过云盘文件夹没有
    var hasCloudFolder = CloudFolder.isSet

    init() {
        let saved = UserDefaults.standard
        textSize = TextSize(rawValue: saved.string(forKey: "textSize") ?? "") ?? .large
        speaksReplies = saved.object(forKey: "speaksReplies") as? Bool ?? true
        speaksSlowly = saved.object(forKey: "speaksSlowly") as? Bool ?? true
        hotline = saved.string(forKey: "hotline") ?? "0579-83111203"
        needsWakeWord = saved.object(forKey: "needsWakeWord") as? Bool ?? true
        wakeWord = saved.string(forKey: "wakeWord") ?? "小家"
        baseURL = saved.string(forKey: "baseURL") ?? "https://api.deepseek.com"
        model = saved.string(forKey: "model") ?? "deepseek-flash"
        skipsThinking = saved.object(forKey: "skipsThinking") as? Bool ?? true
        apiKey = Keychain.read("deepseek")
    }

    var hasKey: Bool { !apiKey.trimmed.isEmpty }

    var client: DeepSeekClient {
        DeepSeekClient(
            baseURL: baseURL.trimmed,
            apiKey: apiKey.trimmed,
            model: model.trimmed,
            skipsThinking: skipsThinking
        )
    }

    private static func keep(_ value: Any, _ key: String) {
        UserDefaults.standard.set(value, forKey: key)
    }
}
