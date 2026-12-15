import SwiftUI

/// 去掉标题栏文字，用空工具条把红黄绿按钮放到合适的高度
struct WindowSetup: NSViewRepresentable {
    @Binding var full: Bool
    /// 窗口必须整个落在屏幕可用范围内：太大就缩小，伸出去的就挪回来
    @MainActor static func fit(_ w: NSWindow) {
        guard !w.styleMask.contains(.fullScreen), let v = (w.screen ?? NSScreen.main)?.visibleFrame else { return }
        var f = w.frame
        f.size.width = min(f.width, v.width); f.size.height = min(f.height, v.height)
        f.origin.x = min(max(f.minX, v.minX), v.maxX - f.width)
        f.origin.y = min(max(f.minY, v.minY), v.maxY - f.height)
        if f != w.frame { w.setFrame(f, display: true, animate: true) }
    }
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async {
            guard let w = v.window else { return }
            w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden
            w.styleMask.insert(.fullSizeContentView)
            let t = NSToolbar()
            w.toolbar = t; w.toolbarStyle = .unified
            w.isOpaque = false; w.backgroundColor = .clear
            if let b = w.standardWindowButton(.closeButton) { b.target = NSApp.delegate; b.action = Selector(("quit")) }   // 点红叉也走“退出前先问”
            // 全屏时系统会把这条空工具条画成不透明的横条，盖住标签栏；进全屏先藏起来，出来再放回
            let c = NotificationCenter.default
            func set(_ on: Bool) { w.toolbar?.isVisible = !on; full = on }
            for (n, on) in [(NSWindow.willEnterFullScreenNotification, true), (NSWindow.didEnterFullScreenNotification, true), (NSWindow.willExitFullScreenNotification, false), (NSWindow.didExitFullScreenNotification, false)] {
                c.addObserver(forName: n, object: w, queue: .main) { _ in MainActor.assumeIsolated { set(on) } }
            }
            for s in [0, 0.5, 1.5] { DispatchQueue.main.asyncAfter(deadline: .now() + s) { if w.styleMask.contains(.fullScreen) { set(false); set(true) } } }
            // 全屏出来后窗口可能比屏幕大、或有一截伸到屏幕外（右边的 AI 面板就被切掉了）：退出全屏、换屏幕、刚打开时都挪回屏幕里
            for n in [NSWindow.didExitFullScreenNotification, NSWindow.didChangeScreenNotification] {
                c.addObserver(forName: n, object: w, queue: .main) { _ in MainActor.assumeIsolated { for d in [0.1, 0.8] { DispatchQueue.main.asyncAfter(deadline: .now() + d) { MainActor.assumeIsolated { Self.fit(w) } } } } }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { MainActor.assumeIsolated { Self.fit(w) } }
        }
        return v
    }
    func updateNSView(_ v: NSView, context: Context) {}
}

/// 退出前，没保存的先问一遍
@MainActor final class Quitter: NSObject, NSApplicationDelegate {
    static weak var model: Model?
    static var sure = false
    func applicationShouldTerminate(_ app: NSApplication) -> NSApplication.TerminateReply {
        guard !Self.sure, let m = Self.model, case let ids = m.allUnsaved, !ids.isEmpty else { return .terminateNow }
        m.closePanels(); app.windows.first { $0.toolbar != nil }?.makeKeyAndOrderFront(nil)
        m.close(many: ids, quit: true) { Self.sure = true; NSApp.terminate(nil) }
        return .terminateCancel
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }
    @objc func quit() { NSApp.terminate(nil) }
}

@main struct PreviewApp: App {
    @NSApplicationDelegateAdaptor(Quitter.self) private var quitter
    @StateObject private var m = Model()
    // 不用系统的“恢复上次的窗口”：它会带着全屏启动，还可能记成“没有窗口”而点开没反应。内容有自己的存盘
    init() { UserDefaults.standard.register(defaults: ["ApplePersistenceIgnoreState": true, "NSQuitAlwaysKeepsWindows": false]) }
    /// 菜单栏里的一项：有小窗口要回答时不理，别的小窗口先收起来
    private func key(_ t: String, _ k: KeyEquivalent, _ mod: EventModifiers = .command, _ run: @escaping () -> Void) -> some View {
        Button(t) { if m.prompt == nil { m.closePanels(); run() } }.keyboardShortcut(k, modifiers: mod)
    }
    var body: some Scene {
        Window("Bruno Demo", id: "main") {
            Root().environmentObject(m).frame(minWidth: 1080, minHeight: 620).background(WindowSetup(full: $m.full))
                .onAppear {
                    // 检查用：open App --args -show picker,new,ai,light -file 路径
                    let show = (UserDefaults.standard.string(forKey: "show") ?? "").split(separator: ",")
                    if show.contains("light") { m.theme = .light } else { m.applyTheme() }
                    Quitter.model = m; m.watchClicks(); SampleServer.shared.start(); ChatLog.splitOld()
                    if let f = UserDefaults.standard.string(forKey: "file") { m.load(URL(filePath: f)) }
                    m.picking = show.contains("picker") || show.contains("new"); m.aiOpen = show.contains("ai")
                    if let q = UserDefaults.standard.string(forKey: "ask") { Task { m.send(); try? await Task.sleep(for: .seconds(1)); for x in q.split(separator: "|") { m.askAI(String(x)); try? await Task.sleep(for: .seconds(1.2)) } } }
                    if show.contains("new") { m.creating = true }
                    if show.contains("env") { m.openEnv() }
                }
        }
        .windowStyle(.hiddenTitleBar).defaultSize(width: 1280, height: 800)
        .commands {
            CommandGroup(replacing: .appSettings) {}
            CommandGroup(replacing: .help) {}; CommandGroup(replacing: .sidebar) {}
            CommandMenu("请求") {
                key("新建请求", "n") { m.newRequest() }
                key("新建文件夹…", "n", [.command, .shift]) { m.newFolder() }
                Divider()
                Button("保存") { if m.prompt == nil, let id = m.active { m.save(id) } }.keyboardShortcut("s")
                key("全部保存", "s", [.command, .shift]) { m.saveAll() }
                key("编辑地址", "l") { if m.active != nil { m.typeURL += 1 } }
                key("重命名…", "r") { m.renameKey() }
                key("克隆", "d") { m.cloneKey() }
                key("复制为 cURL", "c", [.command, .shift]) { if m.active != nil { m.copyCode(\.curl) } }
                Divider()
                Button("删除…") {
                    if m.typing { (NSApp.keyWindow?.firstResponder as? NSTextView)?.deleteToBeginningOfLine(nil) } else if !m.covered { m.deleteKey() }
                }.keyboardShortcut(.delete)
            }
            CommandMenu("标签") {
                Button("关闭标签") { if m.closeTop() {} else if let id = m.active { m.close(id) } else { NSApp.terminate(nil) } }.keyboardShortcut("w")
                key("全部关闭", "w", [.command, .shift]) { m.close(many: m.tabs) }
                key("恢复关闭的标签", "t", [.command, .shift]) { m.reopen() }
                Divider()
                key("上一个标签", "[", [.command, .shift]) { m.step(-1) }
                key("下一个标签", "]", [.command, .shift]) { m.step(1) }
            }
            CommandMenu("查看") {
                key("搜索请求", "f") { if m.sidebar { m.searching.toggle() } else { m.sidebar = true; m.searching = true } }
                Button("切换项目") { if m.prompt == nil { m.picking.toggle() } }.keyboardShortcut("k")
                Button("管理环境…") { if m.prompt == nil { if m.editingEnv { m.editingEnv = false } else { m.openEnv() } } }.keyboardShortcut("e")
                key("AI 助手", "j") { m.aiOpen.toggle() }
                Button("显示或隐藏侧栏") { m.sidebar.toggle() }.keyboardShortcut("b")
            }
        }
    }
}
