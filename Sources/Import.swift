import SwiftUI
import UniformTypeIdentifiers

// 只读：把选中的 Bruno 项目文件夹，或 Postman / Swagger 的 JSON 文件读成界面里的项目

struct ImportError: LocalizedError { let errorDescription: String?; init(_ s: String) { errorDescription = s } }

private let verbs = ["get", "post", "put", "delete", "patch", "head", "options"]

private func clean(_ s: Substring) -> String {
    var t = s.trimmingCharacters(in: .whitespaces)
    if t.count >= 2, let f = t.first, f == t.last, f == "\"" || f == "'" {
        if f == "\"", t.contains("\\"), let d = try? JSONDecoder().decode(String.self, from: Data(t.utf8)) { return d }
        t = String(t.dropFirst().dropLast()); if f == "'" { t = t.replacingOccurrences(of: "''", with: "'") }
    }
    return t
}

/// 拆成 主机 / 路径 / 参数
func fill(_ r: inout Req, url: String) {
    let parts = url.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
    let base = parts.first ?? ""
    let m = base.range(of: #"^(https?://[^/]*|\{\{[^}]*\}\})"#, options: .regularExpression)
    r.host = m.map { String(base[$0]) } ?? ""
    r.path = String(base[(m?.upperBound ?? base.startIndex)...])
    if parts.count > 1, r.params.isEmpty {
        r.params = parts[1].split(separator: "&").map { kv in
            let p = kv.split(separator: "=", maxSplits: 1).map { String($0).removingPercentEncoding ?? String($0) }
            return Param(key: p.first ?? "", value: p.count > 1 ? p[1] : "")
        }
    }
}

private func pair(_ p: inout Param, _ key: String, _ val: String) {
    switch key { case "name": p.key = val; case "value": p.value = val; case "disabled": p.on = val != "true"; default: break }
}
private func auth(_ a: inout Auth, _ key: String, _ val: String) {
    switch key {
    case "type": a.kind = val == "bearer" ? .bearer : val == "basic" ? .basic : val == "apikey" ? .apikey : .none
    case "token": a.token = val; case "username": a.user = val; case "password": a.pass = val
    case "key": a.key = val; case "value": a.value = val; case "placement": a.inQuery = val.hasPrefix("query"); default: break
    }
}

/// OpenCollection 的 .yml 请求（只认 Bruno 自己写出来的缩进格式）
private func parseYML(_ text: String) -> (Int, Req)? {
    var r = Req(name: ""), seq = 999, url = "", section = "", sub = "", params: [(Param, String)] = [], body: [String]? = nil, hasHTTP = false, kind = "", authOn = false
    for line in text.components(separatedBy: "\n") {
        let indent = line.prefix { $0 == " " }.count, t = line.trimmingCharacters(in: .whitespaces)
        if body != nil { if indent >= 6 || t.isEmpty { body!.append(String(line.dropFirst(6))); continue } else { r.body = body!.joined(separator: "\n").trimmingCharacters(in: .newlines); body = nil } }
        if section == "docs", indent >= 2 { r.note += (r.note.isEmpty ? "" : "\n") + line.dropFirst(2); continue }
        if t.isEmpty { continue }
        let item = t.hasPrefix("- ") ? String(t.dropFirst(2)) : t
        let kv = item.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        let key = String(kv[0]), val = kv.count > 1 ? clean(kv[1]) : ""
        switch indent {
        case 0: section = key; sub = ""; if key == "http" { hasHTTP = true }; if key == "docs", !val.hasPrefix("|"), !val.hasPrefix(">") { r.note = val }
        case 2:
            sub = key
            if section == "info" { if key == "name" { r.name = val }; if key == "seq" { seq = Int(val) ?? 999 } }
            if section == "http" { if key == "method" { r.method = val.uppercased() }; if key == "url" { url = val }; if key == "auth" { authOn = val.isEmpty } }
        default:
            guard section == "http" else { continue }
            if sub == "params" {
                if t.hasPrefix("- ") { params.append((Param(), "query")) }
                guard !params.isEmpty else { continue }
                let i = params.count - 1
                switch key { case "name": params[i].0.key = val; case "value": params[i].0.value = val; case "type": params[i].1 = val; case "disabled": params[i].0.on = val != "true"; default: break }
            } else if sub == "headers" {
                if t.hasPrefix("- ") { r.headers.append(Param()) }
                if let i = r.headers.indices.last { pair(&r.headers[i], key, val) }
            } else if sub == "auth", authOn { auth(&r.auth, key, val) }
            else if sub == "body" {
                if indent == 4, key == "type", !t.hasPrefix("- ") { kind = val; r.kind = val == "json" ? .json : val == "form-urlencoded" ? .form : .text }
                else if kind == "form-urlencoded" { if t.hasPrefix("- ") { r.form.append(Param()) }; if let i = r.form.indices.last { pair(&r.form[i], key, val) } }
                else if indent == 4, key == "data" { if val.hasPrefix("|") { body = [] } else { r.body = val } }
            }
        }
    }
    if let b = body { r.body = b.joined(separator: "\n").trimmingCharacters(in: .newlines) }
    guard hasHTTP else { return nil }
    r.params = params.filter { $0.1 == "query" }.map(\.0)
    fill(&r, url: url)
    return (seq, r)
}

/// 旧的 .bru 请求
private func parseBRU(_ text: String) -> (Int, Req)? {
    var blocks: [String: [String]] = [:], open: String?
    for line in text.components(separatedBy: "\n") {
        if let o = open { if line == "}" { open = nil } else { blocks[o, default: []].append(line) } }
        else if line.hasSuffix("{") { open = line.dropLast().trimmingCharacters(in: .whitespaces); blocks[open!] = [] }
    }
    func pairs(_ b: String) -> [(String, String)] { (blocks[b] ?? []).compactMap { l in
        let kv = l.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false); return kv.count == 2 ? (clean(kv[0]), clean(kv[1])) : nil } }
    guard let verb = verbs.first(where: { blocks[$0] != nil }) else { return nil }
    let meta = Dictionary(pairs("meta"), uniquingKeysWith: { a, _ in a })
    var r = Req(method: verb.uppercased(), name: meta["name"] ?? "")
    r.params = pairs("params:query").map { Param(on: !$0.0.hasPrefix("~"), key: $0.0.replacingOccurrences(of: "~", with: ""), value: $0.1) }
    func list(_ b: String) -> [Param] { pairs(b).map { Param(on: !$0.0.hasPrefix("~"), key: $0.0.hasPrefix("~") ? String($0.0.dropFirst()) : $0.0, value: $0.1) } }
    r.headers = list("headers")
    for k in ["bearer", "basic", "apikey"] where blocks["auth:\(k)"] != nil { auth(&r.auth, "type", k); pairs("auth:\(k)").forEach { auth(&r.auth, $0.0, $0.1) } }
    if blocks["body:form-urlencoded"] != nil { r.kind = .form; r.form = list("body:form-urlencoded") }
    else if let b = blocks.first(where: { $0.key.hasPrefix("body:") && $0.key != "body:json" }), blocks["body:json"] == nil { r.kind = .text; _ = b }
    r.note = (blocks["docs"] ?? []).map { $0.hasPrefix("  ") ? String($0.dropFirst(2)) : $0 }.joined(separator: "\n")
    if r.kind != .form, let b = blocks.first(where: { $0.key.hasPrefix("body:") })?.value { r.body = b.map { $0.hasPrefix("  ") ? String($0.dropFirst(2)) : $0 }.joined(separator: "\n") }
    fill(&r, url: pairs(verb).first { $0.0 == "url" }?.1 ?? "")
    return (Int(meta["seq"] ?? "") ?? 999, r)
}

private func parseEnv(_ u: URL) -> Env? {
    guard ["yml", "bru"].contains(u.pathExtension), let t = try? String(contentsOf: u, encoding: .utf8) else { return nil }
    var e = Env(name: u.deletingPathExtension().lastPathComponent), inside = false
    for line in t.components(separatedBy: "\n") {
        let s = line.trimmingCharacters(in: .whitespaces), item = s.hasPrefix("- ") ? String(s.dropFirst(2)) : s
        let kv = item.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false), val = kv.count > 1 ? clean(kv[1]) : ""
        if u.pathExtension == "bru" {
            if s == "vars {" { inside = true } else if s == "}" { inside = false }
            else if inside, kv.count > 1 { let k = clean(kv[0]); e.vars.append(Param(on: !k.hasPrefix("~"), key: k.hasPrefix("~") ? String(k.dropFirst()) : k, value: val)) }
        } else if !line.hasPrefix(" "), !s.hasPrefix("- ") { inside = s.hasPrefix("variables:"); if kv[0] == "name" { e.name = val } }
        else if inside { if s.hasPrefix("- ") { e.vars.append(Param()) }; if let i = e.vars.indices.last { pair(&e.vars[i], String(kv[0]), val) } }
    }
    return e
}

func readBruno(_ dir: URL) throws -> (String, [Folder], [Env]) {
    let fm = FileManager.default
    func text(_ u: URL) -> String? { try? String(contentsOf: u, encoding: .utf8) }
    var name = dir.lastPathComponent
    if let y = text(dir.appending(path: "opencollection.yml")) {
        if let l = y.components(separatedBy: "\n").first(where: { $0.hasPrefix("  name:") }) { name = clean(l.dropFirst(7)) }
    } else if let d = try? Data(contentsOf: dir.appending(path: "bruno.json")), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
        name = o["name"] as? String ?? name
    } else { throw ImportError("“\(dir.lastPathComponent)”不是 Bruno 项目。\n请选择包含 opencollection.yml 或 bruno.json 的文件夹。") }
    var folders: [Folder] = []
    func walk(_ d: URL, _ label: String, _ depth: Int) {
        let items = ((try? fm.contentsOfDirectory(at: d, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)) ?? []).sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        var reqs: [(Int, Req)] = [], subs: [URL] = []
        for u in items {
            if (try? u.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true { if !["environments", "node_modules"].contains(u.lastPathComponent) { subs.append(u) }; continue }
            let base = u.deletingPathExtension().lastPathComponent
            guard !["opencollection", "folder", "collection"].contains(base), ["yml", "bru"].contains(u.pathExtension), let t = text(u),
                  var r = u.pathExtension == "yml" ? parseYML(t) : parseBRU(t) else { continue }
            if r.1.name.isEmpty { r.1.name = base }
            reqs.append(r)
        }
        if depth > 0 || !reqs.isEmpty { folders.append(Folder(name: label, reqs: reqs.sorted { $0.0 < $1.0 }.map(\.1))) }
        if depth < 8 { for s in subs { walk(s, depth == 0 ? s.lastPathComponent : "\(label) / \(s.lastPathComponent)", depth + 1) } }
    }
    walk(dir, "未分组", 0)
    let envs = ((try? fm.contentsOfDirectory(at: dir.appending(path: "environments"), includingPropertiesForKeys: nil)) ?? []).sorted { $0.path < $1.path }.compactMap(parseEnv)
    return (name, folders, envs)
}

func readJSON(_ file: URL) throws -> (String, [Folder], [Env]) {
    guard let d = try? Data(contentsOf: file), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { throw ImportError("无法读取“\(file.lastPathComponent)”，该文件可能不是 JSON 格式。") }
    let info = o["info"] as? [String: Any] ?? [:]
    var order: [String] = [], map: [String: [Req]] = [:]
    func add(_ f: String, _ r: Req) { if map[f] == nil { order.append(f) }; map[f, default: []].append(r) }
    let name: String
    if let items = o["item"] as? [[String: Any]] {                       // Postman
        name = info["name"] as? String ?? "导入的项目"
        func walk(_ xs: [[String: Any]], _ label: String) {
            for x in xs {
                let n = x["name"] as? String ?? "未命名"
                if let kids = x["item"] as? [[String: Any]] { walk(kids, label == "未分组" ? n : "\(label) / \(n)"); continue }
                guard let q = x["request"] else { continue }
                let qd = q as? [String: Any]
                var r = Req(method: (qd?["method"] as? String ?? "GET").uppercased(), name: n)
                func rows(_ x: Any?) -> [Param] { (x as? [[String: Any]] ?? []).map { Param(on: $0["disabled"] as? Bool != true, key: $0["key"] as? String ?? "", value: $0["value"] as? String ?? "") } }
                let b = qd?["body"] as? [String: Any]
                r.body = b?["raw"] as? String ?? ""
                if b?["mode"] as? String == "urlencoded" { r.kind = .form; r.form = rows(b?["urlencoded"]) }
                r.headers = rows(qd?["header"])
                if let a = qd?["auth"] as? [String: Any], let k = a["type"] as? String { auth(&r.auth, "type", k); rows(a[k]).forEach { auth(&r.auth, $0.key == "in" ? "placement" : $0.key, $0.value) } }
                fill(&r, url: q as? String ?? qd?["url"] as? String ?? (qd?["url"] as? [String: Any])?["raw"] as? String ?? "")
                add(label, r)
            }
        }
        walk(items, "未分组")
    } else if let paths = o["paths"] as? [String: [String: Any]] {       // Swagger / OpenAPI
        name = info["title"] as? String ?? "导入的项目"
        let host = (o["servers"] as? [[String: Any]])?.first?["url"] as? String ?? (o["host"] as? String).map { "http://\($0)\(o["basePath"] as? String ?? "")" } ?? "http://localhost:8080"
        for (path, ops) in paths.sorted(by: { $0.key < $1.key }) {
            for v in verbs { guard let op = ops[v] as? [String: Any] else { continue }
                var r = Req(method: v.uppercased(), name: op["summary"] as? String ?? path, host: host, path: path)
                r.params = (op["parameters"] as? [[String: Any]] ?? []).filter { $0["in"] as? String == "query" }.map { Param(key: $0["name"] as? String ?? "") }
                add((op["tags"] as? [String])?.first ?? "未分组", r) }
        }
    } else { throw ImportError("无法识别“\(file.lastPathComponent)”。\n目前支持 Postman 和 Swagger / OpenAPI 导出的 JSON 文件。") }
    let vars = (o["variable"] as? [[String: Any]] ?? []).map { Param(key: $0["key"] as? String ?? "", value: $0["value"] as? String ?? "") }
    return (name, order.map { Folder(name: $0, reqs: map[$0] ?? []) }, vars.isEmpty ? [] : [Env(name: "默认", vars: vars)])
}

extension Model {
    func load(_ url: URL) {
        do {
            if let p = projects.first(where: { $0.source == url }) { switchTo(p.id); return }
            let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            let (name, folders, envs) = try isDir ? readBruno(url) : readJSON(url)
            let p = Project(name: name, workspace: workspace, folders: folders, source: url, envs: envs, env: envs.count == 1 ? envs[0].id : nil)
            projects.append(p); switchTo(p.id)
        } catch {
            tell("无法打开", error.localizedDescription)
        }
    }
    func pickProjectFolder() {
        let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.prompt = "打开"; p.message = "请选择 Bruno 项目文件夹"
        p.directoryURL = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Documents/bruno")
        if p.runModal() == .OK, let u = p.url { load(u) }
    }
    func pickImportFile() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.json]; p.prompt = "导入"; p.message = "请选择 Postman 或 Swagger 导出的 JSON 文件"
        if p.runModal() == .OK, let u = p.url { load(u) }
    }
}
