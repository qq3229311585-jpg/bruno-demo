import SwiftUI

struct LensItem { let icon: String, help: String, action: () -> Void }

/// 一帧画面：底座、镜外图标、镜内图标三层分开折射（和 iOS 底栏的结构一样）
private struct LensStage: View, Animatable {
    let items: [LensItem]
    var x: CGFloat, k: CGFloat, stretch: CGFloat
    let cell: CGFloat, height: CGFloat, bleed: CGFloat, width: CGFloat
    @Environment(\.colorScheme) private var scheme
    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { .init(x, .init(k, stretch)) } set { x = newValue.first; k = newValue.second.first; stretch = newValue.second.second }
    }
    private func icons(_ scale: CGFloat) -> some View {
        HStack(spacing: 0) {
            ForEach(items.indices, id: \.self) { i in Image(systemName: items[i].icon).font(.system(size: 14 * scale, weight: .medium)).frame(width: cell, height: height) }
        }.frame(width: width + bleed * 2, height: height + bleed * 2)
    }
    var body: some View {
        let dark = scheme == .dark, grow = 0.6 + 0.4 * k
        let c = Shader.Argument.float2(x + bleed, height / 2 + bleed)
        let r = Shader.Argument.float2(25.5 * (1 + stretch) * grow, 22 * (1 - stretch * 0.5) * grow)
        let kk = Shader.Argument.float(min(max(k, 0), 1))
        let base = dark ? Shader.Argument.float3(0.24, 0.24, 0.26) : .float3(0.86, 0.85, 0.87)
        ZStack {
            Rectangle().fill(.white).frame(width: width + bleed * 2, height: height + bleed * 2)
                .colorEffect(ShaderLibrary.liquidBar(c, r, kk, .float2(width / 2 + bleed, height / 2 + bleed), .float2(width / 2, height / 2), .float(dark ? 1 : 0), base))
            icons(1).colorEffect(ShaderLibrary.outsideLens(c, r, kk))
            icons(1.16).layerEffect(ShaderLibrary.insideLens(c, r, kk, base), maxSampleOffset: CGSize(width: 16, height: 16))
        }
    }
}

/// 记住这组按钮在屏幕上的位置。弹菜单时系统不报“指针离开”，只能自己去看指针在哪
@MainActor private final class LensWatch {
    weak var view: NSView?
    private var timer: Timer?
    var outside: Bool {
        guard let v = view, let w = v.window else { return true }
        return !w.convertToScreen(v.convert(v.bounds, to: nil)).contains(NSEvent.mouseLocation)
    }
    /// 盯到指针离开为止；.common 模式下菜单开着也照常走
    func start(_ left: @escaping () -> Void) {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self else { t.invalidate(); return }
                if self.outside { self.stop(); left() }
            }
        }
        timer = t; RunLoop.main.add(t, forMode: .common)
    }
    func stop() { timer?.invalidate(); timer = nil }
}
private struct LensAnchor: NSViewRepresentable {
    let watch: LensWatch
    func makeNSView(context: Context) -> NSView { let v = NSView(); watch.view = v; return v }
    func updateNSView(_ v: NSView, context: Context) { watch.view = v }
}

/// 图标固定的一组按钮：指针移上来就浮出一颗液态透镜，跟着滑到指针所在的图标；点击只负责执行
struct LensBar: View {
    let items: [LensItem]
    private let cell: CGFloat = 34, pad: CGFloat = 4, height: CGFloat = 34, bleed: CGFloat = 16
    @State private var x: CGFloat = 0
    @State private var k: CGFloat = 0
    @State private var stretch: CGFloat = 0
    @State private var at: Int?
    @State private var used: Int?   // 刚点过的图标：透镜收起，指针离开或换到别的图标前不再冒出来
    @State private var watch = LensWatch()
    private var width: CGFloat { CGFloat(items.count) * cell + pad * 2 }
    private func center(_ i: Int) -> CGFloat { pad + (CGFloat(i) + 0.5) * cell }
    private func index(_ x: CGFloat) -> Int { min(max(Int((x - pad) / cell), 0), items.count - 1) }
    private var frozen: Bool { UserDefaults.standard.string(forKey: "show")?.contains("lens") == true }

    private func hover(_ p: CGPoint) {
        let i = index(p.x)
        if used == i { return }
        used = nil
        watch.start(leave)
        let to = center(i) + (p.x - center(i)) * 0.3   // 吸在图标上，又跟着指针微微偏
        if at == nil {
            if k < 0.05 { x = to }
            withAnimation(.spring(duration: 0.34, bounce: 0.42)) { k = 1; x = to }
        } else if at != i {
            withAnimation(.spring(duration: 0.36, bounce: 0.28)) { x = to }
            squash(0.24)
        } else { withAnimation(.spring(duration: 0.22, bounce: 0.1)) { x = to } }
        at = i
    }
    private func squash(_ s: CGFloat) {
        withAnimation(.easeOut(duration: 0.1)) { stretch = s } completion: { withAnimation(.spring(duration: 0.42, bounce: 0.5)) { stretch = 0 } }
    }
    private func click(_ i: Int) {
        hide(); used = i; watch.start(leave)
        // 先让透镜开始收，再执行；弹菜单会占住当前这一轮
        RunLoop.main.add(Timer(timeInterval: 0.03, repeats: false) { _ in MainActor.assumeIsolated { items[i].action() } }, forMode: .common)
    }
    private func leave() { used = nil; watch.stop(); hide() }
    private func hide() { at = nil; withAnimation(.spring(duration: 0.26, bounce: 0)) { k = 0 } }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(items.indices, id: \.self) { i in
                Button { click(i) } label: { Color.clear.frame(width: cell, height: height).contentShape(Rectangle()) }
                    .buttonStyle(.plain).help(items[i].help).accessibilityLabel(items[i].help)
            }
        }
        .frame(width: width, height: height)
        .background { LensAnchor(watch: watch) }
        .onDisappear { watch.stop() }
        .background { LensStage(items: items, x: x, k: k, stretch: stretch, cell: cell, height: height, bleed: bleed, width: width).allowsHitTesting(false).accessibilityHidden(true) }
        .contentShape(Capsule())
        .onContinuousHover { phase in
            guard !frozen else { return }
            if at == nil, NSEvent.pressedMouseButtons != 0 { return }   // 正拖着别的东西路过，不出来
            switch phase { case .active(let p): hover(p); case .ended: leave() }
        }
        .onAppear { if frozen { x = center(1) - (UserDefaults.standard.string(forKey: "show")!.contains("lensmid") ? 15 : 0); k = 1 } }
    }
}

/// 在指针下方弹出系统菜单
@MainActor func popMenu(_ entries: [(String, () -> Void)]) {
    final class Item: NSMenuItem {
        var run: () -> Void = {}
        @objc func fire() { run() }
    }
    let menu = NSMenu()
    for (t, f) in entries { let i = Item(title: t, action: #selector(Item.fire), keyEquivalent: ""); i.target = i; i.run = f; menu.addItem(i) }
    let p = NSEvent.mouseLocation
    menu.popUp(positioning: nil, at: NSPoint(x: p.x - 12, y: p.y - 20), in: nil)
}
