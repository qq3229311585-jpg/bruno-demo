import SwiftUI

/*
 全部按钮只有这几种，别处不要再自己拼：
   独立的（浮在界面上，液态玻璃，高 34）
     GlassButton  文字按钮：普通 / 主要 / 危险
     GlassMenu    点开是菜单的文字按钮，右边带向下箭头
     GlassIcon    圆形图标按钮；GlassIconMenu 点开是菜单
   嵌在条里的（地址栏、响应栏、列表行里，平时没底色，移上去有底色，高 28）
     IconButton / IconMenu   圆形图标
     PillMenu                文字菜单
     Segments                一排切换，选中的底色会滑过去
     TextButton              添加一行、整理格式这类轻操作
   输入框一律用 .field()，高 38
 发送按钮和地址栏并排，跟地址栏一样高 42，是唯一的例外。
*/
enum Size { static let outer: CGFloat = 34, inner: CGFloat = 28, field: CGFloat = 38, bar: CGFloat = 42 }

/// 已经在玻璃面板里的按钮不再叠一层玻璃，改用实色底；大小和手感不变
private struct OnGlassKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues { var onGlass: Bool { get { self[OnGlassKey.self] } set { self[OnGlassKey.self] = newValue } } }

private let chevron = Image(systemName: "chevron.down")
private func small(_ i: Image) -> some View { i.font(.system(size: 9, weight: .semibold)).opacity(0.75) }
private func glyph(_ icon: String) -> some View { Image(systemName: icon).font(.system(size: 13, weight: .medium)) }

/// 刚点完按钮时，键盘焦点还在按钮那里；等它放手再把光标送进输入框
/// 有时一次要不到（菜单刚收、窗口刚弹），隔一会儿看看，没拿到就再要
@MainActor func grab(_ f: FocusState<Bool>.Binding) {
    Task {
        for _ in 0..<6 {
            try? await Task.sleep(for: .milliseconds(60))
            f.wrappedValue = false; f.wrappedValue = true
            try? await Task.sleep(for: .milliseconds(40))
            if (NSApp.windows.first { $0.toolbar != nil }?.firstResponder as? NSTextView)?.isFieldEditor == true { return }
        }
    }
}

extension View {
    /// 菜单按钮统一去掉系统自带的外观
    fileprivate func bareMenu(_ help: String) -> some View { menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help(help) }
    /// 输入框外观
    func field(mono isMono: Bool = true) -> some View {
        textFieldStyle(.plain).font(isMono ? mono : .system(size: 13)).padding(.horizontal, 14).frame(height: Size.field).background(C.res.opacity(0.85), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

// MARK: 独立的

struct GlassButton: View {
    enum Kind { case normal, primary, confirm, danger }   // primary 只给“发送”，小窗口里的确认用 confirm
    let title: String, icon: String?, kind: Kind, width: CGFloat?, height: CGFloat, action: () -> Void
    @Environment(\.isEnabled) private var enabled
    @Environment(\.appearsActive) private var front   // 窗口在后台时，系统会把玻璃的底色去掉，字色要跟着换
    @Environment(\.onGlass) private var flat
    init(_ title: String, icon: String? = nil, _ kind: Kind = .normal, width: CGFloat? = nil, height: CGFloat = Size.outer, action: @escaping () -> Void) {
        self.title = title; self.icon = icon; self.kind = kind; self.width = width; self.height = height; self.action = action
    }
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) { if let icon { Image(systemName: icon).font(.system(size: 12, weight: .semibold)) }; Text(title).fontWeight(kind == .normal ? .medium : .semibold) }
                .font(.system(size: 13)).lineLimit(1).foregroundStyle(!front && !flat ? C.fg : kind == .danger || kind == .confirm ? .white : kind == .primary ? C.btnText : C.fg)
                .padding(.horizontal, width == nil ? 16 : 0).frame(minWidth: 62).frame(width: width, height: height).contentShape(Capsule())
        }.buttonStyle(.plain).fixedSize().liquid(Capsule(), tint: kind == .danger ? C.danger : kind == .confirm ? C.confirm : kind == .primary ? C.btn : nil).opacity(enabled ? 1 : 0.45)
    }
}
struct GlassMenu<Items: View>: View {
    let title: String, help: String
    @ViewBuilder let items: Items
    init(_ title: String, help: String, @ViewBuilder items: () -> Items) { self.title = title; self.help = help; self.items = items() }
    var body: some View {
        Menu { items } label: { HStack(spacing: 6) { Text(title).fontWeight(.medium); small(chevron) }.font(.system(size: 13)).foregroundStyle(C.fg).padding(.horizontal, 16).frame(height: Size.outer).contentShape(Capsule()) }
            .bareMenu(help).liquid(Capsule())
    }
}
struct GlassIcon: View {
    let icon: String, help: String, action: () -> Void
    var body: some View {
        Button(action: action) { glyph(icon).frame(width: Size.outer, height: Size.outer).contentShape(Circle()) }.buttonStyle(.plain).liquid(Circle()).help(help).accessibilityLabel(help)
    }
}
struct GlassIconMenu<Items: View>: View {
    let icon: String, help: String
    @ViewBuilder let items: Items
    var body: some View {
        Menu { items } label: { glyph(icon).frame(width: Size.outer, height: Size.outer).contentShape(Circle()) }.bareMenu(help).liquid(Circle()).accessibilityLabel(help)
    }
}

// MARK: 嵌在条里的

struct IconButton: View {
    let icon: String, help: String
    var done = false   // 刚复制完，短暂换成对勾
    let action: () -> Void
    var body: some View {
        Button(action: action) { glyph(done ? "checkmark" : icon).contentTransition(.symbolEffect(.replace)).frame(width: Size.inner, height: Size.inner).row(radius: Size.inner / 2) }
            .buttonStyle(.plain).help(help).accessibilityLabel(help)
    }
}
struct IconMenu<Items: View>: View {
    let icon: String, help: String
    var done = false
    @ViewBuilder let items: Items
    var body: some View {
        Menu { items } label: { glyph(done ? "checkmark" : icon).frame(width: Size.inner, height: Size.inner).row(radius: Size.inner / 2) }.bareMenu(help).accessibilityLabel(help)
    }
}
struct PillMenu<Items: View>: View {
    let title: Text, help: String
    @ViewBuilder let items: Items
    var body: some View {
        Menu { items } label: { HStack(spacing: 5) { title; small(chevron) }.padding(.horizontal, 10).frame(height: Size.inner).row(radius: Size.inner / 2) }.bareMenu(help)
    }
}

/// 一排可切换的名字：选中的那块会滑过去。请求、请求体、响应、环境都用它
struct Segments<Extra: View>: View {
    let items: [String]
    var counts: [String: Int] = [:]
    @Binding var sel: String
    var title: (String) -> String = { $0 }
    @ViewBuilder var menu: (String) -> Extra
    @State private var hover: String?
    @Namespace private var ns
    var body: some View {
        HStack(spacing: 0) {
            ForEach(items, id: \.self) { t in
                let on = sel == t
                Button { sel = t } label: {
                    HStack(spacing: 5) { Text(title(t)).fontWeight(on ? .semibold : .regular); if let n = counts[t], n > 0 { Text("\(n)").foregroundStyle(C.sub).monospacedDigit() } }
                        .font(.system(size: 13)).foregroundStyle(on || hover == t ? C.fg : C.sub).padding(.horizontal, 12).frame(height: Size.inner).contentShape(Capsule())
                }.buttonStyle(.plain).fixedSize().onHover { hover = $0 ? t : hover == t ? nil : hover }.accessibilityAddTraits(on ? .isSelected : []).contextMenu { menu(t) }
                    .background { if on { Capsule().fill(Color.primary.opacity(0.13)).matchedGeometryEffect(id: "seg", in: ns) } }
            }
        }.animation(.spring(duration: 0.4, bounce: 0.35), value: sel)
    }
}
extension Segments where Extra == EmptyView {
    init(items: [String], counts: [String: Int] = [:], sel: Binding<String>) { self.init(items: items, counts: counts, sel: sel, menu: { _ in EmptyView() }) }
}

/// 胶囊提示里的动作：只有字，颜色说明轻重，移上去才有底
struct CapButton: View {
    let title: String, color: Color, action: () -> Void
    init(_ title: String, _ color: Color = C.fg, action: @escaping () -> Void) { self.title = title; self.color = color; self.action = action }
    var body: some View { Button(action: action) { Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(color).padding(.horizontal, 14).frame(height: Size.outer).row(radius: Size.outer / 2) }.buttonStyle(.plain) }
}
/// 框里右上角的文字按钮：平时只是字，移上去才有底
struct BoxButton: View {
    let title: String, quiet: Bool, action: () -> Void
    init(_ title: String, quiet: Bool = false, action: @escaping () -> Void) { self.title = title; self.quiet = quiet; self.action = action }
    var body: some View {
        Button(action: action) { Text(title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(quiet ? C.sub : C.brand).padding(.horizontal, 9).frame(height: Size.inner).row(radius: Size.inner / 2) }.buttonStyle(.plain)
    }
}
/// 只有文字的轻操作：平时灰，移上去变亮
struct TextButton: View {
    let title: String, icon: String?, action: () -> Void
    @State private var hover = false
    init(_ title: String, icon: String? = nil, action: @escaping () -> Void) { self.title = title; self.icon = icon; self.action = action }
    var body: some View {
        Button(action: action) { HStack(spacing: 12) { if let icon { Image(systemName: icon).font(.system(size: 12, weight: .semibold)).frame(width: 16) }; Text(title) }.foregroundStyle(hover ? C.fg : C.sub).frame(height: Size.inner).contentShape(Rectangle()) }
            .buttonStyle(.plain).onHover { hover = $0 }
    }
}
