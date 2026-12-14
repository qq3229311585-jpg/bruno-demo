import Foundation

/// 保留字段原来顺序的 JSON。数字、true/false/null 按原文保存，不会改变精度
indirect enum J { case s(String), lit(String), a([J]), o([(String, J)]) }

enum Tok { case key, str, num, punct }
struct JLine: Identifiable { let id: Int; let indent: Int; let parts: [(String, Tok)] }

struct JSONReader {
    private let b: [UInt8]; private var i = 0
    private init(_ d: Data) { b = [UInt8](d) }
    static func parse(_ d: Data) -> J? {
        var r = JSONReader(d)
        if r.b.starts(with: [0xEF, 0xBB, 0xBF]) { r.i = 3 }
        guard let v = r.value(0) else { return nil }
        r.ws(); return r.i == r.b.count ? v : nil
    }
    private mutating func ws() { while i < b.count, [0x20, 0x0A, 0x0D, 0x09].contains(b[i]) { i += 1 } }
    private mutating func eat(_ c: Character) -> Bool { ws(); if i < b.count, b[i] == c.asciiValue! { i += 1; return true }; return false }
    private mutating func string() -> String? {
        guard eat("\"") else { return nil }
        let start = i; var esc = false
        while i < b.count, b[i] != 0x22 { if b[i] == 0x5C { esc = true; i += 1 }; i += 1 }
        guard i < b.count else { return nil }
        i += 1
        if !esc { return String(decoding: b[start..<(i - 1)], as: UTF8.self) }
        return try? JSONDecoder().decode(String.self, from: Data(b[(start - 1)..<i]))
    }
    private mutating func value(_ depth: Int) -> J? {
        guard depth < 200 else { return nil }
        ws(); guard i < b.count else { return nil }
        switch b[i] {
        case 0x22: return string().map { .s($0) }
        case 0x7B:
            i += 1; var kv: [(String, J)] = []
            if eat("}") { return .o([]) }
            repeat { ws(); guard let k = string(), eat(":"), let v = value(depth + 1) else { return nil }; kv.append((k, v)) } while eat(",")
            return eat("}") ? .o(kv) : nil
        case 0x5B:
            i += 1; var xs: [J] = []
            if eat("]") { return .a([]) }
            repeat { guard let v = value(depth + 1) else { return nil }; xs.append(v) } while eat(",")
            return eat("]") ? .a(xs) : nil
        default:
            let s = i
            while i < b.count, !([0x2C, 0x5D, 0x7D, 0x20, 0x0A, 0x0D, 0x09] as [UInt8]).contains(b[i]) { i += 1 }
            let t = String(decoding: b[s..<i], as: UTF8.self)
            let ok = ["true", "false", "null"].contains(t) || t.range(of: #"^-?\d+(\.\d+)?([eE][+-]?\d+)?$"#, options: .regularExpression) != nil
            return ok ? .lit(t) : nil
        }
    }
}

private func quoted(_ s: String) -> String {
    var o = "\""
    for u in s.unicodeScalars {
        switch u {
        case "\"": o += "\\\""; case "\\": o += "\\\\"; case "\n": o += "\\n"; case "\r": o += "\\r"; case "\t": o += "\\t"
        default: if u.value < 0x20 { o += String(format: "\\u%04x", u.value) } else { o.unicodeScalars.append(u) }
        }
    }
    return o + "\""
}

func jsonLines(_ j: J) -> [JLine] {
    var out: [(Int, [(String, Tok)])] = []
    func walk(_ v: J, _ d: Int, _ head: [(String, Tok)], _ tail: String) {
        func wrap(_ open: String, _ close: String, _ empty: Bool, _ body: () -> Void) {
            if empty { out.append((d, head + [(open + close + tail, .punct)])); return }
            out.append((d, head + [(open, .punct)])); body(); out.append((d, [(close + tail, .punct)]))
        }
        switch v {
        case .s(let x): out.append((d, head + [(quoted(x), .str), (tail, .punct)]))
        case .lit(let x): out.append((d, head + [(x, .num), (tail, .punct)]))
        case .a(let xs): wrap("[", "]", xs.isEmpty) {
            for (i, x) in xs.enumerated() { walk(x, d + 1, [], i < xs.count - 1 ? "," : "") } }
        case .o(let kv): wrap("{", "}", kv.isEmpty) {
            for (i, x) in kv.enumerated() { walk(x.1, d + 1, [(quoted(x.0), .key), (": ", .punct)], i < kv.count - 1 ? "," : "") } }
        }
    }
    walk(j, 0, [], "")
    return out.enumerated().map { JLine(id: $0.offset + 1, indent: $0.element.0, parts: $0.element.1) }
}
func plain(_ lines: [JLine]) -> String { lines.map { String(repeating: "  ", count: $0.indent) + $0.parts.map(\.0).joined() }.joined(separator: "\n") }
func compact(_ j: J) -> String {
    switch j {
    case .s(let x): quoted(x)
    case .lit(let x): x
    case .a(let xs): "[" + xs.map(compact).joined(separator: ",") + "]"
    case .o(let kv): "{" + kv.map { quoted($0.0) + ":" + compact($0.1) }.joined(separator: ",") + "}"
    }
}
