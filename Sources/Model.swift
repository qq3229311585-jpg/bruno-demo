import SwiftUI
import Combine

// MARK: 数据结构

struct Param: Identifiable, Codable, Equatable { var id = UUID(); var on = true; var key = ""; var value = "" }

struct Auth: Codable, Equatable {
    enum Kind: String, Codable, CaseIterable { case none = "不用认证", bearer = "Bearer Token", basic = "用户名密码", apikey = "API Key"   // 这些字会写进数据文件，不能改；要换说法改 label
        var label: String { self == .none ? "无认证" : self == .basic ? "用户名和密码" : rawValue } }
    var kind = Kind.none, token = "", user = "", pass = "", key = "", value = "", inQuery = false
}
enum BodyKind: String, Codable, CaseIterable { case json = "JSON", text = "文本", form = "表单" }

struct Req: Identifiable, Codable, Equatable {
    var id = UUID()
    var method = "GET", name = "新请求", host = "http://localhost:8080", path = "/"
    var params: [Param] = []
    var headers: [Param] = []
    var auth = Auth()
    var kind = BodyKind.json
    var body = ""
    var form: [Param] = []
    var note = ""
    var sendsBody: Bool { method != "GET" && method != "HEAD" }
    /// 地址栏里编辑的完整地址（不含停用的参数）
    var url: String {
        let q = params.filter { $0.on && !$0.key.isEmpty }.map { "\($0.key)=\($0.value)" }
        return host + path + (q.isEmpty ? "" : "?" + q.joined(separator: "&"))
    }
    var isBlank: Bool { (path.isEmpty || path == "/") && params.isEmpty && headers.isEmpty && form.isEmpty && body.isEmpty && note.isEmpty && auth == Auth() }
    var copy: Req { var r = self; r.id = UUID(); return r }
}
struct Folder: Identifiable, Codable { var id = UUID(); var name: String; var reqs: [Req]; var tint: Int? = nil }   // tint：图标颜色，C.tints 里第几个
/// 还没保存的：新建的请求，或者改过还没存的请求。saved 是保存时默认放进哪个文件夹
struct Draft: Codable { var req: Req, project: UUID, folder: UUID? }
struct Env: Identifiable, Codable { var id = UUID(); var name: String; var vars: [Param] = [] }
struct Project: Identifiable, Codable {
    var id = UUID(); var name: String; var workspace = "学习"; var used = Date(); var folders: [Folder]; var source: URL? = nil
    var envs: [Env] = [], env: UUID? = nil
    var tabs: [UUID]? = nil, active: UUID? = nil   // 离开项目时开着哪些标签，回来接着用
    var when: String {
        let c = Calendar.current
        if Date().timeIntervalSince(used) < 600 { return "刚刚" }
        if c.isDateInToday(used) { return "今天" }; if c.isDateInYesterday(used) { return "昨天" }
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_CN"); f.dateFormat = "M 月 d 日"; return f.string(from: used)
    }
}

enum ThemeMode: String, CaseIterable, Codable { case system = "跟随系统", light = "浅色", dark = "深色" }

private struct Saved: Codable { var projects: [Project], current: UUID, folder: UUID, tabs: [UUID], active: UUID?, workspaces: [String], workspace: String, theme: ThemeMode, drafts: [UUID: Draft]? }

@MainActor final class Model: ObservableObject {
    @Published var projects: [Project]
    @Published var current: UUID
    @Published var folder: UUID { didSet { if folder != oldValue { picked = [] } } }
    @Published var tabs: [UUID] = []
    @Published var ticks: [String: Set<Int>] = [:]   // AI 卡片里的清单打了哪几个勾
    @Published var opened: Set<UUID> = []   // AI 对话里点开了全文的长消息
    @Published var jump: String?   // AI 卡片上点了“打开请求头”之类：请求区换到这一栏
    @Published var active: UUID?
    @Published var peek: UUID?          // 只是点开看看的那个标签，再点别的请求就换掉它
    @Published var poke: (UUID?, Int) = (nil, 0)   // 让哪个标签弹一下
    private var touched: Set<UUID> = []     // 动手改过的
    var pointed: UUID?                  // 指针停在哪个标签上
    @Published var drafts: [UUID: Draft] = [:]
    @Published var saveTo: UUID?        // 保存窗口里选的文件夹
    @Published var results: [UUID: Result] = [:]
    @Published var errors: [UUID: Oops] = [:]
    @Published var jobs: [UUID: Task<Void, Never>] = [:]
    @Published var typeURL = 0 { didSet { freshURL = true; Task { try? await Task.sleep(for: .milliseconds(200)); freshURL = false } } }   // 加一就让地址栏进入输入状态
    var freshURL = false
    @Published var prompt: Prompt?      // 起名、确认、报错的小窗口
    @Published var copied: String?      // 刚复制过的是哪个按钮
    @Published var creating = false     // 项目窗口里正在新建
    // 小窗口一次只开一个
    @Published var picking = false { didSet { if picking { editingEnv = false } else { creating = false } } }
    @Published var editingEnv = false { didSet { if editingEnv { picking = false } } }
    @Published var aiOpen = false { didSet { if aiOpen, !oldValue { aiOpens += 1 } } }
    @Published var aiOpens = 0   // 点开过几次：每次点开都要停到最新一句
    @Published var chats: [UUID: [Say]] = [:]   // 每个请求各聊各的
    @Published var thinking: UUID?
    @Published var aiKey = AIConfig.loadKey()
    @Published var aiSetup = false
    var aiJob: Task<Void, Never>?
    var memos: [UUID: Memo] = [:]
    @Published var aiDoing = "想一下"
    var compressing: UUID?
    private var lastTalks = Data()
    private static let talkFile = file.deletingLastPathComponent().appending(path: "chats.json")
    var typists: [UUID: Typist] = [:]   // 还没放完字的回答
    @Published var sidebar = true { didSet { if !sidebar { searching = false } } }
    @Published var searching = false    // 侧栏里正在搜请求
    @Published var picked: Set<UUID> = []   // 侧栏里用 ⌘ 或 ⇧ 点选的几个
    @Published var onFolder = false         // 最后点的是文件夹：这时 ⌘⌫、⌘R、⌘D 都对着它
    private var gone: [[Gone]] = []         // 删掉的，⌘Z 能一次次找回
    enum Gone { case req(Req, UUID, Int), folder(Folder, UUID, Int), project(Project, Int) }   // 后面是原来在哪个文件夹或项目、第几个
    private var anchor: UUID?               // ⇧ 连选从哪一个算起
    private var closed: [UUID] = []     // 关掉的标签，后关的先找回
    @Published var full = false      // 全屏时没有红黄绿按钮
    @Published var workspaces = ["学习"]
    @Published var workspace = "学习"
    @Published var theme: ThemeMode = .dark { didSet { applyTheme() } }
    private var monitor: Any?
    private var autosave: AnyCancellable?
    private var lastSaved = Data()
    /// 数据只放在小程序自己的文件夹里，从不改动导入来的 Bruno 项目
    static let file = (UserDefaults.standard.string(forKey: "store").map { URL(filePath: $0) } ?? URL.applicationSupportDirectory.appending(path: "Bruno Demo")).appending(path: "data.json")

    init() {
        let h = "http://localhost:8765"
        let search = Req(name: "搜索查询", host: h, path: "/emps", params: [
            Param(key: "name", value: "孙"), Param(key: "gender", value: "2"),
            Param(key: "begin", value: "2015-01-01"), Param(key: "end", value: "2016-12-31")])
        let addDept = Req(method: "POST", name: "新增部门", host: h, path: "/depts", body: "{\n  \"name\": \"市场部\"\n}")
        let main = Project(name: "示例：员工管理", folders: [
            Folder(name: "部门管理", reqs: [
                Req(name: "查询部门", host: h, path: "/depts"), Req(name: "查询ID", host: h, path: "/depts/1"), addDept,
                Req(method: "DELETE", name: "删除部门", host: h, path: "/depts", params: [Param(key: "id", value: "1")])]),
            Folder(name: "员工管理", reqs: [
                Req(name: "分页查询", host: h, path: "/emps", params: [Param(key: "page", value: "1"), Param(key: "pageSize", value: "5")]), search,
                Req(name: "查询员工", host: h, path: "/emps/13"),
                Req(method: "POST", name: "新增员工", host: h, path: "/emps", body: "{\n  \"name\": \"林一\",\n  \"gender\": 1\n}"),
                Req(method: "PUT", name: "修改员工", host: h, path: "/emps", body: "{\n  \"id\": 13,\n  \"job\": \"教研主管\"\n}"),
                Req(method: "DELETE", name: "删除员工", host: h, path: "/emps", params: [Param(key: "ids", value: "41")])]),
        ])
        projects = [main]; current = main.id; folder = main.folders[1].id
        tabs = [search.id, addDept.id]; active = search.id
        if let d = try? Data(contentsOf: Self.file) {
            if let s = try? JSONDecoder().decode(Saved.self, from: d), !s.projects.isEmpty {
                projects = s.projects; current = s.current; folder = s.folder; workspaces = s.workspaces; workspace = s.workspace; theme = s.theme; drafts = s.drafts ?? [:]
                tabs = s.tabs.filter { req($0) != nil }; active = s.active.flatMap { tabs.contains($0) ? $0 : nil } ?? tabs.first
            } else {   // 读不懂的旧数据留着，不覆盖
                try? FileManager.default.moveItem(at: Self.file, to: Self.file.deletingLastPathComponent().appending(path: "data-读不出来-\(Int(Date().timeIntervalSince1970)).json"))
            }
        }
        if let d = try? Data(contentsOf: Self.talkFile), let t = try? JSONDecoder().decode([UUID: Talk].self, from: d) {
            for (id, v) in t where req(id) != nil { chats[id] = v.says; memos[id] = v.memo }
        }
        tintFolders()
        autosave = objectWillChange.debounce(for: .seconds(0.5), scheduler: RunLoop.main).sink { [weak self] _ in self?.save() }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.save() } }
    }
    func save() {
        let s = Saved(projects: projects, current: current, folder: folder, tabs: tabs, active: active, workspaces: workspaces, workspace: workspace, theme: theme, drafts: drafts)
        let e = JSONEncoder(); e.outputFormatting = .sortedKeys
        func put(_ d: Data?, _ f: URL, _ last: inout Data) {
            guard let d, d != last else { return }
            try? FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
            if (try? d.write(to: f, options: .atomic)) != nil { last = d; try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: f.path(percentEncoded: false)) }
        }
        put(try? e.encode(s), Self.file, &lastSaved)
        put(try? e.encode(Dictionary(uniqueKeysWithValues: chats.map { ($0.key, Talk(says: $0.value, memo: memos[$0.key] ?? Memo())) })), Self.talkFile, &lastTalks)
    }

    /// AI 对话框只由小狗（或 ⌘J）开合，点别处、按 Esc 都不收；Esc 只关小窗口
    func watchClicks() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .otherMouseUp, .keyDown]) { [weak self] e in
            guard let self else { return e }
            if e.type == .leftMouseDown, self.onFolder, !self.covered, e.window?.toolbar != nil, e.locationInWindow.x > 240 { self.onFolder = false }   // 去右边干别的了
            if e.type == .otherMouseUp { if e.buttonNumber == 2, !self.covered, let t = self.pointed, self.tabs.contains(t) { self.close(t) }; return e }   // 中键点标签就关
            if e.type == .keyDown {
                let keys = e.modifierFlags.intersection([.command, .shift, .option, .control])
                if keys == .command, e.window?.toolbar != nil, !self.covered {
                    if e.keyCode == 51, !self.typing { self.deleteKey(); return nil }
                    if e.keyCode == 6, !self.typing, self.undelete() { return nil }
                    if let n = Int(e.charactersIgnoringModifiers ?? ""), (1...9).contains(n), !self.tabs.isEmpty { if n == 9 { self.open(self.tabs.last!) } else if n <= self.tabs.count { self.open(self.tabs[n - 1]) }; return nil }
                }
                guard e.keyCode == 53, e.window?.toolbar != nil, (e.window?.firstResponder as? NSTextView)?.hasMarkedText() != true else { return e }   // 正在拼音选字时，Esc 归输入法
                if self.closeTop() { return nil }
                if !self.picked.isEmpty, !self.typing { self.picked = []; return nil }
                return e
            }
            return e
        }
    }
    func applyTheme() { NSApp?.appearance = theme == .system ? nil : NSAppearance(named: theme == .dark ? .darkAqua : .aqua) }

    // MARK: 查找和修改

    private var pi: Int { projects.firstIndex { $0.id == current } ?? 0 }
    var project: Project { get { projects[pi] } set { projects[pi] = newValue } }
    var env: Env? { project.envs.first { $0.id == project.env } }
    var vars: [String: String] { Dictionary((env?.vars ?? []).filter { $0.on && !$0.key.isEmpty }.map { ($0.key, $0.value) }, uniquingKeysWith: { _, b in b }) }

    func find(_ id: UUID) -> (Int, Int, Int)? {
        for (p, pr) in projects.enumerated() { for (f, fo) in pr.folders.enumerated() {
            if let r = fo.reqs.firstIndex(where: { $0.id == id }) { return (p, f, r) } } }
        return nil
    }
    /// 侧栏里存着的那份
    func saved(_ id: UUID) -> Req? { find(id).map { projects[$0.0].folders[$0.1].reqs[$0.2] } }
    /// 正在用的那份：改过还没保存的优先
    func req(_ id: UUID) -> Req? { drafts[id]?.req ?? saved(id) }
    func dirty(_ id: UUID) -> Bool { drafts[id] != nil }
    /// 有值得保存的东西（空白的新标签不算）
    func unsaved(_ id: UUID) -> Bool { drafts[id].map { saved(id) != nil || !$0.req.isBlank } ?? false }
    func update(_ id: UUID, _ change: (inout Req) -> Void) {
        guard var r = req(id) else { return }
        let old = r; change(&r); guard r != old else { return }
        touched.insert(id); if peek == id { peek = nil }   // 动手改了，就留下来
        if r == saved(id) { drafts[id] = nil } else { drafts[id] = Draft(req: r, project: drafts[id]?.project ?? current, folder: drafts[id]?.folder) }   // 改回原样就不算改过
    }
    private func fresh(_ base: String, _ used: [String]) -> String { used.contains(base) ? (2...).lazy.map { "\(base) \($0)" }.first { !used.contains($0) }! : base }

    // MARK: 请求

    func open(_ id: UUID) {
        if !tabs.contains(id) { tabs.append(id) }
        active = id; onFolder = false
        if let l = find(id), projects[l.0].id == current { folder = projects[l.0].folders[l.1].id }
    }
    // MARK: 多选

    /// 在侧栏点了一个请求：平常是打开；按住 ⌘ 加进或去掉，按住 ⇧ 连着选一段（和访达一样，正开着的那个也算在里面）
    func tap(_ id: UUID, in list: [UUID]) {
        let keys = NSApp.currentEvent?.modifierFlags ?? []
        guard keys.contains(.command) || keys.contains(.shift) else { picked = []; anchor = id; onFolder = false; glance(id); return }
        if picked.isEmpty, let a = active, list.contains(a) { picked = [a]; anchor = a }
        if keys.contains(.shift), let a = anchor.flatMap({ list.firstIndex(of: $0) }), let b = list.firstIndex(of: id) { picked.formUnion(list[min(a, b)...max(a, b)]) }
        else { if picked.contains(id) { picked.remove(id) } else { picked.insert(id) }; anchor = id }
    }
    /// 选中的，按侧栏里的顺序
    var pickedReqs: [Req] { project.folders.flatMap(\.reqs).filter { picked.contains($0.id) } }
    func openPicked() { let ids = pickedReqs.map(\.id); picked = []; if let p = peek, ids.contains(p) { peek = nil }; ids.forEach(open) }
    func movePicked(to f: UUID) { let ids = pickedReqs.map(\.id); picked = []; ids.forEach { move($0, to: f) } }
    func deletePicked() {
        let rs = pickedReqs
        guard rs.count > 1 else { if let r = rs.first { delete(r.id) }; return }
        confirm("删除 \(rs.count) 个请求", rs.prefix(3).map(\.name).joined(separator: "、") + (rs.count > 3 ? " 等 \(rs.count) 个" : ""), icon: "trash") {
            var g: [Gone] = []
            for r in rs { if let l = self.find(r.id) { g.append(.req(r, self.projects[l.0].folders[l.1].id, l.2)); self.drop(r.id); self.projects[l.0].folders[l.1].reqs.remove(at: l.2) } }
            self.picked = []; self.gone.append(g)
        }
    }
    /// ⌘⌫：选了几个就删几个；刚点的是文件夹就删文件夹；不然删正开着的
    func deleteKey() { if !picked.isEmpty { deletePicked() } else if onFolder { deleteFolder(folder) } else if let id = active { delete(id) } }
    func renameKey() { if onFolder { renameFolder(folder) } else if let id = active { rename(id) } }
    func cloneKey() { if onFolder { cloneFolder(folder) } else if let id = active { clone(id) } }
    /// 点侧栏里的文件夹
    func enter(_ f: UUID) { folder = f; picked = []; onFolder = true }
    /// ⌘Z：找回最近一次删掉的
    func undelete() -> Bool {
        guard let g = gone.popLast() else { return false }
        for x in g.reversed() {
            switch x {
            case .req(let r, let f, let i):
                guard let p = find(inFolder: f)?.0 else { continue }
                if projects[p].id != current { switchTo(projects[p].id) }
                guard let q = find(inFolder: f) else { continue }
                projects[q.0].folders[q.1].reqs.insert(r, at: min(i, projects[q.0].folders[q.1].reqs.count)); folder = f; onFolder = false
            case .folder(let f, let p, let i):
                guard projects.contains(where: { $0.id == p }) else { continue }
                if p != current { switchTo(p) }
                project.folders.insert(f, at: min(i, project.folders.count)); folder = f.id; onFolder = true
            case .project(let p, let i): projects.insert(p, at: min(i, projects.count))
            }
        }
        return true
    }
    private func find(inFolder f: UUID) -> (Int, Int)? { for (p, x) in projects.enumerated() { if let k = x.folders.firstIndex(where: { $0.id == f }) { return (p, k) } }; return nil }

    /// 从侧栏点开：先当“看看”，再点别的就换掉它；双击、修改或发送过就留下来
    func glance(_ id: UUID) {
        if tabs.contains(id) { if peek == id, NSApp.currentEvent?.clickCount == 2 { peek = nil } }
        else {
            if let p = peek, let i = tabs.firstIndex(of: p), drafts[p] == nil { tabs[i] = id }
            peek = id
        }
        open(id)
    }
    /// 关标签。没保存的先问；空白的新请求直接关
    func close(_ id: UUID, then: @escaping () -> Void = {}) {
        guard let d = drafts[id], unsaved(id) else { shut(id); then(); return }
        if saved(id) == nil { save(id, drop: { self.shut(id); then() }) { self.shut(id); then() }; return }   // 新请求：要不要保存、叫什么、放哪，一页问完
        active = id
        prompt = Prompt(title: "保存修改", what: d.req.name, method: d.req.method, ok: "保存", alt: "不保存", altRun: { self.shut(id); then() }) { _ in self.save(id) { self.shut(id); then() } }
    }
    /// ⌘S。新请求先起名字、选文件夹，存好才出现在侧栏；存过的直接盖上去
    /// drop 有值表示是关标签时问的，多一个“不保存”
    func save(_ id: UUID, drop: (() -> Void)? = nil, then: @escaping () -> Void = {}) {
        guard let d = drafts[id] else { then(); return }
        if let l = find(id) { projects[l.0].folders[l.1].reqs[l.2] = d.req; drafts[id] = nil; flash("save"); then(); return }
        if let p = projects.first(where: { $0.id == d.project }), p.id != current { switchTo(p.id) }
        active = id
        let fs = project.folders
        saveTo = fs.first { $0.id == d.folder }?.id ?? fs.first { $0.id == folder }?.id ?? fs.first?.id
        prompt = Prompt(title: drop == nil ? "保存请求" : "关闭前保存", method: d.req.method, field: d.req.name, ok: "保存", folders: true, alt: drop == nil ? nil : "不保存", altRun: drop ?? {}) { name in
            if self.project.folders.isEmpty { self.project.folders.append(Folder(name: "未分组", reqs: [], tint: 0)) }
            let f = self.project.folders.firstIndex { $0.id == self.saveTo } ?? 0
            var r = self.drafts[id]?.req ?? d.req; r.name = name
            self.project.folders[f].reqs.append(r); self.drafts[id] = nil; self.folder = self.project.folders[f].id; self.flash("save"); then()
        }
    }
    private func shut(_ id: UUID) {
        if saved(id) == nil { wipe(id) }; drafts[id] = nil   // 没存过的，聊天也一起放下
        guard let i = tabs.firstIndex(of: id) else { return }
        tabs.remove(at: i); closed.append(id)
        if active == id { if tabs.isEmpty { active = nil } else { open(tabs[min(i, tabs.count - 1)]) } }
    }
    /// 一次关好几个：没保存的列出来一起问（和原版退出时的提示一样），then 在都关掉以后才做
    func close(many ids: [UUID], quit: Bool = false, then: @escaping () -> Void = {}) {
        let bad = ids.filter(unsaved)
        guard bad.count > (quit ? 0 : 1) else {
            for i in ids where !bad.contains(i) { shut(i) }
            if let b = bad.first { close(b, then: then) } else { then() }; return
        }
        let names = bad.prefix(3).compactMap { req($0)?.name }.joined(separator: "、") + (bad.count > 3 ? " 等 \(bad.count) 个" : "") + " 尚未保存"
        prompt = Prompt(title: "\(bad.count) 个请求尚未保存", what: names, icon: "square.and.arrow.down", ok: bad.count == 1 ? "保存" : "全部保存", alt: "不保存", altRun: { for i in ids { if quit, self.saved(i) != nil { self.drafts[i] = nil } else { self.shut(i) } }; then() }) { _ in
            self.saveEach(bad) { if !quit { for i in ids { self.shut(i) } }; then() }
        }
    }
    func saveAll() { saveEach(allUnsaved) {} }
    /// 存过的直接盖上去；新的一个个起名，中途取消就停下
    private func saveEach(_ ids: [UUID], then: @escaping () -> Void) {
        @MainActor func next(_ rest: [UUID]) {
            guard let x = rest.first else { then(); return }
            self.save(x) { next(Array(rest.dropFirst())) }
        }
        next(ids.sorted { saved($0) != nil && saved($1) == nil })
    }
    func reopen() { while let id = closed.popLast() { if saved(id) != nil, !tabs.contains(id) { open(id); return } } }
    /// 前一个、后一个标签，到头就绕回来
    func step(_ d: Int) { if let i = active.flatMap({ tabs.firstIndex(of: $0) }) { open(tabs[(i + d + tabs.count) % tabs.count]) } }
    /// 正在打字时，⌘⌫ 还是系统原来的“删到行首”，免得改着地址把请求删了
    var typing: Bool { (NSApp.windows.first { $0.toolbar != nil }?.firstResponder as? NSTextView)?.isEditable == true }
    func revert(_ id: UUID) { if saved(id) != nil { drafts[id] = nil } }
    /// 所有项目里没保存的
    var allUnsaved: [UUID] { (tabs + projects.flatMap { $0.tabs ?? [] }).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }.filter(unsaved) }
    func duplicate(_ id: UUID) { if let r = req(id) { var c = r.copy; c.name = fresh(r.name + " 副本", project.folders.flatMap(\.reqs).map(\.name) + drafts.values.map(\.req.name)); drafts[c.id] = Draft(req: c, project: current, folder: find(id).map { projects[$0.0].folders[$0.1].id }); open(c.id) } }
    func move(_ id: UUID, to f: UUID) {
        guard let l = find(id), let t = projects[l.0].folders.firstIndex(where: { $0.id == f }), t != l.1 else { return }
        projects[l.0].folders[t].reqs.append(projects[l.0].folders[l.1].reqs.remove(at: l.2))
        if active == id { folder = f }
    }
    /// 没存过、没填东西、没发过也没聊过的新标签
    private func untouched(_ id: UUID) -> Bool { saved(id) == nil && !touched.contains(id) && drafts[id]?.req.isBlank == true && drafts[id]?.req.method == "GET" && results[id] == nil && errors[id] == nil && jobs[id] == nil && chats[id]?.isEmpty ?? true }
    func newRequest() {
        // 已经有一个空白的了：跳过去弹一下，不再多开
        if let id = tabs.first(where: untouched) { drafts[id]?.folder = project.folders.first { $0.id == folder }?.id; open(id); poke = (id, poke.1 + 1); typeURL += 1; return }
        let all = project.folders.flatMap(\.reqs), here = project.folders.first { $0.id == folder }
        // 地址开头沿用这个文件夹里最近一个请求的，少打几个字
        let host = (here?.reqs.last ?? all.last)?.host ?? ""
        let r = Req(name: fresh("新请求", all.map(\.name) + drafts.values.map(\.req.name)), host: host.isEmpty ? "http://localhost:8080" : host)
        drafts[r.id] = Draft(req: r, project: current, folder: here?.id)   // 先只开在标签里，保存了才进侧栏
        open(r.id); typeURL += 1
    }
    func setURL(_ id: UUID, _ text: String) {
        update(id) { r in
            let old = r.params; r.params = []; fill(&r, url: text.trimmingCharacters(in: .whitespaces))
            r.params += old.filter { !$0.on }
        }
    }
    func rename(_ id: UUID) { guard saved(id) != nil else { save(id); return }
        ask("重命名请求", saved(id)!.name, method: saved(id)!.method) { n in
            if let l = self.find(id) { self.projects[l.0].folders[l.1].reqs[l.2].name = n }
            self.drafts[id]?.req.name = n
        }
    }
    func clone(_ id: UUID) {
        guard let l = find(id) else {
            duplicate(id); return
        }
        var c = (req(id) ?? Req()).copy
        c.name = fresh(c.name + " 副本", projects[l.0].folders.flatMap(\.reqs).map(\.name))
        projects[l.0].folders[l.1].reqs.insert(c, at: l.2 + 1); open(c.id)
    }
    func delete(_ id: UUID) {
        guard let r = req(id) else { return }
        let go = { guard let l = self.find(id) else { self.shut(id); return }; self.gone.append([.req(self.saved(id)!, self.projects[l.0].folders[l.1].id, l.2)]); self.drop(id); self.projects[l.0].folders[l.1].reqs.remove(at: l.2); self.picked.remove(id) }
        if saved(id) == nil, r.isBlank, chats[id]?.isEmpty ?? true { go() } else { confirm("删除请求", r.name, method: r.method, go) }   // 空白的新标签没什么可丢，不问
    }
    private func drop(_ id: UUID) { drafts[id] = nil; shut(id); wipe(id) }
    private func wipe(_ id: UUID) { jobs[id]?.cancel(); jobs[id] = nil; results[id] = nil; errors[id] = nil; if thinking == id { stopAI() }; forget(id) }
    func forget(_ id: UUID) { chats[id] = nil; memos[id] = nil }

    // MARK: 文件夹

    @discardableResult func addFolder(_ name: String) -> UUID { let f = Folder(name: name, reqs: [], tint: freshTint()); project.folders.append(f); return f.id }
    func newFolder() {
        ask("新建文件夹", fresh("新文件夹", project.folders.map(\.name)), icon: "folder.badge.plus", ok: "新建") { self.folder = self.addFolder($0) }
    }
    /// 给新文件夹挑颜色：用得最少的那个，并且不和最后一个重样
    private func freshTint() -> Int {
        let used = project.folders.compactMap(\.tint)
        return C.tints.indices.filter { $0 != used.last || C.tints.count == 1 }.min { a, b in used.count { $0 == a } < used.count { $0 == b } } ?? 0
    }
    /// 以前的和导入的文件夹还没有颜色，补上
    func tintFolders() { for p in projects.indices { for f in projects[p].folders.indices where projects[p].folders[f].tint == nil {
        let before = f > 0 ? projects[p].folders[f - 1].tint : nil
        projects[p].folders[f].tint = ((before ?? -1) + 1) % C.tints.count
    } } }
    func paint(_ id: UUID, _ t: Int) { if let i = project.folders.firstIndex(where: { $0.id == id }) { project.folders[i].tint = t } }
    func renameFolder(_ id: UUID) { if let f = project.folders.first(where: { $0.id == id }) { ask("重命名文件夹", f.name, icon: "folder") { n in if let i = self.project.folders.firstIndex(where: { $0.id == id }) { self.project.folders[i].name = n } } } }
    func cloneFolder(_ id: UUID) {
        guard let i = project.folders.firstIndex(where: { $0.id == id }) else { return }
        let o = project.folders[i], f = Folder(name: fresh(o.name + " 副本", project.folders.map(\.name)), reqs: o.reqs.map(\.copy), tint: freshTint())
        project.folders.insert(f, at: i + 1); folder = f.id
    }
    func deleteFolder(_ id: UUID) {
        guard let f = project.folders.first(where: { $0.id == id }) else { return }
        let go = {
            self.gone.append([.folder(f, self.current, self.project.folders.firstIndex { $0.id == id } ?? 0)])
            f.reqs.forEach { self.drop($0.id) }; self.project.folders.removeAll { $0.id == id }
            if self.folder == id { self.folder = self.project.folders.first?.id ?? self.folder }; self.onFolder = false
        }
        confirm("删除文件夹", f.reqs.isEmpty ? f.name : "\(f.name) 及其中的 \(f.reqs.count) 个请求", go)
    }

    // MARK: 项目

    func switchTo(_ id: UUID) {
        picking = false; tintFolders()
        guard id != current, let i = projects.firstIndex(where: { $0.id == id }) else { return }
        project.used = .now; project.tabs = tabs; project.active = active
        var p = projects.remove(at: i); p.used = .now; projects.insert(p, at: 0)
        current = p.id; peek = nil; picked = []
        tabs = (p.tabs ?? []).filter { req($0) != nil }; active = nil
        if let a = p.active.flatMap({ tabs.contains($0) ? $0 : nil }) ?? tabs.first { open(a); return }   // 上次开着的标签还在
        // 一进项目就有东西可用：打开第一个请求；一个都没有就直接给个空白的
        if let f = p.folders.first(where: { !$0.reqs.isEmpty }) { folder = f.id; open(f.reqs[0].id) } else { if let f = p.folders.first { folder = f.id }; newRequest() }
    }
    func create(_ name: String) {
        let p = Project(name: name, workspace: workspace, folders: [])
        projects.append(p); switchTo(p.id)
    }
    func remove(_ id: UUID) {
        guard projects.count > 1, let p = projects.first(where: { $0.id == id }) else { return }
        confirm("移除项目", p.source == nil ? p.name + " 及其中的全部请求" : p.name + " 及在此处的修改，原文件不受影响", icon: "shippingbox", ok: p.source == nil ? "删除" : "移除") {
            if id == self.current, let o = self.projects.first(where: { $0.id != id }) { let keep = self.picking; self.switchTo(o.id); self.picking = keep }
            p.folders.flatMap(\.reqs).forEach { self.drop($0.id) }; self.drafts.filter { $0.value.project == id }.keys.forEach { self.drop($0) }
            if let i = self.projects.firstIndex(where: { $0.id == id }) { self.gone.append([.project(self.projects[i], i)]); self.projects.remove(at: i) }
        }
    }
    func renameProject(_ id: UUID) { if let p = projects.first(where: { $0.id == id }) { ask("重命名项目", p.name, icon: "shippingbox") { n in if let i = self.projects.firstIndex(where: { $0.id == id }) { self.projects[i].name = n } } } }
    func moveProject(_ id: UUID, to w: String) { if let i = projects.firstIndex(where: { $0.id == id }) { projects[i].workspace = w } }

    // MARK: 工作区

    func addWorkspace() { ask("新建工作区", fresh("新工作区", workspaces), icon: "square.stack", ok: "新建") { n in if !self.workspaces.contains(n) { self.workspaces.append(n) }; self.workspace = n; self.picking = true } }
    func renameWorkspace(_ name: String? = nil) {
        let old = name ?? workspace
        ask("重命名工作区", old, icon: "square.stack") { n in
            guard n != old else { return }
            guard !self.workspaces.contains(n) else { self.tell("工作区 \(n) 已存在", "请使用其他名称"); return }
            self.workspaces = self.workspaces.map { $0 == old ? n : $0 }; if self.workspace == old { self.workspace = n }
            for i in self.projects.indices where self.projects[i].workspace == old { self.projects[i].workspace = n }
        }
    }
    func deleteWorkspace(_ name: String? = nil) {
        let old = name ?? workspace, n = projects.filter { $0.workspace == old }.count
        guard let to = workspaces.first(where: { $0 != old }) else { return }
        let go = {
            for i in self.projects.indices where self.projects[i].workspace == old { self.projects[i].workspace = to }
            self.workspaces.removeAll { $0 == old }; if self.workspace == old { self.workspace = to }
        }
        if n == 0 { go() } else { confirm("删除工作区", "\(old)，其中的 \(n) 个项目将移至 \(to)", icon: "square.stack", go) }
    }

    // MARK: 环境

    /// 打开环境窗口；一个都没有时先给一个，不让人对着空窗口
    func openEnv() { if project.envs.isEmpty { addEnv() }; editingEnv = true }
    func renameEnv(_ id: UUID) { if let e = project.envs.first(where: { $0.id == id }) { ask("重命名环境", e.name, icon: "globe") { n in if let i = self.project.envs.firstIndex(where: { $0.id == id }) { self.project.envs[i].name = n } } } }
    func cloneEnv(_ id: UUID) {
        guard let i = project.envs.firstIndex(where: { $0.id == id }) else { return }
        var e = project.envs[i]; e.id = UUID(); e.name = fresh(e.name + " 副本", project.envs.map(\.name))
        project.envs.insert(e, at: i + 1); project.env = e.id
    }
    func deleteEnv(_ id: UUID) {
        guard let e = project.envs.first(where: { $0.id == id }) else { return }
        let go = { self.project.envs.removeAll { $0.id == id }; if self.project.env == id { self.project.env = self.project.envs.first?.id } }
        if e.vars.allSatisfy({ $0.key.isEmpty && $0.value.isEmpty }) { go() } else { confirm("删除环境", "\(e.name) 及其中的 \(e.vars.count) 个变量", icon: "globe", go) }
    }
    func addEnv() { let e = Env(name: fresh("新环境", project.envs.map(\.name)), vars: [Param(key: "host", value: "http://localhost:8080")]); project.envs.append(e); project.env = e.id }

    // MARK: 发送

    func send() {
        guard let id = active, let r = req(id) else { return }
        if let j = jobs[id] { j.cancel(); jobs[id] = nil; return }
        errors[id] = nil
        if peek == id { peek = nil }   // 发送过就不再是“看看”了
        let built: Built
        do { built = try build(r, vars) } catch { errors[id] = error as? Oops; return }
        jobs[id] = Task {
            do {
                let res = try await Task.detached(priority: .userInitiated, operation: { try await perform(built) }).valueCancelling
                if !Task.isCancelled { results[id] = res; jobs[id] = nil }
            } catch { if !Task.isCancelled { errors[id] = error as? Oops; jobs[id] = nil } }
        }
    }
    func copyCode(_ make: (Built) -> String) {
        guard let id = active, let r = req(id) else { return }
        do { copy("code", make(try build(r, vars))) } catch { errors[id] = error as? Oops }
    }
    func saveResponse(_ id: UUID) {
        guard let r = results[id] else { return }
        let p = NSSavePanel(), ext = r.type.contains("json") ? "json" : r.type.contains("html") ? "html" : r.type.hasPrefix("image/") ? String(r.type.dropFirst(6).prefix { $0.isLetter }) : "txt"
        p.nameFieldStringValue = "\(req(id)?.name ?? "响应").\(ext)"
        if p.runModal() == .OK, let u = p.url { do { try r.data.write(to: u) } catch { tell("保存失败", error.localizedDescription) } }
    }
}

extension Task where Failure == Error {
    /// 外面取消时，里面的网络请求也一起停
    var valueCancelling: Success { get async throws { try await withTaskCancellationHandler { try await value } onCancel: { cancel() } } }
}
