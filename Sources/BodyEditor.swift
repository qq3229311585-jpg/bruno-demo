import SwiftUI

/// JSON 写错时说清楚错在哪、缺什么。at 是出错位置（UTF-16）
struct Flaw: Error, Equatable { let at: Int, what: String }
enum JSONCheck {
    static func find(_ s: String) -> Flaw? {
        let t = Array(s.utf16); var i = 0
        func u(_ c: Character) -> UInt16 { c.utf16.first! }
        func ws() { while i < t.count, JSONTyping.isWS(t[i]) { i += 1 } }
        func back() -> Int { var j = min(i, t.count) - 1; while j > 0, JSONTyping.isWS(t[j]) { j -= 1 }; return max(j, 0) }   // 前一个有内容的地方
        func variable() -> Bool {   // {{名字}} 发送时才换成值，算对的
            guard i + 1 < t.count, t[i] == u("{"), t[i + 1] == u("{") else { return false }
            var j = i + 2; while j + 1 < t.count, t[j] != 10 { if t[j] == u("}"), t[j + 1] == u("}") { i = j + 2; return true }; j += 1 }
            return false
        }
        func string() throws {
            let a = i; i += 1
            while i < t.count, t[i] != u("\""), t[i] != 10 { i += t[i] == u("\\") ? 2 : 1 }
            guard i < t.count, t[i] == u("\"") else { throw Flaw(at: a, what: "缺少结尾的双引号") }
            i += 1
        }
        func value(_ d: Int) throws {
            ws(); guard i < t.count else { throw Flaw(at: back(), what: "此处缺少值") }
            if d > 200 { return }
            if variable() { return }
            switch t[i] {
            case u("\""): try string()
            case u("{"): try list(u("}"), "}") { try key(); ws(); guard i < t.count, t[i] == u(":") else { throw Flaw(at: back(), what: "名称后缺少冒号") }; i += 1; try value(d + 1) }
            case u("["): try list(u("]"), "]") { try value(d + 1) }
            case u("'"): throw Flaw(at: i, what: "应使用双引号，而非单引号")
            case u(","), u("}"), u("]"), u(":"): throw Flaw(at: back(), what: "此处缺少值")
            default:
                let a = i; while i < t.count, ![u(","), u("]"), u("}"), u(":")].contains(t[i]), !JSONTyping.isWS(t[i]) { i += 1 }
                let w = String(decoding: t[a..<i], as: UTF16.self)
                if ["true", "false", "null"].contains(w) || w.range(of: #"^-?(0|[1-9]\d*)(\.\d+)?([eE][+-]?\d+)?$"#, options: .regularExpression) != nil { return }
                throw Flaw(at: a, what: w.first?.isNumber == true || w.first == "-" ? "数字格式无效" : "字符串需使用双引号")
            }
        }
        func key() throws {
            ws(); guard i < t.count else { throw Flaw(at: back(), what: "缺少右括号 }") }
            if t[i] == u("'") { throw Flaw(at: i, what: "应使用双引号，而非单引号") }
            guard t[i] == u("\"") else { throw Flaw(at: i, what: "名称需使用双引号") }
            try string()
        }
        func list(_ end: UInt16, _ name: String, _ one: () throws -> Void) throws {
            i += 1; ws()
            if i < t.count, t[i] == end { i += 1; return }
            while true {
                ws(); if i >= t.count { throw Flaw(at: back(), what: "缺少右括号 \(name)") }
                try one(); ws()
                guard i < t.count else { throw Flaw(at: back(), what: "缺少右括号 \(name)") }
                if t[i] == end { i += 1; return }
                guard t[i] == u(",") else { throw Flaw(at: back(), what: t[i] == u("}") || t[i] == u("]") ? "缺少右括号 \(name)" : "此处缺少逗号") }
                let comma = i; i += 1; ws()
                if i < t.count, t[i] == end { throw Flaw(at: comma, what: "存在多余的逗号") }
            }
        }
        ws(); if i >= t.count { return nil }
        do { try value(0); ws(); if i < t.count { throw Flaw(at: i, what: "结尾存在多余内容") } } catch { return error as? Flaw }
        return nil
    }
}

/// 请求体和说明的输入区。写错时不打断，停下来一会儿才在那一行左边标个小点，指上去才说原因
struct BodyEditor: View {
    @Binding var text: String
    var json = false
    @State private var flaw: Flaw?
    @State private var y: CGFloat?
    @State private var tip = false
    var body: some View {
        CodeEditor(text: $text, json: json, mark: flaw?.at) { y = $0 }
            .padding(.vertical, 6)
            .overlay(alignment: .topLeading) {
                if let flaw, let y {
                    Circle().fill(C.hues[0]).frame(width: 6, height: 6).frame(width: 20, height: 20).contentShape(Rectangle()).onHover { tip = $0 }
                        .offset(y: y + 6 - 10).accessibilityElement().accessibilityLabel(flaw.what).transition(.scale.combined(with: .opacity))
                    if tip { Text(flaw.what).padding(.horizontal, 12).frame(height: Size.inner).frost(Capsule()).fixedSize().offset(x: 18, y: y + 6 + 10).allowsHitTesting(false).transition(.scale(scale: 0.9, anchor: .topLeading).combined(with: .opacity)) }
                }
            }
            .background(C.res, in: RoundedRectangle(cornerRadius: 12, style: .continuous)).padding(.bottom, 16)
            .animation(.spring(duration: 0.28, bounce: 0.3), value: flaw).animation(.spring(duration: 0.22, bounce: 0.2), value: tip)
            .task(id: "\(json)" + text) {
                if flaw != nil, JSONCheck.find(text) == nil || !json { flaw = nil; tip = false }   // 改对了马上消失
                guard json else { return }
                try? await Task.sleep(for: .seconds(1.2)); if !Task.isCancelled { flaw = JSONCheck.find(text) }
            }
    }
}
