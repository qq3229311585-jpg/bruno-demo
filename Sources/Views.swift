import SwiftUI

// MARK: 颜色

func hex(_ v: UInt, _ a: Double = 1) -> Color {
    Color(.sRGB, red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255, opacity: a)
}
func dyn(_ light: UInt, _ dark: UInt) -> Color {
    func ns(_ v: UInt) -> NSColor { NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1) }
    return Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? ns(dark) : ns(light) })
}
enum C {
    static let fg = dyn(0x23262c, 0xe4e6ea), sub = dyn(0x565c66, 0xa3a9b3)
    static let req = dyn(0xf5f6f8, 0x1d2025), res = dyn(0xffffff, 0x16181c)
    static let panel = dyn(0xf8f9fb, 0x2a2d34)
    static let brand = dyn(0xb9650a, 0xf2a33c)
    static let sink = Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor.black.withAlphaComponent(0.42) : NSColor.black.withAlphaComponent(0.10) })   // 侧栏底部压暗
    static let btn = dyn(0x23262c, 0xe8eaee), btnText = dyn(0xffffff, 0x1a1c20)
    static let danger = dyn(0xb0432a, 0xb5483a), confirm = dyn(0x2f66b8, 0x3f70bd), dangerText = dyn(0xb0432a, 0xee8573), confirmText = dyn(0x2f66b8, 0x86b4f5)   // 红和蓝深浅一致，并排不打架
    static let key = dyn(0x44506a, 0xa9b4c6), str = dyn(0x8a5200, 0xe0bd8f), num = dyn(0x6a4bc4, 0xbfaefc)
    static let hues = [dyn(0xb0432a, 0xf0a38f), dyn(0x6a4bc4, 0xbfaefc), dyn(0x14716a, 0x84cdbf), dyn(0x855d00, 0xe6c777)]
    /// 文件夹图标用的几种颜色
    static let tints: [(String, Color)] = [("蓝", dyn(0x235fbd, 0x86b4f5)), ("绿", hues[2]), ("黄", hues[3]), ("红", hues[0]), ("紫", hues[1]), ("橙", brand)]
    static func method(_ m: String) -> Color {
        switch m { case "POST": hues[2]; case "PUT": hues[3]; case "DELETE": hues[0]; default: dyn(0x235fbd, 0x86b4f5) }
    }
}
/// 字体只在这里定：代码、地址、参数、返回内容用 JetBrains Mono；GET / POST 这类小标签用圆体；其余跟系统走
enum F {
    static func code(_ size: CGFloat) -> Font { UserDefaults.standard.bool(forKey: "oldfont") ? .system(size: size, design: .monospaced) : .custom("JetBrains Mono", fixedSize: size) }
    static func tag(_ size: CGFloat) -> Font { UserDefaults.standard.bool(forKey: "oldfont") ? .system(size: size, weight: .semibold, design: .monospaced) : .system(size: size, weight: .bold, design: .rounded) }
    static let title = Font.system(size: 15, weight: .semibold)
}
let mono = F.code(13)

// MARK: 玻璃

/// 按钮用：系统液态玻璃 + 手机式手感（按下鼓起、跟手拉伸、松开回弹、高光跟着指针）
struct Liquid<S: Shape>: ViewModifier {
    let shape: S
    var tint: Color? = nil
    @Environment(\.onGlass) private var flat
    @GestureState private var pull: CGSize? = nil
    @State private var pointer: CGPoint? = nil
    private func soft(_ v: CGFloat, _ limit: CGFloat) -> CGFloat { limit * v / (abs(v) + limit * 3) }
    func body(content: Content) -> some View {
        let on = pull != nil, d = pull ?? .zero
        let sx = soft(abs(d.width), 0.5) * 0.5, sy = soft(abs(d.height), 0.5) * 0.5
        content
            .background { if flat { shape.fill(tint ?? Color.primary.opacity(0.1)) } }
            .glassEffect(flat ? .identity : (tint.map { Glass.regular.tint($0) } ?? .regular).interactive(), in: shape)
            .overlay {
                GeometryReader { g in
                    if let p = pointer {
                        RadialGradient(colors: [.white.opacity(on ? 0.5 : 0.2), .clear], center: UnitPoint(x: p.x / max(g.size.width, 1), y: p.y / max(g.size.height, 1)), startRadius: 0, endRadius: on ? 60 : 40)
                    }
                }.clipShape(shape).blendMode(.plusLighter).allowsHitTesting(false)
            }
            .scaleEffect(x: (on ? 1.09 : 1) + sx - sy, y: (on ? 1.09 : 1) + sy - sx)
            .offset(x: soft(d.width, 12), y: soft(d.height, 12))
            .animation(.spring(duration: on ? 0.22 : 0.5, bounce: on ? 0.3 : 0.6), value: pull)
            .animation(.easeOut(duration: 0.2), value: pointer == nil)
            .onContinuousHover { if case .active(let p) = $0 { pointer = p } else { pointer = nil } }
            .simultaneousGesture(DragGesture(minimumDistance: 0).updating($pull) { v, st, _ in st = v.translation })
    }
}

/// 弹出窗口用：透明度很低的毛玻璃，后面只隐约有点颜色
struct Frost<S: Shape>: ViewModifier {
    let shape: S
    var light = false   // 细长的胶囊用轻一点的投影
    func body(content: Content) -> some View {
        content
            .background(C.panel.opacity(0.86), in: shape)
            .background(.ultraThickMaterial, in: shape)
            .overlay(shape.stroke(Color.primary.opacity(0.13), lineWidth: 0.5).allowsHitTesting(false))
            .background {   // 投影只画在外面，不印到里面的文字和按钮下
                shape.fill(.black).shadow(color: .black.opacity(light ? 0.16 : 0.3), radius: light ? 14 : 26, y: light ? 5 : 12)
                    .mask { Rectangle().padding(-90).overlay(shape.blendMode(.destinationOut)).compositingGroup() }
                    .allowsHitTesting(false)
            }
    }
}
extension View {
    func liquid<S: Shape>(_ s: S, tint: Color? = nil) -> some View { modifier(Liquid(shape: s, tint: tint)) }
    func frost<S: Shape>(_ s: S, light: Bool = false) -> some View { modifier(Frost(shape: s, light: light)) }
}

/// 透出桌面的磨砂底（侧边栏和顶部）
struct Backdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView(); v.material = .sidebar; v.blendingMode = .behindWindow; v.state = .active; return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}

// MARK: 小零件

struct HoverRow: ViewModifier {
    var selected = false; var radius: CGFloat = 7
    @State private var hover = false
    func body(content: Content) -> some View {
        content.contentShape(Rectangle())
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color.primary.opacity(selected ? 0.11 : hover ? 0.055 : 0)))
            .onHover { hover = $0 }
    }
}
extension View { func row(_ sel: Bool = false, radius: CGFloat = 7) -> some View { modifier(HoverRow(selected: sel, radius: radius)) } }

struct MethodTag: View {
    let method: String
    var body: some View {
        Text(method == "DELETE" ? "DEL" : method == "OPTIONS" ? "OPT" : method).fixedSize().font(F.tag(11)).foregroundStyle(C.method(method))
    }
}

/// Bruno 图标里的彩色小狗（Resources/bruno.svg，取自 Bruno 源码）
struct ColorDog: View {
    private static let image = Bundle.main.url(forResource: "bruno", withExtension: "svg").flatMap { NSImage(contentsOf: $0) }
    var body: some View {
        if let i = Self.image { Image(nsImage: i).resizable().interpolation(.high).scaledToFit().frame(height: 25) } else { Image(systemName: "dog") }
    }
}

// MARK: 主界面

struct Root: View {
    @EnvironmentObject var m: Model
    @State private var tall: CGFloat = 800
    var body: some View {
        ZStack {
            Backdrop()
            HStack(spacing: 0) {
                if m.sidebar { Sidebar().frame(width: 240).transition(.move(edge: .leading).combined(with: .opacity)) }
                VStack(spacing: 0) {
                    TopTabs()
                    if m.active.flatMap(m.req) != nil { AddressBar() }   // 没有请求时，地址和发送都没用，不摆着
                    HStack(spacing: 0) {
                        if let id = m.active, m.req(id) != nil {
                            RequestPane(id: id).id(id).frame(width: 400).background(C.req)
                            ResponsePane(id: id)
                        } else {
                            Blank().frame(maxWidth: .infinity, maxHeight: .infinity).background(C.res)
                        }
                    }
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: m.sidebar ? 14 : 0, style: .continuous))
                }
            }
            if m.aiOpen {
                AIPanel(room: max(tall - 178, 200)).frame(width: 344)
                    .padding(.top, 164).padding([.trailing, .bottom], 14)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .transition(.scale(scale: 0.08, anchor: UnitPoint(x: 0.97, y: 0.03)).combined(with: .leave)).zIndex(1)   // 写明层级，收回时才不会被页面盖住
            }
            if m.picking { Scrim { m.closePanels() }.transition(.leave).zIndex(2) }
            // 从左下角的按钮那里弹出来，往右上展开，和右上角的 AI 对称
            if m.picking { Picker().transition(.scale(scale: 0.08, anchor: UnitPoint(x: 0.05, y: 0.97)).combined(with: .leave)).zIndex(3) }
            if m.editingEnv { EnvWindow().transition(.leave).zIndex(4) }
            if let p = m.prompt { PromptView(p: p).id(p.id).transition(.move(edge: .top).combined(with: .leave)).zIndex(5) }
        }
        .ignoresSafeArea().onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 }
        .foregroundStyle(C.fg).font(.system(size: 13)).focusEffectDisabled()
        .animation(Rewind.pop(m.picking, 0.42, 0.26), value: m.picking).animation(.snappy(duration: 0.22), value: m.editingEnv).animation(Rewind.pop(m.prompt != nil, 0.34, 0.2), value: m.prompt?.id)
        .animation(Rewind.pop(m.aiOpen, 0.38, 0.18), value: m.aiOpen)
        .animation(.snappy(duration: 0.25), value: m.sidebar)
    }
}

/// 淡入淡出；一开始收回就不再挡点击，免得刚关掉小窗口那一下点别处没反应
struct Leave: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View { content.opacity(phase.isIdentity ? 1 : 0).allowsHitTesting(phase != .didDisappear) }
}
extension AnyTransition { static var leave: AnyTransition { AnyTransition(Leave()) } }

/// 弹簧动画倒着放：从慢到快缩回去，正好是弹出来的反过程
struct Rewind: CustomAnimation {
    let spring: Spring, length: Double
    func animate<V: VectorArithmetic>(value: V, time: TimeInterval, context: inout AnimationContext<V>) -> V? {
        guard time < length else { return nil }
        return value.scaled(by: 1 - spring.value(target: 1.0, time: length - time) / spring.value(target: 1.0, time: length))
    }
    static func pop(_ open: Bool, _ d: Double, _ b: Double) -> Animation { open ? .spring(duration: d, bounce: b) : Animation(Rewind(spring: Spring(duration: d, bounce: b), length: d * 0.9)) }
}

struct Sidebar: View {
    @EnvironmentObject var m: Model
    @State private var foot: CGFloat = 54   // 底部项目名那一条的高度
    @State private var pos = ScrollPosition(edge: .top)
    @State private var listY: CGFloat = 0
    @State private var listH: CGFloat = 0
    @State private var listRoom: CGFloat = 0
    @State private var query = ""
    @FocusState private var focus: Bool
    var reqs: [Req] {
        query.isEmpty ? (m.project.folders.first { $0.id == m.folder }?.reqs ?? []) : m.project.folders.flatMap(\.reqs).filter { $0.name.localizedCaseInsensitiveContains(query) }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                if !m.full { Spacer() }   // 全屏没有红黄绿按钮，这组图标靠左补上
                LensBar(items: [
                    LensItem(icon: "sidebar.left", help: "收起侧栏") { m.sidebar = false },
                    LensItem(icon: "magnifyingglass", help: "搜索请求") { m.searching.toggle() },
                    LensItem(icon: "plus", help: "新建") { popMenu([("新建请求", { m.newRequest() }), ("新建文件夹…", { m.newFolder() })]) },
                ]).keepsWindowStill()
                if m.full { Spacer() }
            }.frame(height: 52).zIndex(1)   // 下面的滚动区会自己伸到标题栏底下，不提到上层就会被它挡住点击
            if m.searching {
                TextField("搜索请求", text: $query).textFieldStyle(.plain).focused($focus).padding(.horizontal, 14).frame(height: Size.outer)
                    .background(Color.primary.opacity(0.07), in: Capsule()).padding(.bottom, 8)
                    .onExitCommand { m.searching = false }.onAppear { grab($focus) }
            }
            if query.isEmpty {
                FolderList()
                Rectangle().fill(Color.primary.opacity(0.12)).frame(height: 1).padding(.horizontal, 10).padding(.vertical, 10)
            }
            ZStack(alignment: .bottom) {
            ScrollView {
                VStack(spacing: 1) {
                    // 搜索结果来自各个文件夹，不能换位
                    ReorderColumn(ids: reqs.map(\.id), spacing: 1, enabled: query.isEmpty, port: ScrollPort(y: listY, visible: listH - foot - 6, room: listRoom, go: { pos.scrollTo(y: $0) }), move: { a, b in
                        if let i = m.project.folders.firstIndex(where: { $0.id == m.folder }) { m.project.folders[i].reqs.insert(m.project.folders[i].reqs.remove(at: a), at: b) }
                    }) { rid in
                        if let r = m.saved(rid) {
                        let on = m.picked.isEmpty ? m.active == r.id && !m.onFolder : m.picked.contains(r.id)
                        Button { m.tap(r.id, in: reqs.map(\.id)) } label: {
                            HStack(spacing: 8) { MethodTag(method: r.method).frame(width: 32, alignment: .leading); Text(r.name).fontWeight(on ? .semibold : .regular).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true); Spacer(minLength: 0) }
                                .padding(.horizontal, 10).padding(.vertical, 6).frame(minHeight: 30).row(on)
                        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                        .modifier(SinkUnder(height: foot))
                        .contextMenu { ReqMenu(id: r.id) }
                        }
                    }.id(m.folder)
                    if reqs.isEmpty { Text(!query.isEmpty ? "无匹配结果" : m.project.folders.isEmpty ? "暂无文件夹" : "文件夹为空").foregroundStyle(C.sub).frame(maxWidth: .infinity, alignment: .leading).padding(10) }
                }.padding(.horizontal, 10).padding(.bottom, foot + 14)   // 滑到底时最后一个能完整露出来
            }.scrollIndicators(.never).scrollPosition($pos)
            .onScrollGeometryChange(for: [CGFloat].self) { [$0.contentOffset.y, $0.containerSize.height, max($0.contentSize.height - $0.containerSize.height, 0)] } action: { listY = $1[0]; listH = $1[1]; listRoom = $1[2] }
            .padding(.horizontal, -10)
            LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: C.sink.opacity(0.55), location: 0.5), .init(color: C.sink, location: 1)], startPoint: .top, endPoint: .bottom)
                .frame(height: foot + 70).padding(.horizontal, -10).allowsHitTesting(false)
            HStack(alignment: .center, spacing: 4) {
                if m.picked.count > 1 {   // 选了几个时，底下换成能做的事
                    HStack(spacing: 0) {
                        Text("已选 \(m.picked.count) 项").monospacedDigit().contentTransition(.numericText()).padding(.leading, 18); Spacer(minLength: 0)
                        CapButton("打开") { m.openPicked() }; CapButton("删除", C.dangerText) { m.deletePicked() }
                    }.padding(.trailing, 3).frame(height: 40).frost(Capsule(), light: true).transition(.scale(scale: 0.9, anchor: .bottom).combined(with: .leave))
                } else {
                Button { m.picking = true } label: {
                    HStack(spacing: 6) {
                        Text(m.project.name).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(C.sub)
                        Spacer(minLength: 0)
                    }.padding(.horizontal, 10).padding(.vertical, 7).row()
                }.buttonStyle(.plain).help("切换项目（⌘K）")
                SettingsMenu()
                }
            }.animation(.spring(duration: 0.3, bounce: 0.2), value: m.picked.count).padding(.vertical, 10).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { foot = $0 }
            }
        }.padding(.horizontal, 10)
        .onChange(of: m.searching) { query = "" }.onChange(of: "\(m.current) \(m.typeURL)") { m.searching = false }.onChange(of: query) { m.picked = [] }   // 换了项目或新建了请求，别还停在搜索结果里
    }
}

/// 文件夹列表：多到放不下时自己能滑，不把下面的请求挤没
/// 菜单里的小色块（系统会把普通图标染成单色，所以自己画）
private func swatch(_ c: Color) -> NSImage {
    let i = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { r in NSColor(c).setFill(); NSBezierPath(ovalIn: r.insetBy(dx: 1, dy: 1)).fill(); return true }
    i.isTemplate = false; return i
}
struct FolderList: View {
    @EnvironmentObject var m: Model
    @State private var pos = ScrollPosition(edge: .top)
    @State private var y: CGFloat = 0
    @State private var full: CGFloat = 60
    private var room: CGFloat { max(full - most, 0) }   // 还能滑多远；都摆得下时是 0，上下都不淡出
    private let most: CGFloat = 6 * 30 + 15   // 最多摆 6 个，再多就能滑；露半行，看得出下面还有
    private func edge(_ more: Bool) -> LinearGradient { LinearGradient(colors: [.black.opacity(more ? 0 : 1), .black], startPoint: .top, endPoint: .bottom) }
    var body: some View {
        let h = min(full, most)
        ScrollView {
            ReorderColumn(ids: m.project.folders.map(\.id), port: ScrollPort(y: y, visible: h, room: room, go: { pos.scrollTo(y: $0) }), move: { a, b in m.project.folders.insert(m.project.folders.remove(at: a), at: b) }) { fid in
                if let f = m.project.folders.first(where: { $0.id == fid }) {
                    let on = f.id == m.folder
                    Button { m.enter(f.id) } label: {
                        HStack(spacing: 8) {
                            Image(systemName: on ? "folder.fill" : "folder").font(.system(size: 14)).foregroundStyle(C.tints[(f.tint ?? 0) % C.tints.count].1).frame(width: 32, alignment: .leading)   // 和下面请求方式那一列同宽，名字对齐
                            Text(f.name).fontWeight(on ? .semibold : .regular).foregroundStyle(on ? C.fg : C.sub).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            Text("\(f.reqs.count)").foregroundStyle(C.sub).monospacedDigit()
                        }.padding(.horizontal, 10).padding(.vertical, 6).frame(minHeight: 30).row(on && m.onFolder && m.picked.isEmpty)
                    }.buttonStyle(.plain)
                    .contextMenu { Button("新建请求") { m.folder = f.id; m.newRequest() }; Button("重命名…") { m.renameFolder(f.id) }; Button("克隆") { m.cloneFolder(f.id) }; Menu("颜色") { ForEach(C.tints.indices, id: \.self) { i in Button { m.paint(f.id, i) } label: { Label { Text(C.tints[i].0 + (f.tint == i ? "  ✓" : "")) } icon: { Image(nsImage: swatch(C.tints[i].1)) } } } }; Divider(); Button("删除", role: .destructive) { m.deleteFolder(f.id) } }
                }
            }.padding(.horizontal, 10).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { full = $0 }
        }.scrollIndicators(.never).scrollPosition($pos).scrollBounceBehavior(.basedOnSize).frame(height: h)
        .onScrollGeometryChange(for: [CGFloat].self) { [$0.contentOffset.y + $0.contentInsets.top] } action: { y = $1[0] }
        .mask { VStack(spacing: 0) { edge(y > 2).frame(height: 14); Rectangle(); edge(y < room - 2).scaleEffect(y: -1).frame(height: 14) }.padding(.horizontal, -20) }
        .padding(.horizontal, -10)
        .onChange(of: m.folder) { if let i = m.project.folders.firstIndex(where: { $0.id == m.folder }), room > 0 { let t = CGFloat(i) * 30; if t < y || t + 30 > y + h { withAnimation(.snappy) { pos.scrollTo(y: min(max(t - h / 2, 0), room)) } } } }
    }
}

/// 列表滑到底部项目名下面时，越往下越糊、越淡，像沉下去
struct SinkUnder: ViewModifier {
    let height: CGFloat
    func body(content: Content) -> some View {
        content.visualEffect { [height] c, g in
            let f = g.frame(in: .scrollView(axis: .vertical)), h = g.bounds(of: .scrollView(axis: .vertical))?.height ?? 0
            let k = min(max((f.midY - (h - height - 22)) / (height + 10), 0), 1)
            return c.blur(radius: 7 * k).opacity(1 - 0.75 * k)
        }
    }
}

struct SettingsMenu: View {
    @EnvironmentObject var m: Model
    var body: some View {
        GlassIconMenu(icon: "slider.horizontal.3", help: "设置") {
            SwiftUI.Picker("外观", selection: $m.theme) { ForEach(ThemeMode.allCases, id: \.self) { Text($0.rawValue) } }
            Toggle("显示侧栏", isOn: $m.sidebar)
            Divider()
            Menu("工作区") {
                Button("新建…") { m.addWorkspace() }
                Menu("重命名") { ForEach(m.workspaces, id: \.self) { w in Button(w + "…") { m.renameWorkspace(w) } } }
                Menu("删除") { ForEach(m.workspaces, id: \.self) { w in Button(w) { m.deleteWorkspace(w) } } }.disabled(m.workspaces.count < 2)
            }
            Button("管理环境…") { m.openEnv() }
            Divider()
            Button("AI 连接…") { m.aiSetup = true; m.aiOpen = true }
            Button("聊天记录…") { NSWorkspace.shared.open(ChatLog.days(ChatLog.dir).isEmpty ? Model.file.deletingLastPathComponent() : ChatLog.dir) }
            Divider()
            Button("快捷键") { m.prompt = Prompt(title: "快捷键", only: true, keys: true) }
        }
    }
}

/// 顶部这条是标题栏区域，默认一拖就会移动窗口；指针在按钮和标签上时先关掉
extension View {
    func keepsWindowStill() -> some View {
        onHover { inside in NSApp.windows.first { $0.toolbar != nil }?.isMovable = !inside }
    }
}

/// 一个标签都没开时：几件能做的事，点一下或按快捷键
struct Blank: View {
    @EnvironmentObject var m: Model
    private func line(_ icon: String, _ title: String, _ key: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 13, weight: .medium)).foregroundStyle(C.sub).frame(width: 18)
                Text(title); Spacer(minLength: 0); Text(key).foregroundStyle(C.sub).monospacedDigit()
            }.padding(.horizontal, 14).frame(height: Size.outer).row(radius: 10)
        }.buttonStyle(.plain).accessibilityLabel(title)
    }
    var body: some View {
        VStack(spacing: 2) {
            line("plus", "新建请求", "⌘N") { m.newRequest() }
            line("folder", "切换项目", "⌘K") { m.picking = true }
        }.frame(width: 230)
    }
}
struct TopTabs: View {
    @EnvironmentObject var m: Model
    @Namespace private var ns
    // 拖动换位：过程中只移动画面，松手落定后才真正改顺序，这样不会抖
    @State private var drag: UUID?
    @State private var dx: CGFloat = 0
    @State private var target = 0
    @State private var widths: [UUID: CGFloat] = [:]
    // 横向滑动
    @State private var pos = ScrollPosition(edge: .leading)
    @State private var scrollX: CGFloat = 0
    @State private var content: CGFloat = 0
    @State private var visible: CGFloat = 0
    @State private var frame = CGRect.zero
    @State private var startX: CGFloat = 0
    @State private var pull: CGFloat = 0
    @State private var overshoot: CGFloat = 0
    @State private var settle: Int?   // 松手后正滑向哪一格
    @State private var pusher: Task<Void, Never>?
    @State private var over = false
    @State private var chase: Task<Void, Never>?
    @State private var wheel: Any?
    private let gap: CGFloat = 4, pad: CGFloat = 6
    @State private var room: CGFloat = 0   // 还能往右滑多远，由滚动区自己报，它报出来才真的滑得过去

    private func w(_ i: Int) -> CGFloat { (widths[m.tabs[i]] ?? 120) + gap }
    private func slot(_ from: Int, _ d: CGFloat) -> Int {
        var t = from, acc: CGFloat = 0
        if d > 0 { for j in (from + 1)..<max(m.tabs.count, from + 1) { if d > acc + w(j) / 2 { t = j }; acc += w(j) } }
        else { for j in stride(from: from - 1, through: 0, by: -1) { if -d > acc + w(j) / 2 { t = j }; acc += w(j) } }
        return t
    }
    private func shift(_ i: Int) -> CGFloat {
        guard let drag, let from = m.tabs.firstIndex(of: drag), i != from else { return 0 }
        if from < i, i <= target { return -w(from) }
        if target <= i, i < from { return w(from) }
        return 0
    }
    /// 拖着的标签跟着指针走，但始终留在标签栏里；拉过头的部分记下来，用来决定要不要自动滑
    private func place() {
        guard let drag, settle == nil, let from = m.tabs.firstIndex(of: drag) else { return }
        let home = pad + (0..<from).reduce(0) { $0 + w($1) }, mine = w(from) - gap
        let want = home + pull + scrollX - startX
        let lo = scrollX + pad, hi = max(scrollX + min(visible, content) - pad - mine, lo), x = min(max(want, lo), hi)
        overshoot = want - x
        dx = x - home + overshoot / (1 + abs(overshoot) / 12) * 0.5   // 到头了还能再拽一点点，有阻力
        let t = slot(from, x - home); if t != target { target = t }
    }
    /// 拉过头并且那边还有标签时，慢慢往那边滑
    private func push() {
        pusher?.cancel()
        pusher = Task {
            while !Task.isCancelled, drag != nil, settle == nil {
                let o = abs(overshoot) - 14
                if o > 0, room > 0 {
                    let v = min(1 + o / 25, 5) * (overshoot < 0 ? -1 : 1), x = min(max(scrollX + v, 0), room)
                    if abs(x - scrollX) > 0.1 { pos.scrollTo(x: x) }
                }
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }
    private func commit() {
        guard let to = settle else { return }
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) {
            if let drag, let i = m.tabs.firstIndex(of: drag) { m.tabs.remove(at: i); m.tabs.insert(drag, at: min(to, m.tabs.count)) }
            settle = nil; drag = nil; dx = 0; overshoot = 0
        }
    }
    private func reorder(_ id: UUID) -> some Gesture {
        DragGesture(minimumDistance: 5, coordinateSpace: .global).onChanged { v in
            commit()   // 上一次还没落定就又抓起来：先落定
            guard let from = m.tabs.firstIndex(of: id) else { return }
            if drag != id { drag = id; target = from; startX = scrollX; m.active = id; if m.peek == id { m.peek = nil }; push() }
            pull = v.translation.width; place()
        }.onEnded { _ in
            pusher?.cancel()
            guard let from = m.tabs.firstIndex(of: id), drag == id else { drag = nil; dx = 0; return }
            let to = target, end = to > from ? ((from + 1)...to).reduce(0) { $0 + w($1) } : -(to..<from).reduce(0) { $0 + w($1) }
            settle = to
            withAnimation(.spring(duration: 0.25, bounce: 0.2)) { dx = end } completion: { commit(); reveal() }
        }
    }
    /// 一帧一帧追到最右边。新标签的宽度是慢慢长出来的，用系统的滚动动画会中途停住
    private func toEnd() async {
        var still = 0
        for _ in 0..<150 {
            let d = room - scrollX
            if abs(d) < 0.6 { still += 1; if still > 24 { return } } else { still = 0; pos.scrollTo(x: min(max(abs(d) < 2 ? room : scrollX + d * 0.18, 0), room)) }
            try? await Task.sleep(for: .milliseconds(12)); if Task.isCancelled || drag != nil { return }
        }
    }
    /// 让正在用的标签露出来
    private func reveal() {
        guard drag == nil, let id = m.active, let i = m.tabs.firstIndex(of: id) else { return }
        chase?.cancel()
        if i == m.tabs.count - 1, i > 0 { chase = Task { await toEnd() }; return }   // 最后一个（新开的）：前面的整排往左让，它紧挨着加号
        let a = pad + (0..<i).reduce(0) { $0 + w($1) }, b = a + w(i), edge: CGFloat = 46
        let x = a - edge < scrollX ? a - edge : b + edge > scrollX + visible ? b + edge - visible : scrollX
        if x != scrollX { withAnimation(.spring(duration: 0.4, bounce: 0.1)) { pos.scrollTo(x: min(max(x, 0), room)) } }
    }
    /// 拖着的标签顶到头时有多用力（0~1）
    private func pressed(_ side: CGFloat) -> CGFloat { drag == nil || settle != nil ? 0 : min(max(overshoot * side, 0) / 16, 1) }
    /// 边上还有标签时淡出，提示可以滑；标签顶到头时，边上那一点也化开，不露出切口
    private func fade(_ more: Bool, _ press: CGFloat) -> some View {
        ZStack {
            LinearGradient(colors: [.black.opacity(more ? 0 : 1), .black], startPoint: .leading, endPoint: .trailing)
            LinearGradient(stops: [.init(color: .black.opacity(1), location: 0), .init(color: .black.opacity(0.55), location: 0.35), .init(color: .clear, location: 1)], startPoint: .leading, endPoint: .trailing)
                .opacity(press).blendMode(.destinationOut)
        }.compositingGroup().frame(width: 26).animation(.easeOut(duration: 0.18), value: settle)
    }
    private var strip: some View {
        ScrollView(.horizontal) {
            HStack(spacing: gap) {
                ForEach(Array(m.tabs.enumerated()), id: \.element) { i, id in
                    if let r = m.req(id) {
                        let me = drag == id
                        TabItem(id: id, r: r, ns: ns, lifted: me).fixedSize()
                            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { widths[id] = $0 }
                            .offset(x: shift(i)).animation(drag == nil ? nil : .spring(duration: 0.32, bounce: 0.22), value: target)
                            .offset(x: me ? dx : 0)
                            .zIndex(me ? 1 : 0)
                            .highPriorityGesture(reorder(id))
                    }
                }
            }.padding(.horizontal, pad).frame(height: 52)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { content = $0 }
        }
        .scrollIndicators(.never).scrollPosition($pos).scrollBounceBehavior(.basedOnSize)
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.x } action: { scrollX = $1; if drag != nil { place() } }
        .onScrollGeometryChange(for: CGFloat.self) { max($0.contentSize.width - $0.containerSize.width, 0) } action: { room = $1; DispatchQueue.main.async { reveal() } }
        .frame(maxWidth: m.tabs.isEmpty ? 0 : max(content, 1)).frame(height: 52)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { let first = visible == 0; frame = $0; visible = $0.width; if first { DispatchQueue.main.async { reveal() } } }
        .mask { HStack(spacing: 0) {
            fade(scrollX > 2, pressed(-1)); Rectangle(); fade(scrollX < room - 2, pressed(1)).scaleEffect(x: -1)
        } }
        .onHover { over = $0 }
        .onChange(of: m.active) { DispatchQueue.main.async { reveal() } }
        .onChange(of: content) { DispatchQueue.main.async { reveal() } }   // 新标签量出宽度后再滑过去
        .onAppear {
            guard wheel == nil else { return }
            wheel = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { e in   // 普通鼠标滚轮只有上下，指针在标签栏上时当左右用
                chase?.cancel(); guard over, room > 0, abs(e.scrollingDeltaY) > abs(e.scrollingDeltaX) else { return e }
                pos.scrollTo(x: min(max(scrollX - e.scrollingDeltaY * (e.hasPreciseScrollingDeltas ? 1 : 12), 0), room)); return nil
            }
        }
        .onDisappear { if let wheel { NSEvent.removeMonitor(wheel) }; wheel = nil }
    }
    var body: some View {
        HStack(spacing: gap) {
            if !m.sidebar {
                Color.clear.frame(width: m.full ? 8 : 84, height: 1)
                LensBar(items: [LensItem(icon: "sidebar.left", help: "展开侧栏") { m.sidebar = true }]).keepsWindowStill().padding(.trailing, 6)
            }
            strip.keepsWindowStill().layoutPriority(1)
            Spacer(minLength: 24)   // 留一小块空地，用来拖动窗口
            GlassIcon(icon: "plus", help: "新建请求") { m.newRequest() }.keepsWindowStill().padding(.trailing, 6)   // 固定在小狗左边，不跟着标签跑
            Button { m.aiOpen.toggle() } label: { ColorDog().frame(width: 46, height: Size.outer).contentShape(Capsule()) }
                .buttonStyle(.plain).liquid(Capsule()).keepsWindowStill().help("AI 助手").accessibilityLabel("AI 助手")
        }.padding(.trailing, 14).frame(height: 52)
        .animation(drag == nil ? .spring(duration: 0.42, bounce: 0.32) : nil, value: m.active)
    }
}
/// “看看”的标签名字是斜的。中文字体没有斜体，自己斜一下
struct Slant: ViewModifier { let on: Bool; func body(content: Content) -> some View { content.transformEffect(on ? CGAffineTransform(a: 1, b: 0, c: -0.18, d: 1, tx: 2, ty: 0) : .identity) } }
struct TabItem: View {
    @EnvironmentObject var m: Model
    let id: UUID, r: Req, ns: Namespace.ID, lifted: Bool
    @State private var hover = false
    @State private var taps = 0
    var body: some View {
        let on = m.active == id
        HStack(spacing: 8) {
            MethodTag(method: r.method)
            Text(r.name).fontWeight(on ? .semibold : .regular).foregroundStyle(on ? C.fg : C.sub).lineLimit(1).modifier(Slant(on: m.peek == id))
            ZStack {
                if m.unsaved(id), !hover { Circle().fill(C.brand).frame(width: 7, height: 7).accessibilityLabel("未保存") }
                else if hover || (on) {
                    Button { m.close(id) } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(C.sub).frame(width: 18, height: 18).row(radius: 9) }.buttonStyle(.plain).help("关闭标签").accessibilityLabel("关闭\(r.name)")
                }
            }.frame(width: 16, height: 16)
        }.padding(.leading, 14).padding(.trailing, 8).frame(height: 32).contentShape(Capsule()).onTapGesture { taps += 1; if NSApp.currentEvent?.clickCount == 2, m.peek == id { m.peek = nil }; m.open(id) }.onHover { hover = $0; if $0 { m.pointed = id } else if m.pointed == id { m.pointed = nil } }.contextMenu { ReqMenu(id: id, tab: true) }
        .background { if on { Color.clear.glassEffect(.regular, in: Capsule()).matchedGeometryEffect(id: "active", in: ns) } }
        .onChange(of: m.poke.1) { if m.poke.0 == id { taps += 1 } }
        // 果冻感：先压扁，再弹高，晃两下停住
        .keyframeAnimator(initialValue: CGSize(width: 1, height: 1), trigger: taps) { v, s in v.scaleEffect(x: s.width, y: s.height) } keyframes: { _ in
            KeyframeTrack(\.width) { CubicKeyframe(1.10, duration: 0.09); CubicKeyframe(0.94, duration: 0.11); CubicKeyframe(1.035, duration: 0.11); SpringKeyframe(1, duration: 0.3, spring: .bouncy) }
            KeyframeTrack(\.height) { CubicKeyframe(0.82, duration: 0.09); CubicKeyframe(1.14, duration: 0.11); CubicKeyframe(0.96, duration: 0.11); SpringKeyframe(1, duration: 0.3, spring: .bouncy) }
        }
        .scaleEffect(lifted ? 1.06 : 1).shadow(color: .black.opacity(lifted ? 0.3 : 0), radius: 10, y: 4)
        .animation(.spring(duration: 0.28, bounce: 0.4), value: lifted)
    }
}

struct AddressBar: View {
    @EnvironmentObject var m: Model
    @State private var editing = false
    @State private var draft = ""
    @State private var mine = ""   // 自己刚打出来的地址；和它不一样，说明是在下面改了参数
    static let sample = "http://localhost:8080"
    private var hint: String { "\u{2009}\u{2009}输入地址，按 Tab 填入 " + Self.sample }
    /// 每次输入直接写进请求；在预填地址后面粘贴整段地址时，丢掉前面预填的
    func edit(_ text: String) {
        var v = text
        if v.count > 1, let x = v.range(of: #"https?://"#, options: .regularExpression, range: v.index(after: v.startIndex)..<v.endIndex), !v[..<x.lowerBound].contains("?") { v = String(v[x.lowerBound...]) }
        draft = text
        if v != text { DispatchQueue.main.async { if draft == text { draft = v } } }   // 下一拍再改，输入框才会刷新
        if let id = m.active, m.req(id)?.url != v { m.setURL(id, v); mine = m.req(id)?.url ?? "" }
    }
    func begin() { guard let id = m.active, let r = m.req(id) else { return }; draft = r.url; mine = r.url; editing = true }
    /// 正在打的地址每一段该是什么颜色，和下面参数那排一一对应
    func paint(_ t: String) -> [(NSRange, Color)] {
        var r = Req(); fill(&r, url: t)
        let n = t as NSString, q = n.range(of: "?"), end = q.location == NSNotFound ? n.length : q.location
        var out: [(NSRange, Color)] = [(NSRange(location: 0, length: min((r.host as NSString).length, end)), C.sub)]
        guard q.location != NSNotFound else { return out }
        out.append((NSRange(location: q.location, length: n.length - q.location), C.sub))
        let on = (m.active.flatMap { m.req($0)?.params } ?? []).enumerated().filter { $0.element.on }.map(\.offset)   // 第几段对应第几行
        var at = q.location + 1, k = 0
        for x in n.substring(from: at).components(separatedBy: "&") {
            let l = (x as NSString).length
            if l > 0 { out.append((NSRange(location: at, length: l), C.hues[(k < on.count ? on[k] : k) % C.hues.count])); k += 1 }
            at += l + 1
        }
        return out
    }
    var url: AttributedString {
        guard let id = m.active, let r = m.req(id) else { return "" }
        func t(_ s: String, _ c: Color) -> AttributedString { var a = AttributedString(s); a.foregroundColor = c; return a }
        var out = t(r.host, C.sub) + t(r.path, C.fg), sep = "?"
        for (i, p) in r.params.enumerated() where p.on && !p.key.isEmpty {
            out += t(sep, C.sub) + t("\(p.key)=\(p.value)", C.hues[i % C.hues.count]); sep = "&"
        }
        return out
    }
    var body: some View {
        let method = m.active.flatMap { m.req($0)?.method } ?? "GET"
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                PillMenu(title: Text(method).font(F.tag(13.5)).foregroundStyle(C.method(method)), help: "切换请求方式") {
                    ForEach(["GET", "POST", "PUT", "DELETE", "PATCH", "HEAD", "OPTIONS"], id: \.self) { v in Button(v) { if let id = m.active { m.update(id) { $0.method = v } } } }
                }.padding(.leading, -10)
                if editing {
                    URLField(text: draft, hint: hint, paint: paint, change: edit, tab: { edit(Self.sample); return true }, submit: { editing = false; m.send() }, stop: { editing = false }).frame(maxWidth: .infinity)
                } else {
                    Button(action: begin) { Group { if url.characters.isEmpty { Text(verbatim: hint).foregroundStyle(C.sub) } else { Text(url) } }.font(mono).lineLimit(1).truncationMode(.tail).frame(maxWidth: .infinity, minHeight: 42, alignment: .leading).contentShape(Rectangle()) }
                        .buttonStyle(.plain).pointerStyle(.horizontalText).help("编辑地址").accessibilityLabel("地址")
                }
                let none = m.env == nil
                PillMenu(title: Text(m.env?.name ?? "环境").fontWeight(none ? .regular : .medium).foregroundStyle(none ? C.sub : C.fg), help: "选择环境") {
                    SwiftUI.Picker("环境", selection: Binding(get: { m.project.env }, set: { m.project.env = $0 })) {
                        Text("无环境").tag(UUID?.none); ForEach(m.project.envs) { Text($0.name).tag(Optional($0.id)) }
                    }.pickerStyle(.inline)
                    Divider()
                    Button("管理环境…") { m.openEnv() }
                }
                if let id = m.active, m.unsaved(id) || m.copied == "save" { IconButton(icon: "square.and.arrow.down", help: "保存（⌘S）", done: m.copied == "save") { m.save(id) }.foregroundStyle(C.sub).transition(.scale.combined(with: .opacity)) }
                IconMenu(icon: "chevron.left.forwardslash.chevron.right", help: "复制为代码", done: m.copied == "code") {
                    Button("复制为 cURL") { m.copyCode(\.curl) }; Button("复制为 Java") { m.copyCode(\.java) }; Button("复制为 JavaScript") { m.copyCode(\.fetch) }
                }.foregroundStyle(C.sub)
            }.padding(.leading, 17).padding(.trailing, 7).frame(height: Size.bar).background(C.res, in: Capsule())
            let busy = m.active.map { m.jobs[$0] != nil } ?? false
            GlassButton(busy ? "取消" : "发送", .primary, width: 92, height: Size.bar) { if !m.covered { m.send() } }.keyboardShortcut(.return, modifiers: .command).disabled(m.active == nil)
        }.padding(.leading, m.sidebar ? 0 : 14).padding(.trailing, 14).padding(.bottom, 12)
        .onChange(of: m.active) { editing = false }
        .onChange(of: m.active.flatMap { m.req($0)?.url } ?? "") { _, u in if editing, u != mine { mine = u; draft = u } }
        .onChange(of: m.typeURL) { Task { try? await Task.sleep(for: .milliseconds(300)); begin() } }
        .onAppear { if m.freshURL { Task { try? await Task.sleep(for: .milliseconds(300)); begin() } } }   // 从空白页新建时，这一条是刚出现的   // 等小窗口收完再接管键盘
    }
}

// MARK: 请求

struct RequestPane: View {
    @EnvironmentObject var m: Model
    let id: UUID
    @State private var tab = "参数"
    func bind<T>(_ get: @escaping (Req) -> T, _ fallback: T, _ set: @escaping (inout Req, T) -> Void) -> Binding<T> {
        Binding(get: { m.req(id).map(get) ?? fallback }, set: { v in m.update(id) { set(&$0, v) } })
    }
    func rows(_ path: WritableKeyPath<Req, [Param]>, _ add: String, hues: Bool = false) -> some View {
        KVList(items: bind({ $0[keyPath: path] }, []) { $0[keyPath: path] = $1 }, add: add, hues: hues)
    }
    func editor(_ t: Binding<String>, json: Bool = false) -> some View { BodyEditor(text: t, json: json) }
    var body: some View {
        let r = m.req(id) ?? Req()
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 18) {
                LensTabs(items: ["参数", "请求体", "请求头", "认证", "说明"], counts: ["参数": r.params.count, "请求头": r.headers.count], sel: $tab)
                    .onChange(of: m.jump) { if let j = m.jump { if ["参数", "请求体", "请求头", "认证", "说明"].contains(j) { withAnimation(.snappy) { tab = j } }; m.jump = nil } }
                Spacer(minLength: 0)
            }.padding(.leading, -8).frame(height: 34).padding(.top, 10).padding(.bottom, 8)
            switch tab {
            case "参数": rows(\.params, "添加参数", hues: true)
            case "请求头": rows(\.headers, "添加请求头")
            case "请求体":
                HStack(spacing: 14) {
                    Segments(items: BodyKind.allCases.map(\.rawValue), sel: bind({ $0.kind.rawValue }, BodyKind.json.rawValue) { $0.kind = BodyKind(rawValue: $1) ?? .json }).padding(.leading, -8)
                    Spacer()
                    if r.kind == .json, !r.body.isEmpty {
                        let j = JSONReader.parse(Data(r.body.utf8))
                        TextButton("格式化") { if let j { m.update(id) { $0.body = plain(jsonLines(j)) } } }.disabled(j == nil).opacity(j == nil ? 0.4 : 1)
                    }
                }.padding(.bottom, 6)
                if r.kind == .form { rows(\.form, "添加一项") } else { editor(bind({ $0.body }, "") { $0.body = $1 }, json: r.kind == .json) }
                if !r.sendsBody, !(r.kind == .form ? r.form.isEmpty : r.body.isEmpty) { Text("\(r.method) 请求不发送请求体").foregroundStyle(C.sub).padding(.bottom, 14) }
            case "认证": AuthForm(a: bind({ $0.auth }, Auth()) { $0.auth = $1 })
            default: editor(bind({ $0.note }, "") { $0.note = $1 })
            }
            Spacer(minLength: 0)
        }.padding(.leading, 20).padding(.trailing, 12)
        .onAppear { if r.sendsBody, r.params.isEmpty { tab = "请求体" } }
    }
}
/// 名称和值的列表：参数、请求头、表单、环境变量都用它
struct KVList: View {
    @Binding var items: [Param]
    let add: String
    var hues = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { i, p in
                    ParamRow(hue: hues ? C.hues[i % C.hues.count] : C.key, p: Binding(get: { p }, set: { v in if let k = items.firstIndex(where: { $0.id == p.id }) { items[k] = v } })) { items.removeAll { $0.id == p.id } }
                }
                TextButton(add, icon: "plus") { items.append(Param()) }.frame(height: 40)
            }
        }.scrollIndicators(.never)
    }
}

struct AuthForm: View {
    @Binding var a: Auth
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GlassMenu(a.kind.label, help: "选择认证方式") { SwiftUI.Picker("认证方式", selection: $a.kind) { ForEach(Auth.Kind.allCases, id: \.self) { Text($0.label) } }.pickerStyle(.inline) }.padding(.vertical, 4)
            switch a.kind {
            case .none: EmptyView()
            case .bearer: box("Token", $a.token)
            case .basic: box("用户名", $a.user); SecureField("密码", text: $a.pass).field()
            case .apikey: box("名称", $a.key); box("值", $a.value); Toggle("附加到查询参数", isOn: $a.inQuery).toggleStyle(.checkbox).foregroundStyle(C.sub)
            }
        }
    }

    func box(_ hint: String, _ t: Binding<String>) -> some View { TextField(hint, text: t).field() }
}

struct ParamRow: View {
    let hue: Color
    @Binding var p: Param
    let remove: () -> Void
    @State private var hover = false
    var body: some View {
        HStack(spacing: 12) {
            Button { p.on.toggle() } label: {
                RoundedRectangle(cornerRadius: 5, style: .continuous).fill(p.on ? hue : .clear).stroke(p.on ? .clear : C.sub, lineWidth: 1.2).frame(width: 16, height: 16)
                    .overlay { if p.on { Image(systemName: "checkmark").font(.system(size: 9, weight: .heavy)).foregroundStyle(C.req) } }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel(p.on ? "停用 \(p.key)" : "启用 \(p.key)")
            TextField("名称", text: $p.key).frame(width: 96).foregroundStyle(hue)
            TextField("值", text: $p.value)
            if hover { IconButton(icon: "xmark", help: "删除", action: remove).foregroundStyle(C.sub) }
        }.textFieldStyle(.plain).font(mono).frame(height: 40).opacity(p.on ? 1 : 0.5).contentShape(Rectangle()).onHover { hover = $0 }
    }
}

// MARK: 响应

struct ResponsePane: View {
    @EnvironmentObject var m: Model
    let id: UUID
    @State private var tab = "响应"
    var body: some View {
        let res = m.results[id], err = m.errors[id], busy = m.jobs[id] != nil
        ZStack(alignment: .top) {
            C.res
            if let err, !busy {
                VStack(spacing: 8) { Text(err.title).font(F.title).foregroundStyle(C.fg); Text(err.hint).foregroundStyle(C.sub).multilineTextAlignment(.center) }
                    .textSelection(.enabled).padding(40).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let res {
                Group {
                    switch tab {
                    case "响应头": pairs(res.headers)
                    case "时间线": timeline(res.steps)
                    default:
                        if let i = res.image { Image(nsImage: i).resizable().scaledToFit().frame(maxWidth: i.size.width, maxHeight: i.size.height).padding(.top, 60).padding(20).frame(maxWidth: .infinity, maxHeight: .infinity) }
                        else if res.lines.isEmpty { Text("响应内容为空").foregroundStyle(C.sub).frame(maxWidth: .infinity, maxHeight: .infinity) }
                        else { CodeView(lines: res.lines, key: res.id.uuidString) }
                    }
                }.opacity(busy ? 0.35 : 1)
            } else {
                Text(busy ? "正在等待响应…" : "按 ⌘↩ 发送请求").foregroundStyle(C.sub).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if let res, err == nil || busy { bar(res) }
        }.onChange(of: id) { tab = "响应" }
    }
    /// 每发一次请求分两组：发出去的内容、各步花的时间。被转走时会有好几次
    func timeline(_ xs: [(String, String)]) -> some View {
        var groups: [(String, [(String, String)])] = [], times = 0
        for x in xs {
            if groups.isEmpty || !x.0.hasPrefix("  ") && x.1.hasPrefix("http") { times += 1; groups.append((times > 1 ? "重定向后的请求" : "请求信息", [("方式", x.0), ("地址", x.1)])) }
            else if x.0.hasPrefix("  ") { groups[max(groups.count - 1, 0)].1.append((x.0.trimmingCharacters(in: .whitespaces), x.1)) }
            else { if groups.last?.0 != "耗时" { groups.append(("耗时", [])) }; groups[groups.count - 1].1.append(x) }
        }
        return ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                ForEach(Array(groups.enumerated()), id: \.offset) { _, g in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(g.0).font(.system(size: 13, weight: .semibold)).padding(.bottom, 6)
                        ForEach(Array(g.1.enumerated()), id: \.offset) { _, p in line(p) }
                    }
                }
            }.font(mono).textSelection(.enabled).padding(.top, 62).padding(.bottom, 60).padding(.horizontal, 24)
        }
    }
    func line(_ p: (String, String)) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Text(p.0).foregroundStyle(C.sub).frame(width: 150, alignment: .leading)
            Text(p.1).frame(maxWidth: .infinity, alignment: .leading)
        }.padding(.vertical, 6)
    }
    func pairs(_ xs: [(String, String)]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(xs.enumerated()), id: \.offset) { _, p in line(p) }
            }.font(mono).textSelection(.enabled).padding(.top, 62).padding(.bottom, 60).padding(.horizontal, 24)
        }
    }
    func bar(_ res: Result) -> some View {
        HStack {
            Segments(items: ["响应", "响应头", "时间线"], sel: $tab).padding(3).liquid(Capsule())
            Spacer()
            HStack(spacing: 14) {
                Text(verbatim: "\(res.status)").fontWeight(.bold).foregroundStyle(res.status >= 400 ? C.hues[0] : C.fg); Text(res.time).foregroundStyle(C.sub); Text(res.size).foregroundStyle(C.sub)
                HStack(spacing: 0) {
                    IconButton(icon: "square.on.square", help: "复制响应", done: m.copied == "res") {
                        if let i = res.image { m.copy("res") { $0.writeObjects([i]) } } else { m.copy("res", plain(res.lines)) }
                    }
                    IconMenu(icon: "ellipsis", help: "更多响应操作") { Button("保存为文件…") { m.saveResponse(id) }; Button("清空响应") { m.results[id] = nil } }
                }
            }.font(mono).fixedSize().padding(.leading, 16).padding(.trailing, 3).frame(height: Size.outer).liquid(Capsule())
        }.padding(.horizontal, 12).padding(.top, 10)
    }
}

// MARK: 环境小窗口

struct EnvWindow: View {
    @EnvironmentObject var m: Model
    var body: some View {
        let i = m.project.envs.firstIndex { $0.id == m.project.env }
        Floating(width: 500, height: 420, close: { m.editingEnv = false }) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    ScrollView(.horizontal) {
                        Segments(items: m.project.envs.map(\.id.uuidString), sel: Binding(get: { m.project.env?.uuidString ?? "" }, set: { m.project.env = UUID(uuidString: $0) }), title: { t in m.project.envs.first { $0.id.uuidString == t }?.name ?? "" }) { t in
                            if let id = UUID(uuidString: t) { Button("重命名…") { m.renameEnv(id) }; Button("克隆") { m.cloneEnv(id) }; Divider(); Button("删除", role: .destructive) { m.deleteEnv(id) } }
                        }
                    }.scrollIndicators(.never)
                    GlassIcon(icon: "plus", help: "新建环境") { m.addEnv() }
                }.padding(.horizontal, 18).frame(height: 60)
                Rectangle().fill(Color.primary.opacity(0.1)).frame(height: 1)
                if let i {
                    KVList(items: Binding(get: { m.project.envs.indices.contains(i) ? m.project.envs[i].vars : [] }, set: { if m.project.envs.indices.contains(i) { m.project.envs[i].vars = $0 } }), add: "添加变量").padding(.horizontal, 26).padding(.top, 8)
                    Text("在地址中使用 {{host}} 引用变量，发送时自动替换。").foregroundStyle(C.sub).padding(.horizontal, 26).padding(.bottom, 12)
                } else { Text(m.project.envs.isEmpty ? "暂无环境，请点击右上角的加号新建。" : "请在上方选择环境。").foregroundStyle(C.sub).padding(26); Spacer() }
                Rectangle().fill(Color.primary.opacity(0.1)).frame(height: 1)
                HStack(spacing: 10) {
                    if let i {
                        GlassButton("重命名") { m.renameEnv(m.project.envs[i].id) }
                        GlassButton("删除") { m.deleteEnv(m.project.envs[i].id) }
                    }
                    Spacer()
                    GlassButton("完成", .confirm) { m.editingEnv = false }
                }.padding(.horizontal, 18).frame(height: 62)
            }
        }
    }
}

// MARK: 项目小窗口

struct Picker: View {
    @EnvironmentObject var m: Model
    @State private var query = ""
    @State private var name = ""
    @FocusState private var focus: Bool
    @FocusState private var nameFocus: Bool
    var list: [Project] { m.projects.filter { $0.workspace == m.workspace && (query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)) } }
    var body: some View {
        Floating(width: 500, height: m.creating ? 216 : 420, corner: true, close: { m.picking = false }) {
            VStack(spacing: 0) { if m.creating { form } else { chooser } }
        }
        .animation(.spring(duration: 0.35, bounce: 0.2), value: m.creating)
        .onAppear { grab($focus) }
        .onChange(of: m.creating) { if !m.creating { grab($focus) } }
    }
    var line: some View { Rectangle().fill(Color.primary.opacity(0.1)).frame(height: 1) }
    @ViewBuilder var chooser: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(C.sub)
            TextField("搜索项目", text: $query).textFieldStyle(.plain).font(.system(size: 13)).focused($focus).onSubmit { if let p = list.first { m.switchTo(p.id) } }
            if m.workspaces.count > 1 {
                GlassMenu(m.workspace, help: "切换工作区") {
                    SwiftUI.Picker("工作区", selection: $m.workspace) { ForEach(m.workspaces, id: \.self) { Text($0) } }.pickerStyle(.inline)
                    Divider()
                    Button("重命名…") { m.renameWorkspace() }; Button("删除", role: .destructive) { m.deleteWorkspace() }
                }
            }
        }.padding(.leading, 26).padding(.trailing, 18).frame(height: 60)
        line
        ScrollView {
            VStack(spacing: 2) {
                ForEach(list) { p in
                    let on = p.id == m.current
                    Button { m.switchTo(p.id) } label: {
                        HStack(spacing: 16) { Text(p.name).fontWeight(on ? .semibold : .regular).multilineTextAlignment(.leading); Spacer(minLength: 0); Text(on ? "使用中" : p.when).font(.system(size: 13)).foregroundStyle(C.sub) }
                            .padding(.horizontal, 12).padding(.vertical, 10).row(on, radius: 13)
                    }.buttonStyle(.plain)
                    .contextMenu {
                        Button("重命名…") { m.renameProject(p.id) }
                        if m.workspaces.count > 1 { Menu("移到工作区") { ForEach(m.workspaces.filter { $0 != p.workspace }, id: \.self) { w in Button(w) { m.moveProject(p.id, to: w) } } } }
                        Divider()
                        Button("移除", role: .destructive) { m.remove(p.id) }.disabled(m.projects.count < 2)
                    }
                }
                if list.isEmpty { Text(query.isEmpty ? "此工作区暂无项目。" : "无匹配的项目。").foregroundStyle(C.sub).frame(maxWidth: .infinity, alignment: .leading).padding(12) }
            }.padding(.horizontal, 14).padding(.vertical, 8)
        }.scrollIndicators(.never)
        line
        HStack {
            GlassButton("新建项目", icon: "plus") { m.creating = true; name = "" }
            Spacer()
            GlassMenu("打开或导入", help: "打开 Bruno 项目，或导入 Postman、Swagger 文件") {
                Button("打开 Bruno 项目文件夹…") { m.pickProjectFolder() }
                Button("导入 Postman 或 Swagger 文件…") { m.pickImportFile() }
            }
        }.padding(.horizontal, 18).frame(height: 62)
    }
    @ViewBuilder var form: some View {
        HStack(spacing: 12) { GlassIcon(icon: "chevron.left", help: "返回项目列表") { m.creating = false }; Text("新建项目").font(F.title); Spacer() }.padding(.horizontal, 18).frame(height: 60)
        VStack(alignment: .leading, spacing: 18) {
            field("项目名称", "例如：员工管理练习", $name).focused($nameFocus)
        }.padding(.horizontal, 24)
        Spacer()
        HStack(spacing: 10) {
            Spacer()
            GlassButton("取消") { m.creating = false }
            GlassButton("创建并打开", .confirm) { m.create(name.trimmingCharacters(in: .whitespaces)) }
                .keyboardShortcut(.defaultAction).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
        }.padding(.horizontal, 18).padding(.bottom, 14)
        .onAppear { grab($nameFocus) }
    }
    func field(_ label: String, _ hint: String, _ text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(label).foregroundStyle(C.sub)
            TextField(hint, text: text).field(mono: false)
        }
    }
}
