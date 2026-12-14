import SwiftUI

/// 文字版的液态透镜，原理同侧栏那组图标：指针移上来浮出一颗扁长的透镜，跟着滑到所在的词，宽度随词变。
/// 选中的是一块软底，透镜经过时会连它一起折弯
struct LensTabs: View {
    let items: [String]
    var counts: [String: Int] = [:]
    @Binding var sel: String
    private let height: CGFloat = 32, pad: CGFloat = 3, bleed: CGFloat = 14
    @State private var x: CGFloat = 0
    @State private var half: CGFloat = 30      // 透镜半宽
    @State private var k: CGFloat = 0
    @State private var stretch: CGFloat = 0
    @State private var at: Int?
    @State private var used: Int?              // 刚点过的：透镜沉回去变成选中的软底，指针换地方前不再冒出来
    @State private var sx: CGFloat?            // 选中那块的位置和半宽
    @State private var sw: CGFloat = 0

    private func width(_ i: Int) -> CGFloat {
        let n = counts[items[i]] ?? 0, f = NSFont.systemFont(ofSize: 13, weight: .semibold)
        func w(_ s: String) -> CGFloat { (s as NSString).size(withAttributes: [.font: f]).width }
        return ceil(w(items[i]) + (n > 0 ? w("\(n)") + 5 : 0)) + 23
    }
    private var widths: [CGFloat] { items.indices.map(width) }
    private func center(_ i: Int, _ ws: [CGFloat]) -> CGFloat { pad + ws[..<i].reduce(0, +) + ws[i] / 2 }
    private func squash(_ s: CGFloat) { withAnimation(.easeOut(duration: 0.1)) { stretch = s } completion: { withAnimation(.spring(duration: 0.45, bounce: 0.5)) { stretch = 0 } } }
    private func hide() { at = nil; withAnimation(.spring(duration: 0.28, bounce: 0)) { k = 0 } }
    private func hover(_ p: CGPoint, _ ws: [CGFloat]) {
        var i = 0, right = pad + ws[0]; while i < items.count - 1, p.x > right { i += 1; right += ws[i] }
        if used == i { return }; used = nil
        let c = center(i, ws), to = c + (p.x - c) * 0.22, h = ws[i] / 2 + 3
        if at == nil {
            if k < 0.05 { x = to; half = h }
            withAnimation(.spring(duration: 0.34, bounce: 0.42)) { k = 1; x = to; half = h }
        } else if at != i { withAnimation(.spring(duration: 0.38, bounce: 0.3)) { x = to; half = h }; squash(0.2) }
        else { withAnimation(.spring(duration: 0.22, bounce: 0.1)) { x = to } }
        at = i
    }
    private func place(_ ws: [CGFloat], _ move: Bool) {
        guard let i = items.firstIndex(of: sel) else { return }
        let go = { sx = center(i, ws); sw = ws[i] }
        if move { withAnimation(.spring(duration: 0.42, bounce: 0.35), go) } else { go() }
    }

    var body: some View {
        let ws = widths, w = ws.reduce(0, +) + pad * 2
        HStack(spacing: 0) {
            ForEach(items.indices, id: \.self) { i in
                Button { sel = items[i]; used = i; hide() } label: { Color.clear.frame(width: ws[i], height: height).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel([items[i], counts[items[i]].flatMap { $0 > 0 ? "\($0)" : nil }].compactMap { $0 }.joined(separator: ", ")).accessibilityAddTraits(sel == items[i] ? .isSelected : [])
            }
        }
        .frame(width: w, height: height)
        .background { TabStage(items: items, counts: counts, widths: ws, sel: sel, x: x, half: half, k: k, stretch: stretch, sx: sx ?? center(items.firstIndex(of: sel) ?? 0, ws), sw: sw == 0 ? ws[items.firstIndex(of: sel) ?? 0] : sw, width: w, height: height, pad: pad, bleed: bleed).allowsHitTesting(false).accessibilityHidden(true) }
        .contentShape(Capsule())
        .onContinuousHover { phase in
            if at == nil, NSEvent.pressedMouseButtons != 0 { return }
            switch phase { case .active(let p): hover(p, ws); case .ended: used = nil; hide() }
        }
        .onAppear { place(ws, false) }.onChange(of: sel) { place(ws, true) }.onChange(of: ws) { place(ws, true) }
    }
}

private struct TabStage: View, Animatable {
    let items: [String], counts: [String: Int], widths: [CGFloat], sel: String
    var x: CGFloat, half: CGFloat, k: CGFloat, stretch: CGFloat, sx: CGFloat, sw: CGFloat
    let width: CGFloat, height: CGFloat, pad: CGFloat, bleed: CGFloat
    @Environment(\.colorScheme) private var scheme
    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>>> {
        get { .init(.init(x, half), .init(.init(k, stretch), .init(sx, sw))) }
        set { x = newValue.first.first; half = newValue.first.second; k = newValue.second.first.first; stretch = newValue.second.first.second; sx = newValue.second.second.first; sw = newValue.second.second.second }
    }
    private func row(_ scale: CGFloat) -> some View {
        HStack(spacing: 0) {
            ForEach(items.indices, id: \.self) { i in
                let on = items[i] == sel, n = counts[items[i]] ?? 0
                HStack(spacing: 5) { Text(items[i]).fontWeight(on ? .semibold : .regular); if n > 0 { Text("\(n)").monospacedDigit().foregroundStyle(C.sub) } }
                    .font(.system(size: 13 * scale)).foregroundStyle(on ? C.fg : C.sub).lineLimit(1).fixedSize().frame(width: widths[i], height: height)
            }
        }
        .frame(width: width + bleed * 2, height: height + bleed * 2)
        .background { Capsule().fill(Color.primary.opacity(0.13)).frame(width: max(sw, 1), height: height - pad * 2).position(x: sx + bleed, y: height / 2 + bleed) }
    }
    var body: some View {
        let dark = scheme == .dark, grow = 0.6 + 0.4 * k
        let c = Shader.Argument.float2(x + bleed, height / 2 + bleed)
        let r = Shader.Argument.float2(half * (1 + stretch) * grow, 18.5 * (1 - stretch * 0.5) * grow)
        let kk = Shader.Argument.float(min(max(k, 0), 1)), base = dark ? Shader.Argument.float3(0.13, 0.14, 0.16) : .float3(0.95, 0.95, 0.96)
        ZStack {
            Rectangle().fill(.white).frame(width: width + bleed * 2, height: height + bleed * 2)
                .colorEffect(ShaderLibrary.liquidBar(c, r, kk, .float2(width / 2 + bleed, height / 2 + bleed), .float2(width / 2, height / 2), .float(dark ? 1 : 0), base))
            row(1).colorEffect(ShaderLibrary.outsideLens(c, r, kk))
            row(1.1).layerEffect(ShaderLibrary.insideLens(c, r, kk, base), maxSampleOffset: CGSize(width: 16, height: 16))
        }
    }
}
