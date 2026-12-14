import SwiftUI

/// 所有小窗口共用的外壳：同一种毛玻璃、同一个位置、都能拖着走、点外面就关
struct Floating<Content: View>: View {
    let width: CGFloat, height: CGFloat?
    var top: CGFloat = 150
    var corner = false   // 从左下角展开的那种：靠左下摆，后面的遮罩由 Root 另外画，免得跟着一起缩放
    let close: () -> Void
    @ViewBuilder let content: Content
    @State private var offset = CGSize.zero
    @State private var start = CGSize.zero
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 28, style: .continuous) }
    var body: some View {
        ZStack(alignment: corner ? .bottomLeading : .top) {
            if corner { Color.clear.allowsHitTesting(false) } else { Scrim(close: close) }
            content.frame(width: width, height: height)
                .contentShape(shape).onTapGesture {}   // 点在窗口空白处不算点外面
                .frost(shape).offset(offset)
                .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .global)
                    .onChanged { offset = CGSize(width: start.width + $0.translation.width, height: start.height + $0.translation.height) }
                    .onEnded { _ in start = offset })
                .padding(.top, corner ? 0 : top).padding(.leading, corner ? 12 : 0).padding(.bottom, corner ? 62 : 0)
        }
    }
}
struct Scrim: View { let close: () -> Void; var body: some View { Color.black.opacity(0.06).contentShape(Rectangle()).onTapGesture(perform: close) } }

/// 起名字、确认删除、要不要保存、报错，都是地址栏下面的一条胶囊：左边是哪个东西，右边是能做的事，没有标题和说明
struct Prompt: Identifiable {
    let id = UUID()
    var title: String            // 给读屏用，也方便认出是哪一种
    var what = ""                // 胶囊上显示的那句
    var method: String? = nil, icon: String? = nil
    var field: String? = nil, ok = "确定", danger = false, only = false, folders = false, keys = false, alt: String? = nil, altRun: () -> Void = {}
    var run: (String) -> Void = { _ in }
}
extension Model {
    func ask(_ title: String, _ initial: String, icon: String = "pencil", method: String? = nil, ok: String = "重命名", _ run: @escaping (String) -> Void) { prompt = Prompt(title: title, method: method, icon: icon, field: initial, ok: ok, run: run) }
    func confirm(_ title: String, _ what: String, icon: String = "folder", method: String? = nil, ok: String = "删除", _ run: @escaping () -> Void) { prompt = Prompt(title: title, what: what, method: method, icon: icon, ok: ok, danger: true) { _ in run() } }
    func tell(_ title: String, _ text: String) { prompt = Prompt(title: title, what: title + "，" + text, icon: "exclamationmark.triangle", only: true) }
    func answer(_ p: Prompt, _ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard prompt?.id == p.id, p.field == nil || !t.isEmpty else { return }
        prompt = nil; p.run(t)
    }
    /// 关掉最上面的一层；没有可关的就返回 false。Esc 和 ⌘W 都走这里
    func closeTop() -> Bool {
        if prompt != nil { prompt = nil } else if creating { creating = false } else if picking { picking = false }
        else if editingEnv { editingEnv = false } else { return false }
        return true
    }
    func closePanels() { picking = false; editingEnv = false }
    var covered: Bool { prompt != nil || picking || editingEnv }

    /// 复制并让对应的按钮变成对勾一会儿
    func copy(_ tag: String, _ put: (NSPasteboard) -> Void) {
        let b = UserDefaults.standard.string(forKey: "board").map { NSPasteboard(name: .init($0)) } ?? .general   // -board 测试时不碰真剪贴板
        b.clearContents(); put(b); flash(tag)
    }
    func flash(_ tag: String) {
        copied = tag
        Task { try? await Task.sleep(for: .seconds(1.5)); if copied == tag { copied = nil } }
    }
    func copy(_ tag: String, _ text: String) { copy(tag) { $0.setString(text, forType: .string) } }
}

struct PromptView: View {
    @EnvironmentObject var m: Model
    let p: Prompt
    @State private var text = ""
    @State private var adding = false      // 保存时正在给新文件夹起名
    @State private var folder = ""
    @FocusState private var focus: Bool
    @FocusState private var folderFocus: Bool
    private var ready: Bool { p.field == nil || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private func done() {
        guard ready else { return }
        let n = folder.trimmingCharacters(in: .whitespaces)
        if adding, !n.isEmpty { m.saveTo = m.addFolder(n) }
        m.answer(p, text)
    }
    var body: some View {
        if p.keys { Floating(width: 340, height: nil, top: 120, close: { m.prompt = nil }) { KeyList().padding(.horizontal, 24).padding(.vertical, 18).background { Button("") { m.prompt = nil }.keyboardShortcut(.defaultAction).opacity(0).accessibilityHidden(true) } } }
        else {
            ZStack(alignment: .top) {
                Scrim { if p.alt == nil { m.prompt = nil } }   // 问要不要保存时，点外面不算回答
                strip.padding(.top, 164)
            }.onAppear { text = p.field ?? ""; if p.field != nil { grab($focus) } }
        }
    }
    private var strip: some View {
        HStack(spacing: 0) {
            HStack(spacing: 10) {
                if let x = p.method { MethodTag(method: x) } else if let i = p.icon { Image(systemName: i).font(.system(size: 13, weight: .medium)).foregroundStyle(C.sub) }
                if p.field != nil { TextField("名称", text: $text).textFieldStyle(.plain).focused($focus).onSubmit(done).frame(width: 190) }
                else { Text(p.what).fontWeight(.medium).lineLimit(3).fixedSize(horizontal: false, vertical: true) }
            }.padding(.trailing, 18)
            if p.folders { place.padding(.trailing, 8) }
            if let a = p.alt { CapButton(a, C.dangerText) { m.prompt = nil; p.altRun() } }
            if !p.only { CapButton(p.danger ? "取消" : "取消") { m.prompt = nil } }
            CapButton(p.ok, p.danger ? C.dangerText : p.only ? C.fg : C.confirmText, action: done).keyboardShortcut(.defaultAction).disabled(!ready).opacity(ready ? 1 : 0.4)
        }
        .padding(.leading, 20).padding(.trailing, 6).frame(minHeight: 46).padding(.vertical, p.only ? 4 : 0)
        .frame(maxWidth: 680).fixedSize(horizontal: true, vertical: true)
        .frost(RoundedRectangle(cornerRadius: 23, style: .continuous), light: true)
        .accessibilityElement(children: .contain).accessibilityLabel(p.title)
    }
    /// 放进哪个文件夹，也能当场新建
    @ViewBuilder private var place: some View {
        Rectangle().fill(Color.primary.opacity(0.13)).frame(width: 1, height: 18).padding(.trailing, 14)
        if adding {
            HStack(spacing: 8) {
                Image(systemName: "folder.badge.plus").foregroundStyle(C.sub)
                TextField("新文件夹", text: $folder).textFieldStyle(.plain).focused($folderFocus).onSubmit(done).frame(width: 110).onExitCommand { adding = false; folder = "" }
            }
        } else {
            let f = m.project.folders.first { $0.id == m.saveTo }
            Menu {
                SwiftUI.Picker("文件夹", selection: $m.saveTo) { ForEach(m.project.folders) { Text($0.name).tag(Optional($0.id)) } }.pickerStyle(.inline)
                Divider()
                Button("新建文件夹…") { adding = true; grab($folderFocus) }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "folder.fill").foregroundStyle(C.tints[(f?.tint ?? 0) % C.tints.count].1)
                    Text(f?.name ?? "未分组"); Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(C.sub)
                }.frame(height: Size.outer).contentShape(Rectangle())
            }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel("保存到文件夹")
        }
    }
}

/// 快捷键一览，和菜单栏里的一致
struct KeyList: View {
    private let groups: [[(String, String)]] = [
        [("发送", "⌘ ↩"), ("新建请求", "⌘ N"), ("保存", "⌘ S"), ("全部保存", "⇧ ⌘ S"), ("编辑地址", "⌘ L"), ("重命名", "⌘ R"), ("克隆", "⌘ D"), ("复制为 cURL", "⇧ ⌘ C"), ("删除", "⌘ ⌫"), ("恢复删除的内容", "⌘ Z")],
        [("关闭标签", "⌘ W"), ("全部关闭", "⇧ ⌘ W"), ("恢复关闭的标签", "⇧ ⌘ T"), ("切换到指定标签", "⌘ 1–8"), ("最后一个标签", "⌘ 9"), ("上一个 / 下一个标签", "⇧ ⌘ [ ]")],
        [("多选请求", "⌘ 点击"), ("连续选择", "⇧ 点击"), ("搜索请求", "⌘ F"), ("新建文件夹", "⇧ ⌘ N"), ("切换项目", "⌘ K"), ("管理环境", "⌘ E"), ("AI 助手", "⌘ J"), ("显示或隐藏侧栏", "⌘ B")],
    ]
    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(groups.indices, id: \.self) { g in
                    if g > 0 { Rectangle().fill(Color.primary.opacity(0.1)).frame(height: 1).padding(.vertical, 8) }
                    ForEach(groups[g], id: \.0) { k in HStack { Text(k.0); Spacer(); Text(k.1).foregroundStyle(C.sub) }.frame(height: 28) }
                }
            }
        }.scrollIndicators(.never).frame(height: 380)
    }
}

/// 请求的右键菜单：侧栏和顶部标签用同一份
struct ReqMenu: View {
    @EnvironmentObject var m: Model
    let id: UUID
    var tab = false
    var body: some View {
        if !tab, m.picked.count > 1, m.picked.contains(id) {
            let n = m.picked.count
            Button("打开 \(n) 个") { m.openPicked() }
            Menu("移到") { ForEach(m.project.folders) { f in Button(f.name) { m.movePicked(to: f.id) } } }
            Divider(); Button("删除 \(n) 个", role: .destructive) { m.deletePicked() }
        } else { one }
    }
    @ViewBuilder private var one: some View {
        if tab {
            let i = m.tabs.firstIndex(of: id) ?? 0
            Button("关闭") { m.close(id) }
            Button("关闭其他标签") { m.close(many: m.tabs.filter { $0 != id }) }.disabled(m.tabs.count < 2)
            Button("关闭左侧标签") { m.close(many: Array(m.tabs.prefix(i))) }.disabled(i == 0)
            Button("关闭右侧标签") { m.close(many: Array(m.tabs.dropFirst(i + 1))) }.disabled(i >= m.tabs.count - 1)
            Button("关闭已保存的标签") { m.close(many: m.tabs.filter { !m.dirty($0) }) }
            Button("全部关闭") { m.close(many: m.tabs) }
            Divider()
        }
        let kept = m.saved(id) != nil
        if m.dirty(id) { Button("保存") { m.save(id) } }
        if kept, m.dirty(id) { Button("放弃修改") { m.revert(id) } }
        if kept { Button("重命名…") { m.rename(id) } }
        if kept { Button("克隆") { m.clone(id) } }
        if tab { Button("复制为新标签") { m.duplicate(id) } }
        let others = m.project.folders.filter { f in !f.reqs.contains { $0.id == id } }
        if kept, !others.isEmpty { Menu("移到") { ForEach(others) { f in Button(f.name) { m.move(id, to: f.id) } } } }
        if kept { Divider(); Button("删除", role: .destructive) { m.delete(id) } }
    }
}
