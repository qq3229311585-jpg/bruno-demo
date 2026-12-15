import SwiftUI

// AI 回答里的 Markdown：标题、列表、引用、表格、分隔线按块拆开，加粗、斜体、删除线、行内代码、链接在块里面处理。
// 块一个一个出字，所以出到一半也不会露出 # 或 | 这些符号

/// 一段文字拆成块。还没说完时，最后一行要是看不出是什么（比如只有一个 #），先不放出来；表格整张说完才放
func blocks(_ text: String, done: Bool) -> [Part] {
    var out: [Part] = [], para: [String] = [], i = 0
    let lines = text.components(separatedBy: "\n")
    func trim(_ s: String) -> String { s.trimmingCharacters(in: .whitespaces) }
    func flush() { if !para.isEmpty { out.append(Part(text: para.joined(separator: "\n"))); para = [] } }
    func rule(_ t: String) -> Bool { let c = t.filter { $0 != " " }; return c.count >= 3 && Set(c).count == 1 && "-*_".contains(c.first!) }
    func pending(_ t: String) -> Bool { t.allSatisfy { $0 == "#" } || (t.count <= 3 && t.allSatisfy { "-*_".contains($0) }) || (t.count <= 4 && t.first?.isNumber == true && t.dropLast(t.last == "." || t.last == ")" ? 1 : 0).allSatisfy(\.isNumber)) }
    func item(_ line: String) -> (level: Int, mark: String, text: String)? {
        let lead = line.prefix { $0 == " " || $0 == "\t" }.count, t = trim(line)
        var mark = ""
        if let f = t.first, "-*+".contains(f), t.dropFirst().first == " " { mark = "•" }
        else {
            let n = t.prefix(while: \.isNumber)
            guard (1...3).contains(n.count), let d = t.dropFirst(n.count).first, d == "." || d == ")", t.dropFirst(n.count + 1).first == " " else { return nil }
            mark = n + "."
        }
        let level = min(lead / 2, 3)
        if mark == "•", level > 0 { mark = "◦" }
        return (level, mark, trim(String(t.drop { $0 != " " })))
    }
    while i < lines.count {
        let line = lines[i], t = trim(line)
        if !done, i == lines.count - 1, pending(t) { break }
        if t.isEmpty { flush(); i += 1; continue }
        if t.hasPrefix("|") {
            var j = i; while j < lines.count, trim(lines[j]).hasPrefix("|") { j += 1 }
            if !done, j == lines.count { break }
            let rows = lines[i..<j].map(trim)
            if rows.count >= 2, isDivider(rows[1]) { flush(); out.append(Part(text: rows.joined(separator: "\n"), kind: "table")); i = j; continue }
        }
        if rule(t) { flush(); out.append(Part(text: "---", kind: "rule")); i += 1; continue }
        let hashes = t.prefix { $0 == "#" }.count
        if (1...6).contains(hashes), t.dropFirst(hashes).first == " " {
            flush()
            var h = trim(String(t.dropFirst(hashes))); while h.hasSuffix("#") { h.removeLast() }
            out.append(Part(lang: "\(hashes)", text: trim(h), kind: "h")); i += 1; continue
        }
        if t.hasPrefix(">") {
            flush(); var q: [String] = []
            while i < lines.count, trim(lines[i]).hasPrefix(">") { var s = trim(lines[i]).dropFirst(); if s.first == " " { s = s.dropFirst() }; q.append(String(s)); i += 1 }
            out.append(Part(text: q.joined(separator: "\n"), kind: "quote")); continue
        }
        if let it = item(line) {
            flush(); var body = it.text; i += 1
            // 下面缩进的、不是新一项的行，算这一项的续行
            while i < lines.count, let f = lines[i].first, f == " " || f == "\t", !trim(lines[i]).isEmpty, item(lines[i]) == nil { body += "\n" + trim(lines[i]); i += 1 }
            out.append(Part(lang: "\(it.level) \(it.mark)", text: body, kind: "li")); continue
        }
        para.append(t); i += 1
    }
    flush(); return out
}
private func isDivider(_ row: String) -> Bool { let c = cells(row); return !c.isEmpty && c.allSatisfy { !$0.isEmpty && $0.allSatisfy { "-: ".contains($0) } && $0.contains("-") } }
private func cells(_ row: String) -> [String] {
    var r = row.trimmingCharacters(in: .whitespaces)
    if r.hasPrefix("|") { r.removeFirst() }; if r.hasSuffix("|") { r.removeLast() }
    return r.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
}

/// 行内格式。第二个结果是“原文前 k 个字对应显示出来几个字”，出字时用它切，不会先露出星号再消失
func styledMap(_ chars: ArraySlice<Character>, size: CGFloat = 13, weight: Font.Weight = .regular) -> (AttributedString, [Int]) {
    let s = Array(chars)
    var out = AttributedString(), bold = false, italic = false, strike = false, code = false, link: URL?, piece = "", vis = 0
    var counts = [Int](repeating: 0, count: s.count + 1), i = 0
    func flush() {
        guard !piece.isEmpty else { return }
        var a = AttributedString(piece); piece = ""
        if code { a.font = F.code(size - 1); a.foregroundColor = C.str }
        else if bold || italic || weight != .regular {
            var f = Font.system(size: size, weight: bold ? .semibold : weight); if italic { f = f.italic() }; a.font = f
        }
        if strike { a.strikethroughStyle = .single }
        if let link { a.link = link; a.foregroundColor = C.confirmText }
        out += a
    }
    func put(_ c: Character) { piece.append(c); vis += 1 }
    func ahead(_ c: Character, from: Int) -> Int? { var j = from; while j < s.count, s[j] != "\n" { if s[j] == c { return j }; j += 1 }; return nil }
    var close = -1   // 链接文字到哪里结束
    while i < s.count {
        let c = s[i], next: Character? = i + 1 < s.count ? s[i + 1] : nil
        var step = 1
        if c == "`" { flush(); code.toggle() }
        else if code { put(c) }
        else if c == "*", next == "*" { flush(); bold.toggle(); step = 2 }
        else if c == "~", next == "~" { flush(); strike.toggle(); step = 2 }
        else if c == "*", italic || (next != nil && next != " " && ahead("*", from: i + 1) != nil) { flush(); italic.toggle() }
        else if c == "[", link == nil, let e = ahead("]", from: i + 1), e + 1 < s.count, s[e + 1] == "(", let p = ahead(")", from: e + 2),
                let u = URL(string: String(s[(e + 2)..<p]).trimmingCharacters(in: .whitespaces)), u.scheme != nil {
            flush(); link = u; close = e
        }
        else if i == close, let p = ahead(")", from: i) { flush(); link = nil; close = -1; step = p - i + 1 }
        else { put(c) }
        for k in i..<min(i + step, s.count) { counts[k + 1] = vis }
        i += step
    }
    flush(); return (out, counts)
}
func styled(_ chars: ArraySlice<Character>, size: CGFloat = 13, weight: Font.Weight = .regular) -> AttributedString { styledMap(chars, size: size, weight: weight).0 }

/// 块和块之间空多少：同一个列表里挨紧一点，标题前面多空一点
func gap(_ a: Part, _ b: Part) -> CGFloat {
    if a.kind == "li", b.kind == "li" { return 5 }
    if b.kind == "h" { return 16 }
    if a.kind == "h" { return 6 }
    return 10
}

/// 一块内容。t 不为空时表示这一块正在出字
struct Block: View {
    let p: Part, tag: String
    var t: Typist? = nil
    private var level: Int { Int(p.lang.split(separator: " ").first ?? "") ?? 0 }
    var body: some View {
        switch p.kind {
        case "table": MDTable(text: p.text).transition(.opacity)
        case "card": CardView(text: p.text, tag: tag, fresh: t != nil, limit: t.map { $0.shown })
        case "rule": Rectangle().fill(C.sub.opacity(0.25)).frame(height: 1).padding(.vertical, 4)
        case "h":
            let n = Int(p.lang) ?? 3, size: CGFloat = n == 1 ? 17 : n == 2 ? 15 : 13.5
            inline(size: size, weight: .semibold)
        case "li":
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(String(p.lang.split(separator: " ").last ?? "•")).foregroundStyle(C.sub).monospacedDigit().frame(minWidth: 12, alignment: .leading)
                inline()
            }.padding(.leading, CGFloat(level) * 18)
        case "quote":
            inline().foregroundStyle(C.sub).padding(.leading, 13)
                .overlay(alignment: .leading) { Capsule().fill(C.sub.opacity(0.35)).frame(width: 3) }
        default:
            if p.code { CodeBox(lang: p.lang, text: p.text, tag: tag) { Text(p.text).font(F.code(12)).lineSpacing(4).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) } }
            else { inline() }
        }
    }
    @ViewBuilder private func inline(size: CGFloat = 13, weight: Font.Weight = .regular) -> some View {
        if let t { TypingText(t: t, size: size, weight: weight) }
        else { Text(styled(Array(p.text)[...], size: size, weight: weight)).font(.system(size: size, weight: weight)).lineSpacing(4).textSelection(.enabled).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading) }
    }
}

/// 表格：和代码框同一个底色，表头加粗，行之间一条细线，列按 :--: 的写法对齐
private struct MDTable: View {
    let text: String
    var body: some View {
        let lines = text.components(separatedBy: "\n"), head = cells(lines[0]), ways = cells(lines.count > 1 ? lines[1] : "")
        let rows = lines.dropFirst(2).map(cells), n = max(head.count, rows.map(\.count).max() ?? 0)
        let align: [Alignment] = (0..<n).map { k in
            let w = k < ways.count ? ways[k] : ""
            return w.hasPrefix(":") && w.hasSuffix(":") ? .center : w.hasSuffix(":") ? .trailing : .leading
        }
        Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
            row(head, n, align, head: true)
            ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                Rectangle().fill(C.sub.opacity(0.18)).frame(height: 1).gridCellUnsizedAxes(.horizontal)
                row(r, n, align, head: false)
            }
        }
        .padding(.horizontal, 4).padding(.vertical, 3)
        .background(C.res.opacity(0.8), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .textSelection(.enabled)
    }
    private func row(_ r: [String], _ n: Int, _ align: [Alignment], head: Bool) -> some View {
        GridRow {
            ForEach(0..<n, id: \.self) { k in
                Text(styled(Array(k < r.count ? r[k] : "")[...], size: 12.5, weight: head ? .semibold : .regular))
                    .font(.system(size: 12.5, weight: head ? .semibold : .regular)).foregroundStyle(head ? C.fg : C.fg.opacity(0.92))
                    .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 9).padding(.vertical, 7)
                    .frame(maxWidth: .infinity, alignment: align[k])
            }
        }
    }
}
