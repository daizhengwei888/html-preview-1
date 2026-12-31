import Foundation

struct ToolCall {
    let id: String
    let name: String
    let arguments: [String: Any]
}

struct Reply {
    let text: String
    let calls: [ToolCall]
    /// 原样放回对话里的那条消息
    let message: [String: Any]
}

enum DeepSeekTrouble: LocalizedError {
    case badAddress
    case refused(Int, String)
    case unreadable
    case offline

    var errorDescription: String? {
        switch self {
        case .badAddress:
            return "接口地址不对，要 https 开头。到设置里改一下。"
        case .refused(let code, let detail):
            switch code {
            case 401: return "DeepSeek 不认这个 Key，到设置里检查一下。"
            case 402: return "DeepSeek 账户余额不够了，充值后再试。"
            case 404: return "接口地址或模型名不对，到设置里检查一下。"
            case 429: return "请求太快了，等几秒再说一遍。"
            case 500...599: return "DeepSeek 那边正忙，等一会儿再试。"
            default: return "DeepSeek 没接受这次请求（\(code)）：\(detail)"
            }
        case .unreadable:
            return "DeepSeek 的回复看不懂，再说一遍试试。"
        case .offline:
            return "连不上网，检查一下 Wi-Fi。"
        }
    }
}

/// 和 DeepSeek 对话。接口跟 OpenAI 的格式一样，别家兼容接口也能用。
@MainActor
struct DeepSeekClient {
    let baseURL: String
    let apiKey: String
    let model: String
    let skipsThinking: Bool

    private var endpoint: URL? {
        var address = baseURL
        while address.hasSuffix("/") { address.removeLast() }
        guard address.lowercased().hasPrefix("https://") else { return nil }
        if !address.hasSuffix("/chat/completions") { address += "/chat/completions" }
        return URL(string: address)
    }

    /// 先把网络接通，第一句话就不用等。查一下模型清单，不花钱
    func warmUp() async {
        guard let endpoint else { return }
        let address = endpoint.deletingLastPathComponent().deletingLastPathComponent().appending(path: "models")
        var request = URLRequest(url: address, timeoutInterval: 10)
        request.setValue("Bearer " + apiKey, forHTTPHeaderField: "Authorization")
        _ = try? await URLSession.shared.data(for: request)
    }

    func send(
        messages: [[String: Any]],
        tools: [[String: Any]] = [],
        maxTokens: Int = 1500,
        wantsJSON: Bool = false
    ) async throws -> Reply {
        guard let endpoint else { throw DeepSeekTrouble.badAddress }

        var body: [String: Any] = [
            "model": model,
            "messages": messages,
            "max_tokens": maxTokens,
            "stream": false,
        ]
        if !tools.isEmpty {
            body["tools"] = tools
            body["tool_choice"] = "auto"
        }
        if skipsThinking { body["thinking"] = ["type": "disabled"] }
        if wantsJSON { body["response_format"] = ["type": "json_object"] }

        var request = URLRequest(url: endpoint, timeoutInterval: 90)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer " + apiKey, forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let result: (Data, URLResponse)
        do {
            result = try await URLSession.shared.data(for: request)
        } catch {
            throw DeepSeekTrouble.offline
        }
        let (bytes, response) = result

        let root = (try? JSONSerialization.jsonObject(with: bytes)) as? [String: Any]
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else {
            let detail = (root?["error"] as? [String: Any])?["message"] as? String
            throw DeepSeekTrouble.refused(code, detail ?? "没有说明")
        }
        guard let choices = root?["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any] else {
            throw DeepSeekTrouble.unreadable
        }
        return Self.reply(from: message)
    }

    private static func reply(from message: [String: Any]) -> Reply {
        let text = (message["content"] as? String ?? "").trimmed
        let rawCalls = message["tool_calls"] as? [[String: Any]] ?? []

        var calls: [ToolCall] = []
        for raw in rawCalls {
            guard let id = raw["id"] as? String,
                  let function = raw["function"] as? [String: Any],
                  let name = function["name"] as? String else { continue }
            let written = function["arguments"] as? String ?? "{}"
            let arguments = (try? JSONSerialization.jsonObject(with: Data(written.utf8))) as? [String: Any]
            calls.append(ToolCall(id: id, name: name, arguments: arguments ?? [:]))
        }

        var kept: [String: Any] = ["role": "assistant", "content": text]
        if !rawCalls.isEmpty { kept["tool_calls"] = rawCalls }
        // 开着思考模式时，接口要求把思考内容原样带回去
        if let thinking = message["reasoning_content"] as? String, !thinking.isEmpty {
            kept["reasoning_content"] = thinking
        }
        return Reply(text: text, calls: calls, message: kept)
    }

    // MARK: 认本子

    func readNotebook(_ jpeg: Data) async throws -> [ScannedPerson] {
        let picture = "data:image/jpeg;base64," + jpeg.base64EncodedString()
        let parts: [[String: Any]] = [
            ["type": "text", "text": Self.notebookPrompt],
            ["type": "image_url", "image_url": ["url": picture]],
        ]
        let reply = try await send(
            messages: [["role": "user", "content": parts]],
            maxTokens: 6000,
            wantsJSON: true
        )
        guard let root = (try? JSONSerialization.jsonObject(with: Data(reply.text.utf8))) as? [String: Any],
              let rows = root["people"] as? [[String: Any]] else {
            throw DeepSeekTrouble.unreadable
        }
        return rows.compactMap { row -> ScannedPerson? in
            let args = Args(raw: row)
            let person = ScannedPerson(
                isStaff: args.text("type") == "员工",
                name: args.text("name"),
                phone: args.text("phone"),
                address: args.text("address"),
                room: args.text("room"),
                note: args.text("note")
            )
            return person.name.isEmpty && person.phone.isEmpty ? nil : person
        }
    }

    private static let notebookPrompt = """
    这是一家家政公司的手写本子，在浙江金华。把里面的员工和客户一条条抄出来，只输出 JSON：
    {"people":[{"type":"员工或客户","name":"","phone":"","address":"","room":"","note":""}]}
    要求：
    1. 照着写，不要编。看不清的字用问号代替，电话看不清的那几位也用问号。
    2. address 只写小区、路名或单位，room 写楼栋、单元、房号。
    3. 分不清是员工还是客户时，有地址的算客户。
    4. 其他有用的话写进 note，例如“家里有狗”“每周三”。
    5. 划掉的不要抄。
    """
}
