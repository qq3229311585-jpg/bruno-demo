import AppKit

// 把界面里的请求变成真正的网络请求

struct Oops: Error { let title: String, hint: String }

struct Built {
    let method: String, url: URL, headers: [(String, String)], body: String?
    var curl: String {
        func q(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        var out = ["curl -X \(method) \(q(url.absoluteString))"] + headers.map { "-H \(q("\($0.0): \($0.1)"))" }
        if let body { out.append("--data-raw \(q(body))") }
        return out.joined(separator: " \\\n  ")
    }
    private func lit(_ s: String) -> String { compact(.s(s)) }
    var fetch: String {
        var o = ["  method: \(lit(method))"]
        if !headers.isEmpty { o.append("  headers: {\n" + headers.map { "    \(lit($0.0)): \(lit($0.1))" }.joined(separator: ",\n") + "\n  }") }
        if let body { o.append("  body: \(lit(body))") }
        return "const res = await fetch(\(lit(url.absoluteString)), {\n\(o.joined(separator: ",\n"))\n});\nconsole.log(await res.text());"
    }
    var java: String {
        let pub = body.map { "HttpRequest.BodyPublishers.ofString(\(lit($0)))" } ?? "HttpRequest.BodyPublishers.noBody()"
        return "HttpClient client = HttpClient.newHttpClient();\nHttpRequest request = HttpRequest.newBuilder()\n        .uri(URI.create(\(lit(url.absoluteString))))\n"
            + headers.map { "        .header(\(lit($0.0)), \(lit($0.1)))\n" }.joined()
            + "        .method(\(lit(method)), \(pub))\n        .build();\nHttpResponse<String> response = client.send(request, HttpResponse.BodyHandlers.ofString());\nSystem.out.println(response.body());"
    }
}

private let plainSet = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
private let pathSet = plainSet.union(CharacterSet(charactersIn: "/%:@!$&'()*+,;=[]"))
private func enc(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: plainSet) ?? s }

/// 把 {{名字}} 换成环境里的值；有没填的就说出来，不带着花括号发出去
func fillVars(_ text: String, _ vars: [String: String]) throws -> String {
    var s = text
    for _ in 0..<3 {
        guard s.contains("{{") else { break }
        for (k, v) in vars { s = s.replacingOccurrences(of: #"\{\{\s*"# + NSRegularExpression.escapedPattern(for: k) + #"\s*\}\}"#, with: NSRegularExpression.escapedTemplate(for: v), options: .regularExpression) }
    }
    if let r = s.range(of: #"\{\{\s*[\w.\-]+\s*\}\}"#, options: .regularExpression) {
        throw Oops(title: "变量 \(s[r]) 未定义", hint: "请在“环境”中选择环境，或添加该变量。")
    }
    return s
}

func build(_ r: Req, _ vars: [String: String]) throws -> Built {
    var base = try fillVars(r.host + r.path, vars).trimmingCharacters(in: .whitespaces)
    if base.isEmpty || base == "/" { throw Oops(title: "请求地址为空", hint: "请输入地址，例如 http://localhost:8080/depts") }
    if base.range(of: #"^[a-zA-Z][a-zA-Z0-9+.\-]*://"#, options: .regularExpression) == nil { base = "http://" + base }
    guard base.lowercased().hasPrefix("http://") || base.lowercased().hasPrefix("https://") else { throw Oops(title: "不支持的协议", hint: "仅支持 http:// 和 https://。") }
    var query = try r.params.filter { $0.on && !$0.key.isEmpty }.map { enc(try fillVars($0.key, vars)) + "=" + enc(try fillVars($0.value, vars)) }
    var headers = try r.headers.filter { $0.on && !$0.key.trimmingCharacters(in: .whitespaces).isEmpty }.map { (try fillVars($0.key, vars).trimmingCharacters(in: .whitespaces), try fillVars($0.value, vars)) }
    func has(_ k: String) -> Bool { headers.contains { $0.0.lowercased() == k.lowercased() } }
    let a = r.auth
    switch a.kind {
    case .none: break
    case .bearer: if !has("Authorization") { headers.append(("Authorization", "Bearer " + (try fillVars(a.token, vars)))) }
    case .basic: if !has("Authorization") { headers.append(("Authorization", "Basic " + Data((try fillVars(a.user, vars) + ":" + fillVars(a.pass, vars)).utf8).base64EncodedString())) }
    case .apikey:
        let k = try fillVars(a.key, vars), v = try fillVars(a.value, vars)
        if !k.isEmpty { if a.inQuery { query.append(enc(k) + "=" + enc(v)) } else if !has(k) { headers.append((k, v)) } }
    }
    for h in headers where h.0.range(of: #"^[A-Za-z0-9!#$%&'*+.^_`|~\-]+$"#, options: .regularExpression) == nil || h.1.contains(where: \.isNewline) {
        throw Oops(title: "请求头“\(h.0)”格式无效", hint: "名称仅支持英文、数字和连字符，值不能包含换行。")
    }
    var body: String?
    if r.sendsBody {
        switch r.kind {
        case .json, .text: if !r.body.isEmpty { body = try fillVars(r.body, vars); if !has("Content-Type") { headers.append(("Content-Type", r.kind == .json ? "application/json" : "text/plain; charset=utf-8")) } }
        case .form:
            let f = try r.form.filter { $0.on && !$0.key.isEmpty }.map { enc(try fillVars($0.key, vars)) + "=" + enc(try fillVars($0.value, vars)) }
            if !f.isEmpty { body = f.joined(separator: "&"); if !has("Content-Type") { headers.append(("Content-Type", "application/x-www-form-urlencoded")) } }
        }
    }
    let parts = base.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
    let full = (parts[0].addingPercentEncoding(withAllowedCharacters: pathSet) ?? parts[0]) + (query.isEmpty ? "" : "?" + query.joined(separator: "&"))
    guard let url = URL(string: full), url.host()?.isEmpty == false else { throw Oops(title: "请求地址无效", hint: "请检查是否包含多余的空格或符号：\(base)") }
    return Built(method: r.method, url: url, headers: headers, body: body)
}

struct Result {
    var status = 0, ms = 0, data = Data(), type = "", lines: [JLine] = [], image: NSImage?
    let id = UUID()   // 每次返回都不同，界面据此知道内容换了
    var headers: [(String, String)] = [], steps: [(String, String)] = []
    var size: String { data.count < 1024 ? "\(data.count) B" : data.count < 1 << 20 ? String(format: "%.1f KB", Double(data.count) / 1024) : String(format: "%.1f MB", Double(data.count) / 1048576) }
    var time: String { ms < 1000 ? "\(ms) ms" : String(format: "%.2f s", Double(ms) / 1000) }
}

private final class Watcher: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock(); private var m: URLSessionTaskMetrics?
    var metrics: URLSessionTaskMetrics? { lock.withLock { m } }
    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) { lock.withLock { m = metrics } }
}

private let session: URLSession = {
    let c = URLSessionConfiguration.ephemeral
    c.urlCache = nil; c.requestCachePolicy = .reloadIgnoringLocalCacheData
    c.timeoutIntervalForRequest = 600   // 后端断点调试时会停很久，不想等可以点“取消”
    return URLSession(configuration: c)
}()

private func msText(_ a: Date?, _ b: Date?) -> String? { guard let a, let b else { return nil }; return String(format: "%.1f ms", b.timeIntervalSince(a) * 1000) }
private let maxLines = 20000

func perform(_ b: Built) async throws -> Result {
    var q = URLRequest(url: b.url); q.httpMethod = b.method; q.httpBody = b.body.map { Data($0.utf8) }
    for h in b.headers { q.setValue(h.1, forHTTPHeaderField: h.0) }
    let w = Watcher(), t0 = Date()
    let data: Data, resp: URLResponse
    do { (data, resp) = try await session.data(for: q, delegate: w) } catch let e as URLError {
        let at = (b.url.host() ?? "") + (b.url.port.map { ":\($0)" } ?? "")
        switch e.code {
        case .cancelled: throw CancellationError()
        case .cannotConnectToHost: throw Oops(title: "无法连接到 \(at)", hint: "请确认服务已启动，且端口正确。")
        case .cannotFindHost, .dnsLookupFailed: throw Oops(title: "无法解析主机 \(b.url.host() ?? "")", hint: "请检查域名是否正确。")
        case .timedOut: throw Oops(title: "请求超时", hint: "\(at) 在规定时间内未返回响应。")
        case .notConnectedToInternet: throw Oops(title: "网络未连接", hint: "请检查网络后重试。")
        case .networkConnectionLost: throw Oops(title: "连接已中断", hint: "服务器在返回响应前关闭了连接。请检查服务状态、请求地址和代理设置。")
        case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateHasUnknownRoot: throw Oops(title: "无法建立安全连接", hint: "证书无效，或该端口不支持 HTTPS。")
        default: throw Oops(title: "请求失败", hint: e.localizedDescription)
        }
    }
    let h = resp as? HTTPURLResponse
    var r = Result(status: h?.statusCode ?? 0, ms: Int((w.metrics?.taskInterval.duration ?? Date().timeIntervalSince(t0)) * 1000 + 0.5), data: data, type: h?.value(forHTTPHeaderField: "Content-Type") ?? "")
    r.headers = (h?.allHeaderFields ?? [:]).map { ("\($0.key)", "\($0.value)") }.sorted { $0.0.lowercased() < $1.0.lowercased() }
    for t in w.metrics?.transactionMetrics ?? [] {
        r.steps.append((t.request.httpMethod ?? "", t.request.url?.absoluteString ?? ""))
        for (k, v) in (t.request.allHTTPHeaderFields ?? [:]).sorted(by: { $0.key < $1.key }) { r.steps.append(("  " + k, v)) }
        if let x = msText(t.domainLookupStartDate, t.domainLookupEndDate) { r.steps.append(("DNS 解析", x)) }
        if let x = msText(t.connectStartDate, t.connectEndDate) { r.steps.append(("建立连接", x)) }
        if let x = msText(t.requestStartDate, t.responseStartDate) { r.steps.append(("等待响应", x)) }
        if let x = msText(t.responseStartDate, t.responseEndDate) { r.steps.append(("接收数据", x)) }
        if let s = (t.response as? HTTPURLResponse)?.statusCode { r.steps.append(("响应", "\(s)")) }
    }
    if r.type.hasPrefix("image/"), let i = NSImage(data: data) { r.image = i; return r }
    r.lines = render(data, resp.textEncodingName)
    return r
}

func render(_ data: Data, _ charset: String?) -> [JLine] {
    if data.isEmpty { return [] }
    var lines: [JLine]
    if let j = JSONReader.parse(data) { lines = jsonLines(j) } else {
        var text = String(data: data, encoding: .utf8)
        if text == nil, let c = charset {
            let e = CFStringConvertIANACharSetNameToEncoding(c as CFString)
            if e != kCFStringEncodingInvalidId { text = String(data: data, encoding: String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(e))) }
        }
        guard let text else { return [JLine(id: 1, indent: 0, parts: [("响应内容为文件，无法以文本显示。可通过右上角的 ··· 保存。", .punct)])] }
        lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).enumerated().map { JLine(id: $0.offset + 1, indent: 0, parts: [(String($0.element.prefix(5000)), .punct)]) }
    }
    if lines.count > maxLines { let n = lines.count; lines = Array(lines.prefix(maxLines)); lines.append(JLine(id: maxLines + 1, indent: 0, parts: [("其余 \(n - maxLines) 行未显示，可保存为文件查看", .punct)])) }
    return lines
}
