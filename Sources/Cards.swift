import SwiftUI

// AI 回答里的小卡片，拼积木的做法：AI 写一个 ```card 代码块，内容是 {"blocks":[...]}，
// 每个零件的样子在这里定死，AI 只决定用哪几个、按什么顺序。按钮区不管写在哪，都放到卡片最底下。
// 卡片里只放数据和一个很短的结论（比如“连接错误”），解释的话都写在卡片外面。
// 零件：caption 小标题 · big 大数字 · title 标题和说明 · stats 数字排 · divider 分隔线
//      check 可打勾的清单 · table 小表格 · bars 进度条 · actions 按钮区

private typealias Dict = [String: Any]

/// 卡片 JSON 里已经写完的零件。AI 还在往下写时也能用：只取完整的那几个，配合出字一个个冒出来
func cardBlocks(_ text: String) -> [[String: Any]] {
    if let d = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any], let b = d["blocks"] as? [[String: Any]] { return b }
    let c = Array(text)
    guard let k = text.range(of: "\"blocks\"").map({ text.distance(from: text.startIndex, to: $0.upperBound) }),
          let open = c[k...].firstIndex(of: "[") else { return [] }
    var out: [[String: Any]] = [], depth = 0, inStr = false, esc = false, start = -1
    for i in (open + 1)..<c.count {
        let ch = c[i]
        if inStr { if esc { esc = false } else if ch == "\\" { esc = true } else if ch == "\"" { inStr = false }; continue }
        if ch == "\"" { inStr = true } else if ch == "{" { if depth == 0 { start = i }; depth += 1 }
        else if ch == "}" { depth -= 1; if depth == 0, start >= 0, let d = (try? JSONSerialization.jsonObject(with: Data(String(c[start...i]).utf8))) as? [String: Any] { out.append(d) } }
        else if ch == "]", depth == 0 { break }
    }
    return out
}

/// 状态码说成人话：大字是谁的问题，小字是码和具体原因
func verdict(_ code: Int) -> (head: String, tone: String, why: String) {
    let why = [200: "OK", 201: "已创建", 204: "无内容", 301: "永久重定向", 302: "临时重定向", 304: "未修改",
               400: "参数错误", 401: "未认证", 403: "无权限", 404: "资源不存在", 405: "方法不允许", 409: "数据冲突", 413: "请求体过大", 415: "格式不支持", 422: "校验失败", 429: "请求过多",
               500: "服务端异常", 502: "网关错误", 503: "服务不可用", 504: "网关超时"][code] ?? ""
    switch code {
    case 200..<300: return ("请求成功", "ok", why)
    case 300..<400: return ("重定向", "info", why)
    case 400..<500: return ("客户端错误", "warn", why)
    case 500..<600: return ("服务端错误", "bad", why)
    default: return ("连接失败", "bad", "没有收到响应")
    }
}

struct CardView: View {
    @EnvironmentObject var m: Model
    let text: String, tag: String
    var fresh = false   // 正在出字时第一次出现：轻轻弹出来
    var limit: Int? = nil   // 正在出字：只画前几个零件
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var still
    private var blocks: [Dict] { cardBlocks(text) }

    var body: some View {
        let all = Array(blocks.prefix(limit ?? .max)), acts = all.first { $0["actions"] != nil }, rest = all.filter { $0["actions"] == nil }
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(rest.enumerated()), id: \.offset) { _, b in part(b).modifier(Rise(on: limit != nil)) }
            if let a = acts?["actions"] as? [Dict], !a.isEmpty { actions(a).modifier(Rise(on: limit != nil)) }
        }
        .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 16).frame(maxWidth: .infinity, alignment: .leading)
        .background(C.res.opacity(0.85), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.primary.opacity(0.07), lineWidth: 1))
        .scaleEffect(fresh && !shown && !still ? 0.96 : 1, anchor: .top).opacity(fresh && !shown ? 0 : 1)
        .onAppear { if fresh { withAnimation(.spring(duration: 0.32, bounce: 0.3)) { shown = true } } }
    }

    private func tone(_ x: Any?) -> Color? {
        switch x as? String { case "ok": C.hues[2]; case "warn": C.hues[3]; case "bad": C.hues[0]; case "info": C.confirmText; default: nil }
    }
    private func str(_ x: Any?) -> String { x.map { "\($0)" } ?? "" }
    private func num(_ x: Any?) -> Double { (x as? Double) ?? (x as? Int).map(Double.init) ?? Double(str(x)) ?? 0 }
    private func line() -> some View { Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1) }

    @ViewBuilder private func part(_ b: Dict) -> some View {
        if let s = b["caption"] as? String {
            HStack(alignment: .firstTextBaseline) {
                HStack(spacing: 6) {
                    if let t = tone(b["tone"]) { Circle().fill(t).frame(width: 6, height: 6).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 0.5 } }
                    Text(s)
                }
                Spacer(minLength: 8)
                if b["count"] as? Bool == true, let n = checkCount() { Text("\(m.ticks[tag]?.count ?? 0) / \(n)").monospacedDigit() }
                else if let r = b["right"] as? String { Text(r).font(F.code(10.5)).lineLimit(1) }
            }.font(.system(size: 11)).foregroundStyle(C.sub)
        } else if let c = (b["status"] as? Int) ?? Int(str(b["status"])), b["status"] != nil {
            let v = verdict(c)
            // 大号状态码，旁边小字说是谁的问题：请求成功 / 客户端错误 · 未认证 / 服务端错误 · 网关超时
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(c == 0 ? "—" : "\(c)").font(.system(size: 40, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(tone(v.tone) ?? C.fg)
                Text(c < 300 && c >= 200 || v.why.isEmpty ? v.head : "\(v.head) · \(v.why)").font(.system(size: 12.5)).foregroundStyle(C.sub)
            }
        } else if let v = b["big"] {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(str(v)).font(.system(size: 40, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(tone(b["tone"]) ?? C.fg).lineLimit(1).minimumScaleFactor(0.6)
                if let n = b["note"] as? String { Text(n).font(.system(size: 12.5)).foregroundStyle(C.sub) }
            }
        } else if let t = b["title"] as? String {
            Text(t).font(.system(size: 17, weight: .semibold)).foregroundStyle(tone(b["tone"]) ?? C.fg).fixedSize(horizontal: false, vertical: true)   // 结论只有一个短词，解释放卡片外面的文字里
        } else if let rows = b["stats"] as? [[Any]] {
            HStack(alignment: .top, spacing: 8) {
                ForEach(Array(rows.prefix(4).enumerated()), id: \.offset) { _, r in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(str(r.first)).font(.system(size: 11)).foregroundStyle(C.sub)
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text(r.count > 1 ? str(r[1]) : "").font(.system(size: 17, weight: .medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                            if r.count > 2 { Text(str(r[2])).font(.system(size: 11)).foregroundStyle(C.sub) }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        } else if b["divider"] != nil {
            line().padding(.vertical, 2)
        } else if let items = (b["check"] as? [Any])?.map({ ($0 as? [Any]) ?? [$0] }) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.offset) { k, it in check(k, it) }
            }.padding(.vertical, -6)
        } else if let t = b["table"] as? Dict {
            table(t, tone(b["tone"]) ?? C.hues[3])
        } else if let bars = b["bars"] as? [[Any]] {
            let mx = max(bars.map { num($0.count > 1 ? $0[1] : nil) }.max() ?? 1, 0.0001)
            VStack(alignment: .leading, spacing: 9) {
                ForEach(Array(bars.enumerated()), id: \.offset) { _, r in
                    let v = num(r.count > 1 ? r[1] : nil), hue = tone(r.count > 3 ? r[3] : nil) ?? C.sub
                    VStack(alignment: .leading, spacing: 4) {
                        HStack { Text(str(r.first)); Spacer(); Text(r.count > 2 ? str(r[2]) : "").foregroundStyle(C.sub).monospacedDigit() }.font(.system(size: 12))
                        GeometryReader { g in
                            Capsule().fill(Color.primary.opacity(0.07))
                                .overlay(alignment: .leading) { Capsule().fill(hue).frame(width: max(g.size.width * v / mx, 4)) }
                        }.frame(height: 4)
                    }
                }
            }
        }
    }

    private func check(_ k: Int, _ it: [Any]) -> some View {
        let done = m.ticks[tag]?.contains(k) == true
        return Button { withAnimation(.snappy(duration: 0.2)) { m.ticks[tag, default: []].formSymmetricDifference([k]) } } label: {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    Circle().strokeBorder(done ? C.hues[2] : C.sub.opacity(0.55), lineWidth: 1.5)
                    if done { Circle().fill(C.hues[2]); Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(C.res) }
                }.frame(width: 18, height: 18).padding(.top, 1)
                VStack(alignment: .leading, spacing: 1) {
                    Text(str(it.first)).fontWeight(.medium).foregroundStyle(done ? C.sub : C.fg).strikethrough(done, color: C.sub.opacity(0.5))
                }
                Spacer(minLength: 0)
            }.padding(.vertical, 8).contentShape(Rectangle())
        }.buttonStyle(.plain)
        .overlay(alignment: .top) { if k > 0 { line() } }
    }

    private func table(_ t: Dict, _ hue: Color) -> some View {
        let head = (t["head"] as? [Any] ?? []).map(str), rows = (t["rows"] as? [[Any]] ?? []).map { $0.map(str) }
        let n = max(head.count, rows.map(\.count).max() ?? 0)
        return Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 0) {
            GridRow { ForEach(0..<n, id: \.self) { k in Text(k < head.count ? head[k] : "").font(.system(size: 11)).foregroundStyle(C.sub).padding(.bottom, 6) } }
            ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                line().gridCellUnsizedAxes(.horizontal)
                GridRow {
                    ForEach(0..<n, id: \.self) { k in
                        let c = k < r.count ? r[k] : ""
                        Group {
                            if c == "必填" || c == "选填" {
                                Text(c).font(.system(size: 10.5, weight: .medium)).foregroundStyle(c == "必填" ? hue : C.sub)
                                    .padding(.horizontal, 7).padding(.vertical, 1.5).background((c == "必填" ? hue : C.sub).opacity(0.14), in: Capsule())
                            } else if k == 0 { Text(c).font(F.code(11.5)) }
                            else { Text(styled(Array(c)[...], size: 12.5)).font(.system(size: 12.5)).fixedSize(horizontal: false, vertical: true) }
                        }.padding(.vertical, 7).frame(maxWidth: k == 1 ? .infinity : nil, alignment: .leading)
                    }
                }
            }
        }.textSelection(.enabled)
    }

    private func actions(_ list: [Dict]) -> some View {
        let two = Array(list.prefix(2)), anyMain = two.contains { $0["primary"] as? Bool == true }
        return VStack(spacing: 12) {
            line()
            HStack(spacing: 8) {
                ForEach(Array(two.enumerated()), id: \.offset) { _, a in
                    let main = a["primary"] as? Bool == true
                    if main { Spacer(minLength: 0) }
                    Button { run(str(a["do"])) } label: {
                        Text(str(a["label"])).font(.system(size: 12.5, weight: main ? .semibold : .medium)).foregroundStyle(main ? C.btnText : C.fg)
                            .padding(.horizontal, 14).frame(height: 30).background(main ? AnyShapeStyle(C.btn) : AnyShapeStyle(Color.primary.opacity(0.07)), in: Capsule()).contentShape(Capsule())
                    }.buttonStyle(.plain)
                }
                if !anyMain { Spacer(minLength: 0) }
            }
        }.padding(.top, 4)
    }
    private func checkCount() -> Int? { (blocks.first { $0["check"] != nil }?["check"] as? [Any])?.count }
    private func run(_ a: String) {
        if a == "send" { m.send() } else if a.hasPrefix("tab:") { m.jump = String(a.dropFirst(4)) }
    }
}

/// 出字时新冒出来的零件：淡入、往上浮一点
private struct Rise: ViewModifier {
    let on: Bool
    @State private var up = false
    @Environment(\.accessibilityReduceMotion) private var still
    func body(content: Content) -> some View {
        content.opacity(on && !up ? 0 : 1).offset(y: on && !up && !still ? 6 : 0)
            .onAppear { if on { withAnimation(.easeOut(duration: 0.3)) { up = true } } }
    }
}

extension Model {
    /// 卡片的把关：一次回答最多两张；认不出零件的卡不画；按钮只留能做的动作（发送、换到请求的某一栏），最多两个
    func cardGate(_ parts: [Part], _ id: UUID, final: Bool) -> [Part] {
        let known: Set = ["caption", "status", "big", "title", "stats", "divider", "check", "table", "bars", "actions"]
        let can: Set = ["tab:参数", "tab:请求体", "tab:请求头", "tab:认证", "send"]
        var n = 0, out: [Part] = []
        for var p in parts {
            guard p.kind == "card" else { out.append(p); continue }
            if !final { if n < 2 { n += 1; out.append(p) }; continue }   // 还在写：先原样画出已写完的零件，写完再整理
            guard n < 2, let d = (try? JSONSerialization.jsonObject(with: Data(p.text.utf8))) as? Dict, var blocks = d["blocks"] as? [Dict] else { continue }
            blocks = blocks.compactMap { b -> Dict? in
                guard b.keys.contains(where: known.contains) else { return nil }
                var b = b
                b["text"] = nil
                if let items = b["check"] as? [Any] { b["check"] = items.map { ($0 as? [Any])?.first ?? $0 } }
                guard let acts = b["actions"] as? [Dict] else { return b }
                let ok = acts.filter { can.contains($0["do"] as? String ?? "") && !($0["label"] as? String ?? "").isEmpty }.prefix(2)
                return ok.isEmpty ? nil : ["actions": Array(ok)]
            }
            guard blocks.contains(where: { $0["actions"] == nil }) else { continue }
            n += 1
            if let data = try? JSONSerialization.data(withJSONObject: ["blocks": blocks], options: [.sortedKeys]) { p.text = String(decoding: data, as: UTF8.self) }
            out.append(p)
        }
        return out
    }
}
