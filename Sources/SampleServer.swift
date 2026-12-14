import Foundation
import Network

/// 示例项目用的小后端，只在本机 8765 端口，数据放内存里，重开就恢复原样
final class SampleServer: @unchecked Sendable {
    static let shared = SampleServer()
    private let queue = DispatchQueue(label: "sample-server")
    private var listener: NWListener?
    private var depts: [(Int, String)] = [(1, "学工部"), (2, "教研部"), (3, "咨询部"), (4, "就业部")]
    private struct Emp { var id: Int, name: String, gender: Int, job: String, date: String }
    private var emps = [
        Emp(id: 13, name: "孙丁香", gender: 2, job: "讲师", date: "2015-03-21"), Emp(id: 21, name: "孙小满", gender: 2, job: "班主任", date: "2015-11-09"),
        Emp(id: 27, name: "李望舒", gender: 2, job: "讲师", date: "2015-06-30"), Emp(id: 30, name: "孙明远", gender: 1, job: "咨询师", date: "2016-02-14"),
        Emp(id: 34, name: "孙予安", gender: 2, job: "教研主管", date: "2016-08-18"), Emp(id: 41, name: "周砚", gender: 1, job: "学工主管", date: "2018-05-02"),
    ]

    func start() {
        guard listener == nil else { return }
        let p = NWParameters.tcp; p.allowLocalEndpointReuse = true
        p.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: 8765)
        guard let l = try? NWListener(using: p) else { return }
        listener = l
        l.newConnectionHandler = { [self] c in c.start(queue: queue); read(c, Data()) }
        l.start(queue: queue)
    }
    private func read(_ c: NWConnection, _ got: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [self] d, _, done, err in
            let all = got + (d ?? Data())
            if let end = all.range(of: Data("\r\n\r\n".utf8)) {
                let head = String(decoding: all[..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
                let need = head.first { $0.lowercased().hasPrefix("content-length:") }.flatMap { Int($0.dropFirst(15).trimmingCharacters(in: .whitespaces)) } ?? 0
                let body = all[end.upperBound...]
                if body.count >= need { reply(c, head, Data(body)); return }
            }
            if done || err != nil || all.count > 1 << 22 { c.cancel() } else { read(c, all) }
        }
    }
    private func reply(_ c: NWConnection, _ head: [String], _ body: Data) {
        let first = (head.first ?? "").split(separator: " ").map(String.init)
        let u = URLComponents(string: first.count > 1 ? first[1] : "/")
        let q = Dictionary((u?.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
        let (code, j) = route(first.first ?? "GET", u?.path ?? "/", q, (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:])
        let out = Data(compact(j).utf8)
        var res = Data("HTTP/1.1 \(code) \(code == 200 ? "OK" : "Not Found")\r\nContent-Type: application/json;charset=UTF-8\r\nContent-Length: \(out.count)\r\nConnection: close\r\n\r\n".utf8)
        if first.first != "HEAD" { res += out }
        c.send(content: res, completion: .contentProcessed { _ in c.cancel() })
    }
    private func route(_ m: String, _ path: String, _ q: [String: String], _ b: [String: Any]) -> (Int, J) {
        func n(_ i: Int) -> J { .lit("\(i)") }
        func ok(_ d: J = .lit("null")) -> (Int, J) { (200, .o([("code", n(1)), ("msg", .s("success")), ("data", d)])) }
        func no(_ t: String) -> (Int, J) { (200, .o([("code", n(0)), ("msg", .s(t)), ("data", .lit("null"))])) }
        func emp(_ e: Emp) -> J { .o([("id", n(e.id)), ("name", .s(e.name)), ("gender", n(e.gender)), ("job", .s(e.job)), ("entryDate", .s(e.date))]) }
        func dept(_ d: (Int, String)) -> J { .o([("id", n(d.0)), ("name", .s(d.1))]) }
        let seg = path.split(separator: "/").map(String.init), id = seg.count > 1 ? Int(seg[1]) : nil
        switch (m, seg.first ?? "", seg.count) {
        case ("GET", "depts", 1): return ok(.a(depts.map(dept)))
        case ("GET", "depts", 2): return depts.first { $0.0 == id }.map { ok(dept($0)) } ?? no("部门不存在")
        case ("POST", "depts", 1):
            guard let name = b["name"] as? String, !name.isEmpty else { return no("缺少 name") }
            depts.append(((depts.map(\.0).max() ?? 0) + 1, name)); return ok()
        case ("DELETE", "depts", 1): let had = depts.count; depts.removeAll { "\($0.0)" == q["id"] }; return depts.count < had ? ok() : no("部门不存在")
        case ("GET", "emps", 1):
            var xs = emps
            if let v = q["name"], !v.isEmpty { xs = xs.filter { $0.name.contains(v) } }
            if let v = q["gender"], !v.isEmpty { xs = xs.filter { "\($0.gender)" == v } }
            if let v = q["begin"], !v.isEmpty { xs = xs.filter { $0.date >= v } }
            if let v = q["end"], !v.isEmpty { xs = xs.filter { $0.date <= v } }
            let total = xs.count, size = max(Int(q["pageSize"] ?? "") ?? 10, 1), page = max(Int(q["page"] ?? "") ?? 1, 1)
            return ok(.o([("total", n(total)), ("rows", .a(xs.dropFirst(min((page - 1), total) * size).prefix(size).map(emp)))]))
        case ("GET", "emps", 2): return emps.first { $0.id == id }.map { ok(emp($0)) } ?? no("员工不存在")
        case ("POST", "emps", 1):
            guard let name = b["name"] as? String, !name.isEmpty else { return no("缺少 name") }
            emps.append(Emp(id: (emps.map(\.id).max() ?? 0) + 1, name: name, gender: b["gender"] as? Int ?? 1, job: b["job"] as? String ?? "", date: b["entryDate"] as? String ?? "2026-12-14")); return ok()
        case ("PUT", "emps", 1):
            guard let i = emps.firstIndex(where: { $0.id == b["id"] as? Int }) else { return no("员工不存在") }
            if let v = b["name"] as? String { emps[i].name = v }; if let v = b["job"] as? String { emps[i].job = v }; if let v = b["gender"] as? Int { emps[i].gender = v }
            return ok()
        case ("DELETE", "emps", 1): let ids = Set((q["ids"] ?? "").split(separator: ",").map(String.init)), had = emps.count; emps.removeAll { ids.contains("\($0.id)") }; return emps.count < had ? ok() : no("员工不存在")
        default: return (404, .o([("code", n(0)), ("msg", .s("接口不存在：\(m) \(path)"))]))
        }
    }
}
