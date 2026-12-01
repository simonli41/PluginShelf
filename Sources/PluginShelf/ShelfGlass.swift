import SwiftUI

#if SHELF_REQUIRE_NATIVE_GLASS && !(compiler(>=6.2) && canImport(SwiftUI, _version: 7.0))
#error("This release requires a SwiftUI SDK with native Liquid Glass.")
#endif

/// Controls sit above the reading surface so native glass samples the window beneath them.
private struct ShelfGlass<S: InsettableShape>: ViewModifier {
    @Environment(\.shelfColors) private var colors
    @Environment(\.accessibilityReduceTransparency) private var solid
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let shape: S
    let tint: Color?
    let interactive: Bool

    func body(content: Content) -> some View {
        surface(content)
            .overlay {
                if colors.showBorders {
                    shape.strokeBorder(colors.outline, lineWidth: colors.controlBorderWidth)
                        .allowsHitTesting(false)
                }
            }
    }

    @ViewBuilder private func surface(_ content: Content) -> some View {
        if solid || colors.contrast {
            content.background(tint ?? colors.panel, in: shape)
        } else {
            #if compiler(>=6.2) && canImport(SwiftUI, _version: 7.0)
            if #available(macOS 26, *) {
                content.glassEffect(.regular.tint(tint).interactive(interactive && !reduceMotion), in: shape)
            } else {
                frosted(content)
            }
            #else
            frosted(content)
            #endif
        }
    }

    private func frosted(_ content: Content) -> some View {
        content
            .background { shape.fill(tint?.opacity(0.93) ?? .clear) }
            .background(.regularMaterial, in: shape)
            .overlay {
                shape.strokeBorder(colors.rim, lineWidth: 0.9).allowsHitTesting(false)
            }
            .shadow(color: .black.opacity(colors.dark ? 0.18 : 0.09), radius: 2, y: 1)
    }
}

extension View {
    func shelfGlass<S: InsettableShape>(in shape: S, tint: Color? = nil, interactive: Bool = false) -> some View {
        modifier(ShelfGlass(shape: shape, tint: tint, interactive: interactive))
    }
}

struct ShelfGlassGroup<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        #if compiler(>=6.2) && canImport(SwiftUI, _version: 7.0)
        if #available(macOS 26, *) {
            GlassEffectContainer(spacing: 4) { content() }
        } else {
            content()
        }
        #else
        content()
        #endif
    }
}

struct ShelfBackdrop: View {
    @Environment(\.shelfColors) private var colors
    @Environment(\.accessibilityReduceTransparency) private var solid

    var body: some View {
        ZStack {
            colors.surface
            if !solid && !colors.contrast {
                LinearGradient(colors: [colors.wash.opacity(0.65), .clear, colors.violet.opacity(0.10)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                RadialGradient(colors: [colors.violet.opacity(colors.dark ? 0.17 : 0.21), .clear],
                               center: .topTrailing, startRadius: 0, endRadius: 720)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// One audio envelope defines the translucent ribbon, its filaments and its two polished edges.
private struct AudioRibbon: Shape {
    enum Layer { case surface, filaments, edges }
    let layer: Layer
    var phase: Double
    var animatableData: Double {
        get { phase }
        set { phase = newValue }
    }

    func path(in rect: CGRect) -> Path {
        func point(_ x: Double, _ strand: Double) -> CGPoint {
            let swell = sin(x * 4.2 - 1.2 + phase * 0.3) * 0.12
            let bend = sin(x * 8.0 + phase + strand * 2.25)
            let y = 0.51 + swell + bend * (0.17 + strand * 0.24) + (strand - 0.5) * 0.22
            return CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height)
        }
        var path = Path()
        switch layer {
        case .surface:
            path.move(to: point(0, 0))
            for step in 1...80 { path.addLine(to: point(Double(step) / 80, 0)) }
            for step in (0...80).reversed() { path.addLine(to: point(Double(step) / 80, 1)) }
            path.closeSubpath()
        case .filaments, .edges:
            let divisions = layer == .edges ? 1 : 20
            for line in 0...divisions {
                let strand = Double(line) / Double(divisions)
                path.move(to: point(0, strand))
                for step in 1...80 { path.addLine(to: point(Double(step) / 80, strand)) }
            }
        }
        return path
    }
}

private struct AudioTraces: View {
    let phase: Double
    private let aqua = Color(red: 0.32, green: 0.92, blue: 1)
    private let lilac = Color(red: 0.81, green: 0.69, blue: 1)

    var body: some View {
        ZStack {
            AudioRibbon(layer: .surface, phase: phase)
                .fill(LinearGradient(colors: [.clear, aqua.opacity(0.32), lilac.opacity(0.57), aqua.opacity(0.39)],
                                     startPoint: .leading, endPoint: .trailing))
            AudioRibbon(layer: .filaments, phase: phase)
                .stroke(LinearGradient(colors: [.clear, aqua.opacity(0.77), lilac, .white.opacity(0.83)],
                                       startPoint: .leading, endPoint: .trailing), lineWidth: 0.75)
            AudioRibbon(layer: .edges, phase: phase)
                .stroke(LinearGradient(colors: [.clear, aqua, .white, lilac],
                                       startPoint: .leading, endPoint: .trailing), lineWidth: 1.35)
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

struct ShelfPageHeader: View {
    @Environment(\.shelfColors) private var colors
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let page: Page
    let subtitle: String
    let compact: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: ShelfMetrics.cardRadius, style: .continuous)
        ZStack(alignment: .leading) {
            LinearGradient(colors: [Color(red: 0.10, green: 0.14, blue: 0.28),
                                    Color(red: 0.18, green: 0.20, blue: 0.48),
                                    Color(red: 0.21, green: 0.37, blue: 0.62)],
                           startPoint: .leading, endPoint: .trailing)
            GeometryReader { proxy in
                AudioTraces(phase: page.wavePhase)
                    .frame(width: proxy.size.width * 0.62, height: proxy.size.height)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.52), value: page)
            }
            VStack(alignment: .leading, spacing: compact ? 2 : 5) {
                Text(page.rawValue)
                    .font(.system(size: compact ? 23 : 30, weight: .semibold))
                    .foregroundStyle(.white)
                    .accessibilityAddTraits(.isHeader)
                Text(subtitle).shelfType(compact ? .supporting : .body)
                    .foregroundStyle(.white.opacity(0.90)).lineLimit(2)
            }
            .padding(.horizontal, compact ? 17 : 22)
        }
        .frame(height: compact ? 65 : 94)
        .clipShape(shape)
        .overlay { shape.strokeBorder(.white.opacity(colors.dark ? 0.19 : 0.13), lineWidth: 1) }
        .accessibilityElement(children: .combine)
    }
}
