import Foundation

// JSON 输入规则：纯函数，不依赖界面，测试见 test/main.swift
// 所有下标都是 UTF-16 单位
enum JSONTyping {
    struct Edit: Equatable { var range: NSRange; var insert: String; var caret: Int }

    typealias U = [UInt16]
    static func u(_ c: Character) -> UInt16 { c.utf16.first! }
    static func str(_ x: UInt16) -> String { String(decoding: [x], as: UTF16.self) }
    static func isWS(_ x: UInt16) -> Bool { x == 32 || x == 9 || x == 10 || x == 13 }
    static let pairs: [UInt16: UInt16] = [u("{"): u("}"), u("["): u("]"), u("\""): u("\"")]

    // 从头扫描到 pos：是否在字符串里，以及最近一个开引号的位置（\ 转义只在字符串里生效）
    static func scan(_ t: U, _ pos: Int) -> (inS: Bool, open: Int) {
        var inS = false, open = -1, i = 0
        while i < pos {
            if inS && t[i] == u("\\") { i += 2; continue }
            if t[i] == u("\"") { inS.toggle(); if inS { open = i } }
            i += 1
        }
        return (inS, open)
    }
    // 括号是不是已经成对（字符串里的不算）
    static func balanced(_ t: U) -> Bool {
        var inS = false, n = [0, 0], i = 0
        while i < t.count {
            if inS && t[i] == u("\\") { i += 2; continue }
            if t[i] == u("\"") { inS.toggle() } else if !inS { switch t[i] { case u("{"): n[0] += 1; case u("}"): n[0] -= 1; case u("["): n[1] += 1; case u("]"): n[1] -= 1; default: break } }
            i += 1
        }
        return n == [0, 0]
    }
    // 中文输入法下打出来的标点，在字符串外面自动换成 JSON 认的
    static let half: [String: String] = ["“": "\"", "”": "\"", "：": ":", "，": ",", "【": "[", "】": "]", "｛": "{", "｝": "}", "「": "{", "」": "}"]
    static func fix(_ ch: String, in s: String, at loc: Int) -> String {
        guard let h = half[ch] else { return ch }
        let inS = scan(Array(s.utf16), loc).inS
        return inS && h != "\"" ? ch : h
    }
    // 所在行的行首
    static func lineStart(_ t: U, _ pos: Int) -> Int {
        var i = pos
        while i > 0 && t[i - 1] != u("\n") { i -= 1 }
        return i
    }
    // 从行首起连续的空格数
    static func indent(_ t: U, _ ls: Int) -> Int {
        var i = ls
        while i < t.count && t[i] == 32 { i += 1 }
        return i - ls
    }
    // pos 之前第一个非空白字符的下标
    static func prevNonWS(_ t: U, _ pos: Int) -> Int? {
        var i = pos - 1
        while i >= 0 && isWS(t[i]) { i -= 1 }
        return i >= 0 ? i : nil
    }
    // 从 pos 起跳过空格和制表符
    static func skipSpaces(_ t: U, _ pos: Int) -> Int {
        var i = pos
        while i < t.count && (t[i] == 32 || t[i] == 9) { i += 1 }
        return i
    }

    // 输入一个字符；返回 nil 表示照常输入
    static func type(_ ch: String, in s: String, at sel: NSRange) -> Edit? {
        let t = Array(s.utf16), loc = sel.location, end = loc + sel.length
        guard ch.utf16.count == 1, let x = ch.utf16.first, loc >= 0, end <= t.count else { return nil }
        let inS = scan(t, loc).inS
        // 有选中：包起来（字符串里不包）
        if sel.length > 0 {
            guard !inS, let cl = pairs[x] else { return nil }
            return Edit(range: sel, insert: ch + String(decoding: t[loc..<end], as: UTF16.self) + str(cl), caret: loc + 1 + sel.length)
        }
        let nx: UInt16? = loc < t.count ? t[loc] : nil
        func put(_ s: String, _ c: Int) -> Edit { Edit(range: NSRange(location: loc, length: 0), insert: s, caret: c) }
        switch x {
        case u("\""):
            // 字符串里：后面是引号就跳过，否则照常
            if inS { return nx == x ? put("", loc + 1) : nil }
            // 只有行尾、空白、逗号、冒号、} ] 之前才成对
            if let n = nx, !isWS(n), ![u(","), u(":"), u("}"), u("]")].contains(n) { return nil }
            return put("\"\"", loc + 1)
        case u("{"), u("["):
            return inS ? nil : put(ch + str(pairs[x]!), loc + 1)
        case u("}"), u("]"):
            // 后面已是同一个字符：跳过
            if nx == x { return put("", loc + 1) }
            // 行首：缩进减 2 格再放
            let ls = lineStart(t, loc), n = loc - ls
            guard indent(t, ls) >= n else { return nil }
            // 空行上打右括号，而下面正好是刚才自动补的那个：直接走到它后面，不多出一个
            var q = loc; while q < t.count, isWS(t[q]) { q += 1 }
            if q > loc, q < t.count, t[q] == x, t[loc..<q].contains(u("\n")), balanced(t) {
                let back = indent(t, lineStart(t, q)), from = ls
                return Edit(range: NSRange(location: from, length: q - from), insert: String(repeating: " ", count: back), caret: from + back + 1)
            }
            guard n > 0 else { return nil }
            let k = min(2, n)
            return Edit(range: NSRange(location: loc - k, length: k), insert: ch, caret: loc - k + 1)
        case u(":"):
            // 紧跟在键的结束引号后，且后面是行尾或 }
            guard !inS, loc > 0, t[loc - 1] == u("\""), nx == nil || nx == u("\n") || nx == u("\r") || nx == u("}") else { return nil }
            // 键：开引号前（忽略空白）是 { 或 ,
            guard let k = prevNonWS(t, scan(t, loc).open), t[k] == u("{") || t[k] == u(",") else { return nil }
            return put(": ", loc + 2)
        default:
            return nil
        }
    }

    // 回车：沿用缩进；json 时光标前是 { [ 多缩进，紧跟的右括号挪到下一行
    static func newline(in s: String, at sel: NSRange, json: Bool = true) -> Edit? {
        let t = Array(s.utf16), start = sel.location, end = start + sel.length
        guard start >= 0, end <= t.count, !scan(t, start).inS else { return nil }
        let ind = String(repeating: " ", count: indent(t, lineStart(t, start))), n = ind.utf16.count
        guard json, let p = prevNonWS(t, start), t[p] == u("{") || t[p] == u("[") else {
            return Edit(range: sel, insert: "\n" + ind, caret: start + 1 + n)
        }
        // 紧跟（忽略空格）的对应右括号：挪到再下一行
        let q = skipSpaces(t, end)
        if q < t.count, t[q] == pairs[t[p]]! {
            return Edit(range: NSRange(location: start, length: q + 1 - start), insert: "\n" + ind + "  \n" + ind + str(t[q]), caret: start + 1 + n + 2)
        }
        return Edit(range: sel, insert: "\n" + ind + "  ", caret: start + 1 + n + 2)
    }

    // 退格：光标夹在空的 {} [] "" 中间时两边一起删；行首全是空格时删到上一个 2 的整数倍
    static func backspace(in s: String, at sel: NSRange) -> Edit? {
        let t = Array(s.utf16), loc = sel.location
        guard sel.length == 0, loc > 0, loc <= t.count else { return nil }
        let pv = t[loc - 1]
        if loc < t.count, let cl = pairs[pv], t[loc] == cl,
           (pv == u("\"") ? !scan(t, loc - 1).inS : !scan(t, loc).inS) {
            return Edit(range: NSRange(location: loc - 1, length: 2), insert: "", caret: loc - 1)
        }
        let ls = lineStart(t, loc), n = loc - ls
        if pv == 32, n > 0, indent(t, ls) >= n {
            let k = n - (n - 1) / 2 * 2
            return Edit(range: NSRange(location: loc - k, length: k), insert: "", caret: loc - k)
        }
        return nil
    }

    // Tab：无选择插入 2 空格（光标后是引号则跳过）；多行选择整体缩进；Shift+Tab 减 2 格
    static func tab(in s: String, at sel: NSRange, back: Bool) -> Edit? {
        let t = Array(s.utf16), start = sel.location, end = start + sel.length
        guard start >= 0, end <= t.count else { return nil }
        if sel.length > 0, t[start..<end].contains(u("\n")) {
            let ls0 = lineStart(t, start)
            // 选区末尾正好在行首时，最后一行不算
            let stop = t[end - 1] == u("\n") ? end - 1 : end
            var le = stop
            while le < t.count && t[le] != u("\n") { le += 1 }
            let lines = String(decoding: t[ls0..<le], as: UTF16.self).components(separatedBy: "\n")
            let out = lines.map { line -> String in
                back ? String(line.dropFirst(min(2, line.prefix(while: { $0 == " " }).count))) : "  " + line
            }.joined(separator: "\n")
            return Edit(range: NSRange(location: ls0, length: le - ls0), insert: out, caret: ls0 + out.utf16.count)
        }
        let ls = lineStart(t, start)
        if back {
            let k = min(2, indent(t, ls))
            return Edit(range: NSRange(location: ls, length: k), insert: "", caret: max(ls, start - k))
        }
        if sel.length == 0, end < t.count, t[end] == u("\"") {
            return Edit(range: NSRange(location: start, length: 0), insert: "", caret: start + 1)
        }
        return Edit(range: sel, insert: "  ", caret: start + 2)
    }
}
