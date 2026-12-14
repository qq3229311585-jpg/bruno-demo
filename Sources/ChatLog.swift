import Foundation

// 所有聊天的完整记录：一天一个文件，只往后加，从不删改。压缩、清屏、删除请求都不影响它

/// 一问一答算一条
struct Round: Codable { var time: Date, project: String, request: String, requestID: UUID, ask: String, answer: String }

func stamp(_ d: Date) -> String { let f = DateFormatter(); f.locale = Locale(identifier: "zh_CN"); f.dateFormat = "yyyy-MM-dd HH:mm"; return f.string(from: d) }

/// 屏幕上看的时间，尽量短
func shortTime(_ d: Date) -> String {
    let f = DateFormatter(), c = Calendar.current; f.locale = Locale(identifier: "zh_CN")
    f.dateFormat = c.isDateInToday(d) ? "HH:mm" : c.isDateInYesterday(d) ? "'昨天' HH:mm" : c.isDate(d, equalTo: .now, toGranularity: .year) ? "M 月 d 日 HH:mm" : "yyyy 年 M 月 d 日 HH:mm"
    return f.string(from: d)
}

enum ChatLog {
    @MainActor static var dir: URL { Model.file.deletingLastPathComponent().appending(path: "聊天记录") }
    private static func day(_ d: Date) -> String { String(stamp(d).prefix(10)) }

    @MainActor static func add(_ r: Round) { write([r], to: dir.appending(path: day(r.time) + ".jsonl")) }
    private static func write(_ rs: [Round], to file: URL) {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601
        let d = rs.reduce(into: Data()) { if let x = try? e.encode($1) { $0 += x; $0.append(0x0A) } }
        let path = file.path(percentEncoded: false)
        if !FileManager.default.fileExists(atPath: path) {
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            FileManager.default.createFile(atPath: path, contents: nil, attributes: [.posixPermissions: 0o600])
        }
        guard let h = try? FileHandle(forWritingTo: file) else { return }
        defer { try? h.close() }
        _ = try? h.seekToEnd(); try? h.write(contentsOf: d)
    }
    private static func read(_ file: URL) -> [Round] {
        guard let d = try? Data(contentsOf: file) else { return [] }
        let j = JSONDecoder(); j.dateDecodingStrategy = .iso8601
        return d.split(separator: 0x0A).compactMap { try? j.decode(Round.self, from: Data($0)) }   // 坏了一行也只少那一行
    }
    /// 有哪些天，从早到晚
    static func days(_ dir: URL) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: dir.path(percentEncoded: false))) ?? []).filter { $0.hasSuffix(".jsonl") }.map { String($0.dropLast(6)) }.sorted() }
    /// 只读日期范围内的那几天
    static func all(_ dir: URL, from: String = "", to: String = "9") -> [Round] { days(dir).filter { $0 >= from && $0 <= to }.flatMap { read(dir.appending(path: $0 + ".jsonl")) } }

    /// 以前全在一个文件里，拆成一天一个；原来那份改名留着
    @MainActor static func splitOld() {
        let old = Model.file.deletingLastPathComponent().appending(path: "chat-log.jsonl"), f = FileManager.default
        guard f.fileExists(atPath: old.path(percentEncoded: false)), !f.fileExists(atPath: dir.path(percentEncoded: false)) else { return }
        for (d, rs) in Dictionary(grouping: read(old), by: { day($0.time) }) { write(rs, to: dir.appending(path: d + ".jsonl")) }
        try? f.moveItem(at: old, to: old.deletingLastPathComponent().appending(path: "chat-log-拆分前备份.jsonl"))
    }

    /// 给 AI 用的查找工具
    static var tool: [String: Any] { ["type": "function", "function": [
        "name": "search_chats",
        "description": "在用户和你的全部聊天记录里查找，包括已经压缩掉的、清屏清掉的、以前的、其他请求里的。记录按天保存，知道大概哪天就填 from 和 to。用户提到以前聊过的事，而当前对话和摘要里没有时用它。",
        "parameters": ["type": "object", "properties": [
            "keywords": ["type": "string", "description": "关键词，多个用空格隔开，命中越多排越前。留空就按时间列出最近的"],
            "request": ["type": "string", "description": "只找某个请求里的，填请求名字的一部分"],
            "only_current": ["type": "boolean", "description": "只找当前这个请求里的"],
            "from": ["type": "string", "description": "从哪天开始，格式 2026-12-14"],
            "to": ["type": "string", "description": "到哪天为止（包含那天），格式 2026-12-14"],
            "limit": ["type": "integer", "description": "最多几条，默认 8，最多 20"],
        ] as [String: Any]] as [String: Any],
    ] as [String: Any]] }

    static func search(_ dir: URL, _ args: String, current: UUID) -> String {
        let a = (try? JSONSerialization.jsonObject(with: Data(args.utf8))) as? [String: Any] ?? [:]
        func date(_ k: String) -> String? { (a[k] as? String).map { String($0.prefix(10)) }.flatMap { $0.count == 10 ? $0 : nil } }
        let have = days(dir)
        guard !have.isEmpty else { return "还没有任何聊天记录。" }
        var xs = all(dir, from: date("from") ?? "", to: date("to") ?? "9")
        if a["only_current"] as? Bool == true { xs = xs.filter { $0.requestID == current } }
        if let n = a["request"] as? String, !n.isEmpty { xs = xs.filter { $0.request.localizedCaseInsensitiveContains(n) } }
        let words = (a["keywords"] as? String ?? "").split(whereSeparator: { $0.isWhitespace || "，,、".contains($0) }).map(String.init)
        var hits = xs.map { r in (r, words.filter { r.ask.localizedCaseInsensitiveContains($0) || r.answer.localizedCaseInsensitiveContains($0) }.count) }
        if !words.isEmpty { hits = hits.filter { $0.1 > 0 } }
        hits.sort { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.time > $1.0.time }
        guard !hits.isEmpty else { return "没有找到。有记录的日子：\(have.suffix(30).joined(separator: "、"))。可以换个词，或者换日期再找。" }
        let n = min(max(a["limit"] as? Int ?? 8, 1), 20)
        return "找到 \(hits.count) 条\(hits.count > n ? "，先给前 \(n) 条" : "")：\n\n" + hits.prefix(n).map { r, _ in
            "[\(stamp(r.time))] 项目 \(r.project)，请求 \(r.request)\n用户：\(masked(r.ask, limit: 800))\n你：\(masked(r.answer, limit: 1500))"
        }.joined(separator: "\n\n")
    }
}
