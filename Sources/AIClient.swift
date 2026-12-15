import Foundation
import Security

// 连 AI：任何 OpenAI 兼容接口都行，地址、模型和密码自己填。密码只放在系统钥匙串里

enum AIConfig {
    private static let service = "local.bruno-ui-preview.ai"
    static var url: String {
        get { UserDefaults.standard.string(forKey: "aiurl") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "aiurl") }
    }
    static var model: String {
        get { UserDefaults.standard.string(forKey: "aimodel") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "aimodel") }
    }
    private static var query: [String: Any] { [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: "token"] }
    static func loadKey() -> String? {
        if let k = UserDefaults.standard.string(forKey: "aikey") { return k }   // 只给自动测试用
        var q = query, out: CFTypeRef?; q[kSecReturnData as String] = true
        return SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess ? (out as? Data).map { String(decoding: $0, as: UTF8.self) } : nil
    }
    static func saveKey(_ k: String) -> Bool {
        SecItemDelete(query as CFDictionary)
        var q = query; q[kSecValueData as String] = Data(k.utf8)
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }
    static func request(_ path: String, _ key: String, base: String? = nil) throws -> URLRequest {
        let b = (base ?? url).trimmingCharacters(in: CharacterSet(charactersIn: "/ \n"))
        guard let u = URL(string: b + path), u.host() != nil else { throw Oops(title: "接口地址无效", hint: "请检查地址是否正确。") }
        var r = URLRequest(url: u); r.timeoutInterval = 200
        r.setValue("Bearer " + key, forHTTPHeaderField: "Authorization"); r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return r
    }
}

func aiProblem(_ code: Int) -> Oops? {
    switch code {
    case 200..<300: nil
    case 401, 403: Oops(title: "访问密码错误", hint: "请重新输入。")
    case 404: Oops(title: "未找到 AI 服务", hint: "请检查接口地址。")
    case 429: Oops(title: "请求过于频繁", hint: "请稍后再试。")
    case 402: Oops(title: "AI 账户余额不足", hint: "请充值后重试。")
    default: Oops(title: "AI 服务异常（\(code)）", hint: "请稍后再试。")
    }
}
func aiProblem(_ e: Error) -> Oops {
    if let o = e as? Oops { return o }
    switch (e as? URLError)?.code {
    case .timedOut?: return Oops(title: "AI 响应超时", hint: "请重试。")
    case .notConnectedToInternet?: return Oops(title: "网络未连接", hint: "请检查网络后重试。")
    default: return Oops(title: "无法连接 AI 服务", hint: "请检查网络，或稍后再试。")
    }
}

/// 先用“列出模型”确认地址和密码都对
func checkAI(_ base: String, _ key: String) async throws {
    let (_, r) = try await URLSession.shared.data(for: AIConfig.request("/models", key, base: base))
    if let p = aiProblem((r as? HTTPURLResponse)?.statusCode ?? 0) { throw p }
}

struct ToolCall { var id = "", name = "", args = "" }
enum Piece { case text(String), calls([ToolCall], thought: String) }

/// 一段一段吐出回答；AI 想用工具时，最后给出要调用的工具
func streamAI(_ messages: [[String: Any]], _ key: String, tools: [[String: Any]] = []) -> AsyncThrowingStream<Piece, Error> {
    var body: [String: Any] = ["model": AIConfig.model, "stream": true, "messages": messages]
    if !tools.isEmpty { body["tools"] = tools }
    let data = try? JSONSerialization.data(withJSONObject: body)
    return AsyncThrowingStream { c in
        /// 一次请求；收到第一行数据就记下，之后出事就不重发了（免得内容重复）
        @Sendable func once(_ session: URLSession, _ got: Flag) async throws {
            var r = try AIConfig.request("/chat/completions", key); r.httpMethod = "POST"; r.httpBody = data
            let (bytes, resp) = try await session.bytes(for: r)
            if let p = aiProblem((resp as? HTTPURLResponse)?.statusCode ?? 0) { throw p }
            var calls: [Int: ToolCall] = [:], thought = ""
            for try await line in bytes.lines {
                got.on = true
                guard line.hasPrefix("data:") else { continue }
                let d = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                if d == "[DONE]" { break }
                guard let o = try? JSONSerialization.jsonObject(with: Data(d.utf8)) as? [String: Any] else { continue }
                if o["error"] != nil { throw Oops(title: "AI 响应中断", hint: "请重试。") }
                guard let delta = (o["choices"] as? [[String: Any]])?.first?["delta"] as? [String: Any] else { continue }
                if let s = delta["reasoning_content"] as? String { thought += s }
                if let s = delta["content"] as? String, !s.isEmpty { c.yield(.text(s)) }
                for x in delta["tool_calls"] as? [[String: Any]] ?? [] {
                    let i = x["index"] as? Int ?? 0, f = x["function"] as? [String: Any]
                    if let v = x["id"] as? String, !v.isEmpty { calls[i, default: ToolCall()].id = v }
                    if let v = f?["name"] as? String, !v.isEmpty { calls[i, default: ToolCall()].name = v }
                    if let v = f?["arguments"] as? String { calls[i, default: ToolCall()].args += v }
                }
            }
            if !calls.isEmpty { c.yield(.calls(calls.sorted { $0.key < $1.key }.map(\.value), thought: thought)) }
        }
        let t = Task {
            // 连上后 25 秒一个字都没回，多半是线路卡住或连接已经坏了：换一条新连接重发，最多试 3 次
            for attempt in 0..<3 {
                let session = URLSession(configuration: .ephemeral), got = Flag()
                let job = Task { try await once(session, got) }
                let dog = Task { try await Task.sleep(for: .seconds(25)); if !got.on { job.cancel() } }
                do {
                    try await withTaskCancellationHandler { try await job.value } onCancel: { job.cancel() }
                    dog.cancel(); session.finishTasksAndInvalidate(); c.finish(); return
                } catch {
                    dog.cancel(); session.invalidateAndCancel()
                    if Task.isCancelled { c.finish(throwing: error); return }
                    let stalled = !got.on && (error is CancellationError || (error as? URLError)?.code == .cancelled || (error as? URLError)?.code == .timedOut)
                    guard stalled else { c.finish(throwing: error); return }
                    if attempt == 2 { c.finish(throwing: URLError(.timedOut)); return }
                }
            }
        }
        c.onTermination = { _ in t.cancel() }
    }
}
final class Flag: @unchecked Sendable { var on = false }

// MARK: 发给 AI 之前打码

private let secretName = #"(?i)(pass(word|wd)?|pwd|token|secret|authorization|cookie|api[-_]?key|session|credential|密码|口令|密钥)"#
func isSecret(_ name: String) -> Bool { name.range(of: secretName, options: .regularExpression) != nil }
func masked(_ j: J, _ hide: Bool = false) -> J {
    switch j {
    case .s, .lit: hide ? .s("***") : j
    case .a(let xs): .a(xs.map { masked($0, hide) })
    case .o(let kv): .o(kv.map { ($0.0, masked($0.1, hide || isSecret($0.0))) })
    }
}
func masked(_ text: String, limit: Int) -> String {
    var t = text
    if let j = JSONReader.parse(Data(text.utf8)) { t = plain(jsonLines(masked(j))) } else {
        t = t.replacingOccurrences(of: #"(?i)("?[\w\-]*(?:password|passwd|pwd|token|secret|authorization|cookie|api[-_]?key)[\w\-]*"?\s*[:=]\s*)("[^"]*"|[^\s,&}<]+)"#, with: "$1***", options: .regularExpression)
    }
    for shape in [#"eyJ[\w\-]+\.[\w\-]+\.[\w\-]*"#, #"(?i)bearer\s+[\w\-.~+/]{8,}=*"#, #"\bsk-[\w\-]{16,}"#] { t = t.replacingOccurrences(of: shape, with: "***", options: .regularExpression) }   // 长得像 token 的值
    return t.count > limit ? String(t.prefix(limit)) + "\n……后面还有，已省略" : t
}
