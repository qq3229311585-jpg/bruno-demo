import SwiftUI

// AI 面板：把当前请求和返回的内容（打码后）交给 AI，回答里要改的地方先列出来，点了才改

/// AI 建议改的一处：先给人看，点了才改
struct Change: Identifiable, Codable {
    enum Kind: String, Codable { case param, header, method, path, body }
    var id = UUID(); let kind: Kind, name: String, from: String?, to: String?   // to 为空表示去掉
}
struct Say: Identifiable, Codable {
    var id = UUID()
    var mine = false
    var time: Date? = Date()
    var raw = ""                  // AI 的原话，接着聊时要带上
    var text = ""
    var code: String?             // 只有旧对话里有：那时代码统一放在最后
    var parts: [Part]?            // 文字和代码按 AI 说的顺序排
    var note: String?             // 中间的一行小字，比如“已压缩”
    var changes: [Change] = []
    var before: Req?              // 有值就是已经改上了，留着用来撤销
    var retry: String?            // 出错了，点一下重问
    enum CodingKeys: CodingKey { case id, mine, time, raw, text, code, parts, note, changes, retry }   // before 里有认证内容，不存盘
    var shown: [Part] {
        if let parts { return parts.flatMap { $0.code || $0.kind != nil ? [$0] : blocks($0.text, done: true) } }   // 旧对话也按格式显示
        if raw.contains("```"), retry == nil { return split(raw, Req(), done: true).0 }   // 旧对话也按原来的顺序重排
        return (text.isEmpty ? [] : blocks(text, done: true)) + (code.map { [Part(code: true, text: $0)] } ?? [])
    }
    mutating func add(_ t: String) { parts = (parts ?? []) + [Part(text: t)] }
}
struct Part: Codable, Equatable { var code = false, lang = "", text = "", kind: String? = nil }   // kind：h 标题、li 列表项、quote 引用、table 表格、rule 分隔线
/// 较早的对话压缩成的一段摘要。屏幕上的对话不受影响，只是发给 AI 时用摘要代替
struct Memo: Codable { var text = "", upto: UUID? }   // upto：摘要包含到哪一句
struct Talk: Codable { var says: [Say], memo: Memo }

private let rules = """
你是 API 调试工具 Bruno Demo 里的助手，用户多半是正在学后端的初学者，用的是 Mac，给命令时用 macOS 终端的写法（比如查端口用 lsof -i :8080），不要给 Windows 命令。
说话规则：用中文，先说结论，口语化，不用表情；没有把握就直说，不编造。界面能显示 Markdown，重点可以加粗，真有好几步或要对比时才用列表、表格。
你看得到用户屏幕上的几乎所有东西：整个项目的文件夹和请求、打开的标签、环境变量、当前请求的全部内容、返回内容、响应头和耗时。“***”是隐藏掉的敏感内容，不要追问也不要写进改动里。你不能替用户发请求，也看不到他的后端代码。
用户每句话前面的方括号是他说话的时间，你回答时不要写时间标记。你们的全部聊天都有完整记录，提到以前聊过的事而眼前没有时，用 search_chats 去查，查不到就直说，不要凭印象编。
change 只能改当前请求；要改别的请求，就告诉用户先点开哪一个。
需要改请求时，先用一句话说改什么，再另起一行给一个代码块，语言写 change，内容是 JSON，只写要改的字段：
```change
{"params": {"page": "1", "不要的参数": null}, "headers": {"X-Test": "1"}, "method": "POST", "path": "/emps", "body": {"name": "张三"}}
```
params、headers 里值为 null 表示去掉。body 写完整的新内容。一次回答最多一个 change。用户只是提问时不要给 change。
小卡片：解释一次返回、列步骤、列字段、比较数字时，可以在回答最前面给一个 card 代码块（JSON {"blocks":[零件...]}），一次最多一张，最多 5 个零件。卡片里只放数据，解释写在卡片外。零件：
{"caption":"小标题","tone":"ok|warn|bad|info","right":"GET /emps"} 第一个零件，说明这是什么卡；有清单时可加 "count":true
{"status":401} 说一次返回时紧跟 caption，写真实状态码，连不上写 0，程序会自动显示是谁的问题。这种卡只用 caption、status、divider、stats 四个
{"big":"1.28","note":"秒","tone":"warn"} 要突出的数字
{"title":"慢在后端","tone":"warn"} 结论，8 个字以内
{"stats":[["耗时","13","ms"],["大小","303","B"]]} 2 到 4 项
{"divider":true}
{"check":["登录拿 token","填进请求头"]} 用户要做的步骤，每项 10 个字以内
{"table":{"head":["字段","类型","是否必填"],"rows":[["name","字符串","必填"]]}}
{"bars":[["等待后端",1.12,"1.12 s","warn"]]} 标签、数值、显示文字、可选颜色
{"actions":[{"label":"打开请求头","do":"tab:请求头"},{"label":"发送","do":"send","primary":true}]} 最多两个，do 只能是 tab:参数、tab:请求体、tab:请求头、tab:认证、send
一两句话能说清、讲概念、写代码、闲聊都不用卡片。数字只写真实数据。
写测试时给一个 js 代码块，用 Bruno 的写法：test("名称", () => { expect(res.status).to.equal(200); })，响应内容在 res.body。
"""

/// 把 AI 的原话按顺序拆成文字和代码，再挑出要改的地方。还没说完时也能拆
func split(_ raw: String, _ r: Req, done: Bool) -> ([Part], [Change]) {
    var out: [Part] = [], changes: [Change] = [], odd = false
    func say(_ t: String) {
        var t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        while t.hasSuffix("`"), !done { t.removeLast() }
        guard !t.isEmpty else { return }
        if let l = out.last, !l.code, l.kind == nil { out[out.count - 1].text += "\n" + t } else { out.append(Part(text: t)) }   // 中间的改动被拿走后，前后两段接起来
    }
    let pieces = raw.components(separatedBy: "```")
    for (i, part) in pieces.enumerated() {
        if i % 2 == 0 { say(part); continue }
        let nl = part.firstIndex(of: "\n"), lang = part[..<(nl ?? part.endIndex)].trimmingCharacters(in: .whitespaces)
        guard let nl else { if done { say(part) }; continue }
        let body = String(part[part.index(after: nl)...]).trimmingCharacters(in: .newlines)
        if lang == "card" { if !body.isEmpty { out.append(Part(text: body, kind: "card")) }; continue }   // 没写完也先放出来，已写完的零件一个个出
        if lang != "change" { if !body.isEmpty { out.append(Part(code: true, lang: lang, text: body)) }; continue }
        guard done else { continue }
        guard case .o(let kv)? = JSONReader.parse(Data(body.utf8)) else { odd = true; continue }
        for (k, v) in kv {
            func str(_ j: J) -> String? { switch j { case .s(let x): x; case .lit("null"): nil; case .lit(let x): x; default: compact(j) } }
            func each(_ kind: Change.Kind, _ now: [Param]) {
                guard case .o(let xs) = v else { return }
                for (n, j) in xs {
                    let old = now.first { $0.key.lowercased() == n.lowercased() && $0.on }?.value, new = str(j)
                    if new?.contains("***") == true { odd = true } else if old != new { changes.append(Change(kind: kind, name: n, from: isSecret(n) && old != nil ? "***" : old, to: new)) }
                }
            }
            switch k {
            case "params": each(.param, r.params)
            case "headers": each(.header, r.headers)
            case "method": if let m = str(v)?.uppercased(), ["GET", "POST", "PUT", "DELETE", "PATCH", "HEAD", "OPTIONS"].contains(m), m != r.method { changes.append(Change(kind: .method, name: "方式", from: r.method, to: m)) }
            case "path": if let p = str(v), p.hasPrefix("/"), !p.contains("?"), p != r.path { changes.append(Change(kind: .path, name: "路径", from: r.path, to: p)) }
            case "body":
                let t: String? = if case .s(let x) = v { x } else if case .lit("null") = v { "" } else { plain(jsonLines(v)) }
                if let t { if t.contains("***") { odd = true } else if t != r.body { changes.append(Change(kind: .body, name: "请求体", from: nil, to: t)) } }
            default: break
            }
        }
    }
    if odd { say("有一处修改无法自动应用，请手动修改。") }
    let n = out.count
    return (out.enumerated().flatMap { i, p in p.code || p.kind != nil ? [p] : blocks(p.text, done: done || i < n - 1) }, changes)
}

/// 日志之类的长文：超过 5 万字就把重复的段落合成一条（比如同一个报错堆栈刷了上百次），再把特别长的一行（依赖路径）砍短。
/// 只用在发给 AI 的那一份上，聊天框和本地记录里的原文不动
func slim(_ t: String) -> String {
    guard t.utf8.count > 50_000 else { return t }
    // 一段 = 一行不缩进的开头 + 后面缩进的续行（堆栈里的 at ... 和 ... N more）
    var blocks: [[Substring]] = []
    for line in t.split(separator: "\n", omittingEmptySubsequences: false) {
        if let c = line.first, c == " " || c == "\t", !blocks.isEmpty { blocks[blocks.count - 1].append(line) } else { blocks.append([line]) }
    }
    // 数字不算（时间、毫秒数、端口每次都不一样），其余一样就当是同一段
    func key(_ b: [Substring]) -> String { String(b.joined(separator: "\n").map { $0.isNumber ? "#" : $0 }) }
    var count: [String: Int] = [:]
    for b in blocks { let k = key(b); if k.count >= 12 { count[k, default: 0] += 1 } }
    var seen = Set<String>(), out: [String] = []
    for b in blocks {
        let k = key(b)
        if k.count >= 12 {
            if !seen.insert(k).inserted { continue }
            out.append(contentsOf: b.map(clip))
            if let n = count[k], n > 1 { out.append("（上面这段一共出现了 \(n) 次，重复的已合并）") }
        } else { out.append(contentsOf: b.map(clip)) }
    }
    let r = out.joined(separator: "\n")
    return "（这段是整段粘贴的日志，已自动合并重复的段落：原来 \(t.count.formatted()) 字，现在 \(r.count.formatted()) 字）\n" + r
}
private func clip(_ l: Substring) -> String { l.count > 1500 ? String(l.prefix(400)) + "……（这一行共 \(l.count.formatted()) 字，中间省略）" : String(l) }

/// 太长就留开头和结尾，中间换成一行说明；AI 看得懂发生了什么，对话也接得上
func squeeze(_ t: String, _ cap: Int) -> String {
    guard t.utf8.count > cap, t.count > cap else { return t }
    let head = cap * 6 / 10, tail = cap - head
    return String(t.prefix(head)) + "\n……（中间省略 \((t.count - cap).formatted()) 字）……\n" + String(t.suffix(tail))
}

extension Model {
    func askAI(_ text: String) {
        guard let id = active, thinking == nil else { return }
        finishTyping(id)
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines); guard !q.isEmpty else { return }
        guard let key = aiKey else { aiSetup = true; return }
        chats[id, default: []].append(Say(mine: true, raw: q, text: q)); answer(id, key)
    }
    func retryAI(_ say: UUID, _ id: UUID) {
        guard thinking == nil, let key = aiKey else { aiSetup = aiKey == nil; return }
        chats[id]?.removeAll { $0.id == say }; answer(id, key)
    }
    func stopAI() { if let t = thinking { finishTyping(t) }; aiJob?.cancel(); aiJob = nil; thinking = nil }
    func typing(_ id: UUID) -> Bool { chats[id]?.last.flatMap { typists[$0.id]?.active } ?? false }
    func finishTyping(_ id: UUID) { for s in chats[id] ?? [] { typists.removeValue(forKey: s.id)?.flush() }; objectWillChange.send() }
    private func answer(_ id: UUID, _ key: String) {
        guard let r = req(id) else { return }
        let memo = memos[id]?.text ?? ""
        var msgs: [[String: Any]] = [["role": "system", "content": rules + "\n\n现在是 \(stamp(.now))。\n\n" + screen(r, id) + (memo.isEmpty ? "" : "\n\n【更早的对话摘要】\n" + memo)]]
        let said = fresh(id), newest = said.lastIndex { $0.mine }
        // 很长的话（粘贴的日志之类）发给 AI 时留头留尾：最新这句留得多，要正经分析；更早的少留，AI 记得有这回事就够了
        msgs += said.enumerated().map { i, x in ["role": x.mine ? "user" : "assistant", "content": (x.mine ? x.time.map { "[\(stamp($0))] " } ?? "" : "") + squeeze(slim(x.raw), i == newest ? 100_000 : x.mine ? 3_000 : 6_000) + (x.before != nil ? "\n（用户已采用这个改动）" : "")] }
        // 篇幅要求贴在最新一句问话后面，模型对最近的话最听；只发给 AI，界面和记录里看不到
        if let k = msgs.lastIndex(where: { $0["role"] as? String == "user" }), let c = msgs[k]["content"] as? String {
            msgs[k]["content"] = c + "\n\n（回答要求：正文 150 字以内，先说结论；不复述卡片和修改里已有的内容，不讲你是怎么做的；拿不准的地方合成一句；没让你写测试就不写测试代码。我说“详细”时不受这个限制。）"
        }
        let ask = chats[id]?.last { $0.mine }?.raw ?? "", place = project.name, file = ChatLog.dir
        var say = Say(); let sid = say.id
        thinking = id; aiDoing = "想一下"
        /// 不管说完、出错还是中途停下，都记一条
        func log() { if !say.raw.isEmpty { ChatLog.add(Round(time: chats[id]?.last { $0.mine }?.time ?? .now, project: place, request: r.name, requestID: id, ask: ask, answer: say.raw)) } }
        let typist = Typist(); typists[sid] = typist
        func put(_ s: Say, done: Bool = false) { typist.update(s.parts ?? [], done: done); guard chats[id] != nil else { return }; if let i = chats[id]!.firstIndex(where: { $0.id == sid }) { chats[id]![i] = s } else { chats[id]!.append(s) } }
        aiJob = Task {
            defer { log() }
            do {
                var last = Date.distantPast
                rounds: for turn in 0..<5 {   // 最多连着查几次，免得没完没了
                    var said = "", next: ([ToolCall], String)?
                    for try await piece in streamAI(msgs, key, tools: turn < 4 ? [ChatLog.tool] : []) {
                        if Task.isCancelled { return }
                        switch piece {
                        case .calls(let c, let t): next = (c, t)
                        case .text(let t):
                            said += t; say.raw += t
                            guard Date().timeIntervalSince(last) > 0.04 else { continue }   // 攒一下再刷新，免得太频繁
                            last = .now; say.parts = cardGate(split(say.raw, r, done: false).0, id, final: false)
                            if say.parts?.isEmpty == false { put(say) }
                        }
                    }
                    guard let (calls, thought) = next else { break rounds }
                    if !say.raw.isEmpty { say.raw += "\n" }
                    var mine: [String: Any] = ["role": "assistant", "content": said, "tool_calls": calls.map { ["id": $0.id, "type": "function", "function": ["name": $0.name, "arguments": $0.args]] as [String: Any] }]
                    if !thought.isEmpty { mine["reasoning_content"] = thought }
                    msgs.append(mine); aiDoing = "查询聊天记录"
                    for c in calls {
                        let out = c.name == "search_chats" ? await Task.detached { ChatLog.search(file, c.args, current: id) }.value : "没有这个工具。"
                        msgs.append(["role": "tool", "tool_call_id": c.id, "content": out])
                    }
                    if Task.isCancelled { return }
                }
                if Task.isCancelled { return }
                let (all, cs) = split(say.raw, req(id) ?? r, done: true), ps = cardGate(all, id, final: true); say.parts = ps; say.changes = cs
                if ps.isEmpty, cs.isEmpty { say.add("未收到回复内容。"); say.retry = "重试" }
                put(say, done: true)
            } catch {
                if Task.isCancelled || error is CancellationError { return }
                let p = aiProblem(error)
                if p.title == "访问密码错误" { aiKey = nil; aiSetup = true }
                say.add(p.title + "。" + p.hint); say.retry = "重试"; put(say, done: true)
            }
            thinking = nil; aiJob = nil
            compress(id)
        }
    }

    // MARK: 压缩较早的对话

    static let keep = 5   // 自动压缩时，最近几轮原样保留；手动 /compact 只留最后一轮
    static let bigAsk = 24_000   // 一句话超过这么多字节就算特别长
    static var limit: Int { let n = UserDefaults.standard.integer(forKey: "ailimit"); return n > 0 ? n : 16_000 }            // 还没压缩的对话超过这么多字就压缩
    /// 还没被摘要包含的对话
    private func fresh(_ id: UUID) -> [Say] {
        let all = chats[id] ?? []
        let from = memos[id]?.upto.flatMap { u in all.firstIndex { $0.id == u } }.map { $0 + 1 } ?? 0
        return all[from...].filter { $0.retry == nil && !$0.raw.isEmpty }
    }
    /// 在后台做，不耽误接着聊；没成功就保持原样，下次再试
    func compress(_ id: UUID, now manual: Bool = false) {
        guard compressing == nil, thinking != id, let key = aiKey else { return }
        let now = fresh(id), asks = now.indices.filter { now[$0].mine }
        // 有一句特别长的（比如整段粘贴的日志）：答完马上压，连它这一轮一起并进摘要，不等下一句；平常攒够轮数才压，留最近 5 轮
        let bigAt = manual ? nil : now.lastIndex { $0.raw.utf8.count > Self.bigAsk }, bigNow = bigAt != nil
        let cut: Int
        if manual {
            guard asks.count > 1 else { note(id, "内容较少，无需压缩"); return }
            cut = asks[asks.count - 1]
        } else if let bigAt {
            cut = asks.first { $0 > bigAt } ?? now.count
        } else {
            guard asks.count >= Self.keep + 3, now.reduce(0, { $0 + $1.raw.count }) > Self.limit else { return }   // 攒够几轮再压，不要每句都压
            cut = asks[asks.count - Self.keep]
        }
        let old = now[..<cut], tip = manual ? note(id, "正在压缩") : nil
        guard let end = old.last?.id else { return }
        let before = memos[id]?.text ?? ""
        let text = (before.isEmpty ? "" : "之前的摘要：\n\(before)\n\n") + "新的对话：\n" + old.map { ($0.mine ? "\($0.time.map { "[\(stamp($0))] " } ?? "")用户：" : "助手：") + squeeze(slim($0.raw), 6_000) + ($0.before != nil ? "（用户已采用这个改动）" : "") }.joined(separator: "\n\n")
        compressing = id
        Task {
            defer { compressing = nil }
            var out = ""
            do {
                for try await p in streamAI([["role": "system", "content": "把下面的对话整理成一段给助手自己看的摘要，用中文，600 字以内。要留下：用户想做什么、已经确认的事实和具体数值（地址、参数、字段名、报错原文）、已经采用的改动、用户的要求和喜好、还没解决的问题。重要的事注明是哪天说的。去掉寒暄和重复。有之前的摘要就合并成一份。只输出摘要。"], ["role": "user", "content": text]], key) { if case .text(let t) = p { out += t } }
            } catch { if let tip { note(id, "压缩失败：" + aiProblem(error).title, tip) }; return }   // 自动的没成就保持原样，下次再试
            out = out.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !out.isEmpty, chats[id]?.contains(where: { $0.id == end }) == true else { if let tip { note(id, "压缩失败，请重试", tip) }; return }
            memos[id] = Memo(text: out, upto: end)
            // 完整的话已经按天存在聊天记录里，AI 也能用 search_chats 查；聊天框里不用再留着，越留越卡。
            // 因为太长而压的那次，刚答完的这一轮先留在屏幕上（AI 那边已经当摘要用了），下次再压时一起拿掉
            let mark = "较早的 ", lastAsk = old.lastIndex { $0.mine }
            let stop = (bigNow && lastAsk != nil) ? old[lastAsk!].id : end
            if var list = chats[id], let at = list.firstIndex(where: { $0.id == stop }) {
                list.removeSubrange(0..<(stop == end ? at + 1 : at))
                list.removeAll { $0.id == tip || $0.note?.hasPrefix(mark) == true }
                chats[id] = list
            }
            chats[id]?.insert(Say(note: mark + "\(old.count { $0.mine }) 轮对话已压缩，要点已保留；完整内容在聊天记录里"), at: 0)
        }
    }
    /// 在对话里放一行小字；给了 old 就改那一行
    @discardableResult private func note(_ id: UUID, _ t: String, _ old: UUID? = nil) -> UUID {
        if let old, let i = chats[id]?.firstIndex(where: { $0.id == old }) { chats[id]![i].note = t; return old }
        let s = Say(note: t); chats[id, default: []].append(s); return s.id
    }
    func run(_ c: Slash, _ id: UUID) {
        switch c {
        case .clear: if thinking == id { stopAI() }; finishTyping(id); forget(id)   // 屏幕干净了，AI 也从头开始；按天存的记录不动
        case .compact: if thinking != id { compress(id, now: true) }
        }
    }

    // MARK: 让 AI 看到屏幕上的东西

    /// 认证内容一律不发；名字像密码、token 的，和长得像 token 的值都打码
    private func screen(_ r: Req, _ id: UUID) -> String {
        func value(_ p: Param, _ n: Int) -> String { isSecret(p.key) ? "***" : masked(p.value, limit: n) }
        func list(_ ps: [Param]) -> String { ps.filter { !$0.key.isEmpty }.map { "  \($0.key) = \(value($0, 500))\($0.on ? "" : "（已停用）")" }.joined(separator: "\n") }
        func address(_ r: Req) -> String {
            let q = r.params.filter { $0.on && !$0.key.isEmpty }.map { "\($0.key)=\(value($0, 60))" }
            return "\(r.method) " + (r.host + r.path).replacingOccurrences(of: #"//[^/@]*@"#, with: "//***@", options: .regularExpression) + (q.isEmpty ? "" : "?" + q.joined(separator: "&"))
        }
        func body(_ r: Req, _ n: Int) -> String? { r.kind == .form ? (r.form.isEmpty ? nil : "表单：\n" + list(r.form)) : r.body.isEmpty ? nil : "请求体（\(r.kind.rawValue)）：\n" + masked(r.body, limit: n) }
        func back(_ x: Result, _ n: Int) -> String { "状态 \(x.status)，耗时 \(x.time)，大小 \(x.size)\n" + (x.image != nil ? "（图片）" : x.data.isEmpty ? "（没有内容）" : masked(String(decoding: x.data.prefix(400_000), as: UTF8.self), limit: n)) }

        var o = ["【现在打开的请求】\(r.name)" + (saved(id) == nil ? "（新建的，还没保存）" : dirty(id) ? "（改过，还没保存）" : ""), address(r)]
        if !r.params.isEmpty { o.append("参数：\n" + list(r.params)) }
        if !r.headers.isEmpty { o.append("请求头：\n" + list(r.headers)) }
        o.append("认证：\(r.auth.kind.rawValue)\(r.auth.kind == .none ? "" : "（内容已隐藏）")")
        if let b = body(r, 8000) { o.append(b) }
        if !r.note.isEmpty { o.append("说明：\n" + masked(r.note, limit: 2000)) }
        if let e = errors[id] { o.append("最近一次没发成功：\(e.title)。\(e.hint)") }
        if let x = results[id] {
            o.append((errors[id] == nil ? "最近一次返回：" : "再上一次返回：") + back(x, 20_000))
            if !x.headers.isEmpty { o.append("响应头：\n" + x.headers.map { "  \($0.0): \(isSecret($0.0) ? "***" : masked($0.1, limit: 300))" }.joined(separator: "\n")) }
            let t = x.steps.filter { !$0.0.hasPrefix(" ") }
            if !t.isEmpty { o.append("时间线：" + t.map { "\($0.0) \(masked($0.1, limit: 300))" }.joined(separator: "，")) }
        } else if errors[id] == nil { o.append("这个请求还没有发送过。") }

        // 整个项目
        var p = ["【项目】\(project.name)"], size = 0
        for f in project.folders {
            p.append("文件夹 \(f.name)（\(f.reqs.count) 个）")
            for q in f.reqs where size < 12_000 {
                var l = "  \(q.name)：\(address(q))" + (q.id == id ? "（就是当前这个）" : "")
                if q.id != id, q.sendsBody, let b = body(q, 400) { l += "\n    " + b.replacingOccurrences(of: "\n", with: "\n    ") }
                size += l.count; p.append(l)
            }
        }
        if size >= 12_000 { p.append("……请求太多，后面的省略了") }
        o.append(p.joined(separator: "\n"))
        let open = tabs.compactMap { req($0)?.name }
        if open.count > 1 { o.append("打开的标签：" + open.joined(separator: "、")) }
        if project.envs.isEmpty { o.append("环境：还没有建") } else {
            o.append("【环境】现在用的：\(env?.name ?? "没选")\n" + project.envs.map { "\($0.name)：\n" + list($0.vars) }.joined(separator: "\n"))
        }
        // 其他标签最近的返回，让它能对照着看
        let others = tabs.filter { $0 != id }.compactMap { i -> String? in
            guard let q = req(i) else { return nil }
            if let e = errors[i] { return "\(q.name)：没发成功，\(e.title)" }
            return results[i].map { "\(q.name)：" + back($0, 1500) }
        }.prefix(6)
        if !others.isEmpty { o.append("【其他标签最近的返回】\n" + others.joined(separator: "\n\n")) }
        return o.joined(separator: "\n\n")
    }
    func apply(_ say: UUID, _ id: UUID) {
        guard let i = chats[id]?.firstIndex(where: { $0.id == say }), let r = req(id) else { return }
        if let old = chats[id]![i].before {
            update(id) { $0.params = old.params; $0.headers = old.headers; $0.method = old.method; $0.path = old.path; $0.body = old.body; $0.kind = old.kind }
            chats[id]![i].before = nil; return
        }
        chats[id]![i].before = r
        let cs = chats[id]![i].changes
        func set(_ ps: inout [Param], _ c: Change) {
            let k = ps.firstIndex { $0.key.lowercased() == c.name.lowercased() }
            if let to = c.to { if let k { ps[k].value = to; ps[k].on = true } else { ps.append(Param(key: c.name, value: to)) } } else if let k { ps.remove(at: k) }
        }
        update(id) { r in for c in cs {
            switch c.kind {
            case .param: set(&r.params, c)
            case .header: set(&r.headers, c)
            case .method: r.method = c.to ?? r.method
            case .path: r.path = c.to ?? r.path
            case .body: r.body = c.to ?? ""; r.kind = JSONReader.parse(Data(r.body.utf8)) != nil || r.body.isEmpty ? .json : .text
            }
        } }
    }
}

/// 两块液态玻璃：上面是对话，下面是输入框。没聊的时候只有输入框
struct AIPanel: View {
    @EnvironmentObject var m: Model
    let room: CGFloat                           // 整个面板最多能多高
    @State private var text = ""
    @State private var askH: CGFloat = 44
    @State private var pick = 0                 // 斜杠命令选到第几个
    @State private var focus = 0
    @Namespace private var ns
    private func go(_ id: UUID) {
        if let c = cmds.indices.contains(pick) ? cmds[pick] : cmds.first { run(c, id); return }
        guard m.thinking == nil, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        m.askAI(text); text = ""; focus += 1
    }
    private var cmds: [Slash] { Slash.match(text) }
    private func run(_ c: Slash, _ id: UUID) { text = ""; m.run(c, id); focus += 1 }

    var body: some View {
        let id = m.active ?? UUID(), says = m.chats[id] ?? [], setup = m.aiSetup || m.aiKey == nil, r = m.req(id)
        GlassEffectContainer(spacing: 6) {
            VStack(spacing: 10) {
                if setup { Connect().padding(.top, 14).modifier(Sheet(id: "talk", ns: ns)) }
                else if !says.isEmpty, let r {
                    // 每点开一次、每换一个请求都是全新的一块：位置和高度从头算，不会带着上一次的旧状态
                    TalkView(r: r, says: says, room: room - 10 - askH) { focus += 1 }.id("\(r.id) \(m.aiOpens)").transition(.identity).modifier(Sheet(id: "talk", ns: ns))
                }
                if !setup { composer(id, says, r) }
            }
        }
        .overlay(alignment: says.isEmpty ? .top : .bottom) {   // 有对话时往上弹，没对话时上面没地方，往下弹
            if !cmds.isEmpty, !setup { SlashMenu(items: cmds, at: pick) { run($0, id) }.offset(y: says.isEmpty ? askH + 8 : -askH - 8).transition(.scale(scale: 0.9, anchor: says.isEmpty ? .top : .bottom).combined(with: .opacity)) }
        }
        .animation(.spring(duration: 0.25, bounce: 0.2), value: cmds).onChange(of: cmds) { pick = 0 }
        .animation(.spring(duration: 0.45, bounce: 0.2), value: says.isEmpty).animation(.spring(duration: 0.4, bounce: 0.16), value: says.count)
        .animation(.spring(duration: 0.4, bounce: 0.16), value: setup)
        .onAppear { focus += 1 }
    }
    private func composer(_ id: UUID, _ says: [Say], _ r: Req?) -> some View {
        let busy = m.thinking == id || m.typing(id), empty = text.trimmingCharacters(in: .whitespaces).isEmpty
        return HStack(alignment: .bottom, spacing: 6) {
            GrowField(text: $text, height: $askH, hint: r == nil ? "请先打开一个请求" : says.isEmpty ? "输入关于此请求的问题" : "继续提问", enabled: r != nil, focus: focus) { k in
                switch k {
                case .enter: go(id); return true
                case .tab: if let c = cmds.indices.contains(pick) ? cmds[pick] : nil { text = "/" + c.rawValue; return true }; return false
                case .up, .down: guard cmds.count > 1 else { return false }; pick = (pick + (k == .up ? cmds.count - 1 : 1)) % cmds.count; return true
                }
            }.frame(height: askH)
            Button { if busy { m.stopAI(); m.finishTyping(id) } else { go(id) } } label: { Image(systemName: busy ? "stop.fill" : "arrow.up").font(.system(size: 13, weight: .bold)).foregroundStyle(empty && !busy ? C.sub : C.btnText).frame(width: Size.outer, height: Size.outer).background(empty && !busy ? Color.primary.opacity(0.08) : C.btn, in: Circle()).contentShape(Circle()) }
                .buttonStyle(.plain).disabled(empty && !busy).padding(.bottom, 5).help(busy ? "停止" : "发送给 AI").accessibilityLabel(busy ? "停止" : "发送给 AI")
        }.padding(.leading, 18).padding(.trailing, 5).frame(height: askH)
        .glassEffect(.regular.tint(C.panel.opacity(0.35)).interactive(), in: RoundedRectangle(cornerRadius: 22, style: .continuous)).glassEffectID("ask", in: ns)
    }
}

/// 上面那块：一个请求的对话
private struct TalkView: View {
    @EnvironmentObject var m: Model
    let r: Req, says: [Say], room: CGFloat, restart: () -> Void
    @State private var height: CGFloat = 0      // 对话内容的高度
    @StateObject private var flow = Flow()      // 窗口现在的高度，平滑追上内容
    @State private var headH: CGFloat = 48
    @State private var pos = ScrollPosition(edge: .bottom)
    @State private var nudge = false
    @State private var follow = true            // 自己往上翻了就不再跟
    private var most: CGFloat { max(room - headH, 120) }   // 对话区最多能多高

    var body: some View {
        let busy = m.thinking == r.id || m.typing(r.id)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                MethodTag(method: r.method)
                Text(r.name).fontWeight(.semibold).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                IconButton(icon: "square.and.pencil", help: "新对话（/clear）") { m.run(.clear, r.id); restart() }.foregroundStyle(C.sub)
            }.frame(minHeight: 28).padding(.leading, 20).padding(.trailing, 12).padding(.top, 14).padding(.bottom, 6).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headH = $0 }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(Array(says.enumerated()), id: \.element.id) { i, s in if let n = s.note { Text(n).font(.system(size: 11)).foregroundStyle(C.sub).frame(maxWidth: .infinity) } else if s.mine { if let t = s.time, gap(says, i) { Text(shortTime(t)).font(.system(size: 11)).foregroundStyle(C.sub).frame(maxWidth: .infinity) }; mine(s) } else { Answer(s: s, id: r.id, dog: s.id == says.last?.id, busy: busy).transition(.identity) } }
                    if busy, says.last?.mine == true { Waiting(doing: m.aiDoing).transition(.identity) }
                }.padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 20).coordinateSpace(.named("chat"))
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { h in
                    if height == 0 { flow.jump(min(h, most)) }
                    height = h
                }
            }.scrollIndicators(.never).scrollBounceBehavior(.always).scrollPosition($pos).defaultScrollAnchor(.bottom, for: .initialOffset)
            .onScrollGeometryChange(for: [CGFloat].self) { [$0.contentOffset.y, $0.contentSize.height - $0.containerSize.height - $0.contentOffset.y] } action: { flow.moved(to: $1[0], left: $1[1]) }
            .onScrollPhaseChange { _, p in flow.held = p != .idle && p != .animating; if p == .interacting || p == .tracking { follow = false } }
            .modifier(FlowHeight(flow: flow))
            .task(id: "\(says.count) \(busy) \(busy ? 0 : height) \(most)") { await glide(r.id) }
            .task { try? await Task.sleep(for: .seconds(0.6)); flow.show() }   // 保底：不管前面顺不顺利，内容绝不会一直藏着
        }
    }
    /// 每一帧推一点点：窗口高度追内容，长到顶以后再跟着出字的那一行往上滑。
    /// 两样都带惯性，一行行收到也不会一顿一顿
    private func glide(_ id: UUID) async {
        if m.chats[id]?.last?.mine == true { follow = true }
        var last = Date()
        // 刚点开或刚换请求：直接停在最新一句，不要当着人的面滑过去
        while !Task.isCancelled, flow.opening {
            flow.jump(min(height, most)); flow.rest()
            let goal = max(height - most, 0)
            if abs(flow.offset - goal) > 1 { toEnd(goal) } else if height > 0 { flow.show() }
            try? await Task.sleep(for: .milliseconds(8))
        }
        flow.show(); last = .now
        while !Task.isCancelled {
            let busy = m.typing(id) || m.thinking == id
            let now = Date(), dt = min(now.timeIntervalSince(last), 0.05); last = now
            let offset = flow.offset, grown = flow.grow(to: min(height, most), dt)
            let goal = max(height - most, 0)
            if !follow, busy, !flow.held, abs(goal - offset) < 6 { follow = true }
            var still = true
            if flow.held { flow.rest() }   // 手指还在滑、或正在回弹：不跟着抢
            else if follow, !busy, abs(goal - offset) > 200 { toEnd(goal); flow.rest(); still = false }   // 没在出字却差很远：直接到底
            else if follow, abs(goal - offset) > 0.3 { still = false; pos.scrollTo(y: flow.slide(from: offset, to: goal, dt)) } else { flow.rest() }
            if !busy, grown, still { return }
            try? await Task.sleep(for: .milliseconds(grown && still ? 33 : 12))
        }
    }
    /// 同一个位置连发两次，系统会当成没变化而忽略；所以每次差一点点，直到真的到底
    private func toEnd(_ goal: CGFloat) { nudge.toggle(); pos.scrollTo(y: max(goal - (nudge ? 0.5 : 0), 0)) }
    /// 隔了 10 分钟以上再说话，才标一次时间
    private func gap(_ says: [Say], _ i: Int) -> Bool {
        guard let t = says[i].time else { return false }
        return says[..<i].last { $0.mine && $0.time != nil }?.time.map { t.timeIntervalSince($0) > 600 } ?? true
    }
    /// 长消息只露一小段，点“展开”才看全文。几十万字的粘贴更是收成一张小卡片，不点开就不排版，所以不卡
    private func mine(_ s: Say) -> some View {
        let t = s.text, info = Self.size(s)
        let bubble = RoundedRectangle(cornerRadius: 16, style: .continuous)
        let open = m.opened.contains(s.id)
        func toggle() { withAnimation(.snappy(duration: 0.25)) { if open { m.opened.remove(s.id) } else { m.opened.insert(s.id) } } }
        return Group {
            if info.huge {
                VStack(alignment: .leading, spacing: 8) {
                    Button(action: toggle) {
                        HStack(spacing: 8) {
                            Image(systemName: "doc.plaintext").font(.system(size: 14)).foregroundStyle(C.sub)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(info.first).lineLimit(1).font(.system(size: 13, weight: .medium))
                                Text(info.label).font(.system(size: 11)).foregroundStyle(C.sub)
                            }
                            Spacer(minLength: 12)
                            Text(open ? "收起" : "展开").font(.system(size: 12, weight: .semibold)).foregroundStyle(C.brand)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    if open { Blob(text: t).frame(height: 260).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous)) }
                }.frame(maxWidth: 300)
            } else if info.long {
                VStack(alignment: .leading, spacing: 4) {
                    Text(open ? t : info.head).textSelection(.enabled).lineLimit(open ? nil : 6)
                        .mask { if open { Rectangle() } else { LinearGradient(stops: [.init(color: .black, location: 0.6), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom) } }
                    Button(action: toggle) { Text(open ? "收起" : "展开").font(.system(size: 12, weight: .semibold)).foregroundStyle(C.brand) }.buttonStyle(.plain)
                }
            } else {
                Text(t).textSelection(.enabled)
            }
        }.padding(.horizontal, 13).padding(.vertical, 8).background(Color.primary.opacity(0.1), in: bubble).frame(maxWidth: .infinity, alignment: .trailing).padding(.leading, 40)
    }
    /// 每句话只量一次大小，免得对话每刷新一帧都把几十万字再数一遍
    private struct Size { var long = false, huge = false, head = "", first = "", label = "" }
    private static var sizes: [UUID: Size] = [:]
    private static func size(_ s: Say) -> Size {
        if let k = sizes[s.id] { return k }
        let t = s.text, n = t.utf8.count
        var k = Size()
        if n > 360 || t.prefix(400).filter({ $0 == "\n" }).count >= 6 {
            k.long = true; k.head = String(t.prefix(420))
            if n > 3000 {
                k.huge = true
                let lines = t.split(separator: "\n", omittingEmptySubsequences: false).count, chars = t.count
                let f = t.split(separator: "\n").first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.map { $0.trimmingCharacters(in: .whitespaces) } ?? "粘贴的内容"
                k.first = f.count > 28 ? String(f.prefix(28)) + "…" : f
                k.label = "\(lines.formatted()) 行 · " + (chars >= 10_000 ? String(format: "%.1f 万字", Double(chars) / 10_000) : "\(chars.formatted()) 字")
            }
        }
        sizes[s.id] = k; return k
    }
}
/// 展开后的长文：NSTextView 只排版看得到的那一段，几十万字也不卡
private struct Blob: NSViewRepresentable {
    let text: String
    func makeNSView(context: Context) -> NSScrollView {
        let sv = NSTextView.scrollableTextView(); sv.drawsBackground = false; sv.hasVerticalScroller = true
        if let tv = sv.documentView as? NSTextView {
            tv.isEditable = false; tv.isSelectable = true; tv.drawsBackground = false
            tv.font = NSFont(name: "JetBrains Mono", size: 11.5) ?? .monospacedSystemFont(ofSize: 11.5, weight: .regular); tv.textColor = .labelColor; tv.textContainerInset = NSSize(width: 4, height: 4)
            tv.layoutManager?.allowsNonContiguousLayout = true
            tv.string = text
        }
        return sv
    }
    func updateNSView(_ sv: NSScrollView, context: Context) {}
}
/// 带惯性地追目标，速度连续，不会过头
@MainActor final class Flow: ObservableObject {
    @Published private(set) var h: CGFloat = 1
    let edge = Edge()
    private(set) var offset: CGFloat = 0
    var held = false   // 正被手指带着走，或者松手后还在滑
    func moved(to y: CGFloat, left: CGFloat) {
        offset = y
        let t = min(max(y, 0) / 24, 1), b = min(max(left, 0) / 24, 1)
        if t != edge.top { edge.top = t }; if b != edge.bottom { edge.bottom = b }
    }
    private var vh = 0.0, vy = 0.0, y = 0.0
    private func damp(_ now: Double, _ goal: Double, _ v: inout Double, _ time: Double, _ dt: Double) -> Double {
        let w = 2 / time, x = w * dt, e = 1 / (1 + x + 0.48 * x * x + 0.235 * x * x * x), d = now - goal, t = (v + w * d) * dt
        v = (v - w * t) * e
        return goal + (d + t) * e
    }
    @Published private(set) var ready = false   // 位置摆好了才露出来
    private let opened = Date()
    /// 至少守 0.35 秒；对话很长、排版慢时，等真正停到底了才算完
    var opening: Bool { let t = Date().timeIntervalSince(opened); return t < 0.35 || (!ready && t < 3) }
    func show() { if !ready { ready = true } }
    func jump(_ to: CGFloat) { h = max(to, 1); vh = 0 }
    /// 返回是否已经到位
    func grow(to goal: CGFloat, _ dt: Double) -> Bool {
        guard abs(goal - h) > 0.3 || abs(vh) > 2 else { if h != goal { h = max(goal, 1) }; vh = 0; return true }
        h = max(damp(h, goal, &vh, 0.3, dt), 1); return false
    }
    func slide(from: CGFloat, to goal: CGFloat, _ dt: Double) -> CGFloat {
        if abs(y - from) > 3 { y = from }   // 中途自己滚过，从现在的位置接着来
        y = damp(y, goal, &vy, 0.4, dt); return y
    }
    func rest() { vy = 0 }
}
/// 上下两边该化开多少（0~1）。单独放，滑动时只重画这层遮罩
@MainActor final class Edge: ObservableObject { @Published var top: CGFloat = 0; @Published var bottom: CGFloat = 0 }
private struct EdgeMask: View {
    @ObservedObject var e: Edge
    private func fade(_ k: CGFloat) -> LinearGradient {
        LinearGradient(stops: [(0, 0), (0.2, 0.04), (0.45, 0.28), (0.7, 0.68), (0.88, 0.93), (1, 1)].map { .init(color: .black.opacity(1 - k * (1 - $0.1)), location: $0.0) }, startPoint: .top, endPoint: .bottom)
    }
    /// 滚出去的内容渐渐化开，不是一刀切；本来就到头的那边保持清楚
    var body: some View { VStack(spacing: 0) { fade(e.top).frame(height: 40); Rectangle(); fade(e.bottom).scaleEffect(y: -1).frame(height: 30) } }
}
/// 只让高度这一层每帧更新，里面的内容不用跟着重画
private struct FlowHeight: ViewModifier {
    @ObservedObject var flow: Flow
    func body(content: Content) -> some View {
        content.frame(height: flow.h).opacity(flow.ready ? 1 : 0).animation(.easeOut(duration: 0.12), value: flow.ready).mask { EdgeMask(e: flow.edge) }
    }
}

/// 对话那块玻璃：带一点底色，后面是代码也看得清字
private struct Sheet: ViewModifier {
    let id: String, ns: Namespace.ID
    func body(content: Content) -> some View {
        content.environment(\.onGlass, true).frame(maxWidth: .infinity, alignment: .leading).clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .glassEffect(.regular.tint(C.panel.opacity(0.5)), in: RoundedRectangle(cornerRadius: 28, style: .continuous)).glassEffectID(id, in: ns)
    }
}

/// 第一次用时填访问密码
struct Connect: View {
    @EnvironmentObject var m: Model
    @State private var url = AIConfig.url
    @State private var model = AIConfig.model
    @State private var key = ""
    @State private var problem: Oops?
    @State private var busy = false
    @FocusState private var focus: Bool
    private func save() {
        let k = key.trimmingCharacters(in: .whitespacesAndNewlines), u = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !k.isEmpty, !busy else { return }
        busy = true; problem = nil
        Task {
            do {
                try await checkAI(u, k); AIConfig.url = u; AIConfig.model = model.trimmingCharacters(in: .whitespacesAndNewlines)
                if !AIConfig.saveKey(k) { problem = Oops(title: "已连接，但密码保存失败", hint: "本次可用，下次启动需重新输入。") }
                m.aiKey = k; m.aiSetup = false; key = ""
            } catch { problem = aiProblem(error) }
            busy = false
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(m.aiKey != nil ? "已连接，密码保存在系统钥匙串中。如需更换，请重新输入。" : "提问时会将当前请求及其响应发送给 AI，密码和 token 会先行隐藏。").foregroundStyle(C.sub).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            TextField("接口地址，例如 https://api.deepseek.com/v1", text: $url).field()
            TextField("模型，例如 deepseek-chat", text: $model).field()
            SecureField(m.aiKey != nil ? "新的访问密码" : "访问密码", text: $key).field().focused($focus).onSubmit(save)
            if let problem { Text("\(problem.title)。\(problem.hint)").foregroundStyle(C.hues[0]).fixedSize(horizontal: false, vertical: true) }
            HStack(spacing: 8) {
                GlassButton(busy ? "正在连接" : "连接", .confirm, action: save).disabled(busy || key.trimmingCharacters(in: .whitespaces).isEmpty)
                if m.aiKey != nil { GlassButton("取消") { m.aiSetup = false } }
            }.padding(.top, 4)
        }.padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 18).onAppear { grab($focus) }
    }
}

/// 一条回答：一句话，下面按需要跟着代码或要改的地方
private struct Answer: View {
    @EnvironmentObject var m: Model
    let s: Say, id: UUID, dog: Bool, busy: Bool
    /// 参数和左边用同一个颜色，一眼就知道在说哪一个
    private func hue(_ c: Change) -> Color {
        guard c.kind == .param else { return c.kind == .method ? C.method(c.to ?? "") : C.key }
        let ps = m.req(id)?.params ?? [], new = s.changes.filter { x in x.kind == .param && !ps.contains { $0.key == x.name } }
        return C.hues[(ps.firstIndex { $0.key == c.name } ?? ps.count + (new.firstIndex { $0.id == c.id } ?? 0)) % C.hues.count]
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if dog { NodDog(moving: busy) }
            if let t = m.typists[s.id] {
                Typing(t: t, tag: s.id.uuidString).task { await t.run(); if !Task.isCancelled { m.typists[s.id] = nil; m.objectWillChange.send() } }
            } else { finished }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    /// 字全出完以后的样子：能选中、能复制，要改的地方也这时才出现
    @ViewBuilder private var finished: some View {
            let ps = s.shown
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(ps.enumerated()), id: \.offset) { i, p in Block(p: p, tag: "\(s.id) \(i)").padding(.top, i == 0 ? 0 : gap(ps[i - 1], p)) }
            }
            if let q = s.retry { GlassButton(q) { m.retryAI(s.id, id) } }
            if !s.changes.isEmpty {
                let done = s.before != nil
                // 和代码框一个样子：左上角写改了几处，右上角是动作
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 2) {
                        Text(done ? "已应用 \(s.changes.count) 处修改" : "\(s.changes.count) 处修改").font(.system(size: 11)).foregroundStyle(C.sub); Spacer()
                        if done { BoxButton("撤销", quiet: true) { m.apply(s.id, id) }; BoxButton("发送") { m.send() } } else { BoxButton("应用修改") { m.apply(s.id, id) } }
                    }.frame(height: Size.inner)
                    ForEach(s.changes) { c in
                        if c.kind == .body {
                            Text(c.to?.isEmpty == false ? c.to! : "清空").font(F.code(12)).lineSpacing(4).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text(c.name).foregroundStyle(hue(c))
                                if let f = c.from { Text(f).strikethrough().foregroundStyle(C.sub) }
                                Text(c.to ?? "移除").fontWeight(.semibold)
                            }
                        }
                    }.padding(.trailing, 8)
                }.font(mono).padding(.leading, 14).padding(.trailing, 6).padding(.top, 5).padding(.bottom, 13)
                .background(C.res.opacity(0.8), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
    }
}

/// 代码框：左上角写是什么语言，右上角复制
struct CodeBox<Code: View>: View {
    @EnvironmentObject var m: Model
    let lang: String, text: String, tag: String
    @ViewBuilder let code: Code
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack { Text(lang.isEmpty ? "代码" : lang).font(.system(size: 11)).foregroundStyle(C.sub); Spacer(); IconButton(icon: "square.on.square", help: "复制代码", done: m.copied == tag) { m.copy(tag, text) }.foregroundStyle(C.sub) }.frame(height: Size.inner)
            code.frame(maxWidth: .infinity, alignment: .leading)
        }.padding(.leading, 14).padding(.trailing, 6).padding(.top, 4).padding(.bottom, 12)
        .background(C.res.opacity(0.8), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
/// 正在说的：前面的已经定了，只有最后一段在出字
private struct Typing: View {
    @ObservedObject var t: Typist
    let tag: String
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(t.parts.prefix(t.at + 1).enumerated()), id: \.offset) { i, p in
                if i < t.at || t.shown > 0 {
                    Group {
                        if i < t.at { Block(p: p, tag: "\(tag) \(i)") }
                        else if p.code { CodeBox(lang: p.lang, text: p.text, tag: "\(tag) \(i)") { TypingCode(t: t) } }
                        else { Block(p: p, tag: "\(tag) \(i)", t: t) }
                    }.padding(.top, i == 0 ? 0 : gap(t.parts[i - 1], p))
                }
            }
        }.transaction { $0.animation = nil }
    }
}
