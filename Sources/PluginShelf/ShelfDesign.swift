import RackCore
import SwiftUI

struct ShelfColors {
    let dark: Bool
    let contrast: Bool
    let showBorders: Bool

    private func tone(_ light: UInt32, _ dark: UInt32) -> Color {
        let rgb = self.dark ? dark : light
        return Color(red: Double((rgb >> 16) & 255) / 255,
                     green: Double((rgb >> 8) & 255) / 255,
                     blue: Double(rgb & 255) / 255)
    }

    var surface: Color { tone(0xF4F5FB, 0x171923) }
    var panel: Color { tone(0xFFFFFF, 0x282A38) }
    var container: Color { tone(0xE7EAF4, 0x292D40) }
    var containerHigh: Color { tone(0xDCE1EF, 0x353A50) }
    var ink: Color { tone(0x20243A, 0xF2F3FA) }
    var muted: Color { contrast ? ink : tone(0x50576D, 0xBAC2D6) }
    var outline: Color { tone(0x6A728A, 0xB1B9D1) }
    var divider: Color { contrast ? outline : ink.opacity(dark ? 0.17 : 0.13) }
    var controlOutline: Color { showBorders ? outline : divider }
    var controlBorderWidth: CGFloat { showBorders ? ShelfMetrics.accessibleBorderWidth : ShelfMetrics.borderWidth }
    var rim: LinearGradient {
        LinearGradient(colors: [.white.opacity(dark ? 0.27 : 0.94), .white.opacity(0.13),
                                ink.opacity(dark ? 0.13 : 0.17)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    var primary: Color { tone(0x4645AA, 0xBCB8FF) }
    var onPrimary: Color { tone(0xFFFFFF, 0x272453) }
    var primaryContainer: Color { tone(0xE4E1FF, 0x3A365B) }
    var onPrimaryContainer: Color { tone(0x40388B, 0xDDD9FF) }
    var secondaryContainer: Color { tone(0xD7EBF9, 0x253D50) }
    var onSecondaryContainer: Color { tone(0x295375, 0xC5E8FF) }
    var tertiaryContainer: Color { tone(0xD8F0E5, 0x26443C) }
    var onTertiaryContainer: Color { tone(0x245D45, 0xC9F2E6) }
    var roseContainer: Color { tone(0xF2E1EF, 0x4B3248) }
    var onRoseContainer: Color { tone(0x713D66, 0xF3D7ED) }
    var error: Color { tone(0xA02D46, 0xFFB6C1) }
    var onError: Color { tone(0xFFFFFF, 0x4D1224) }
    var errorContainer: Color { tone(0xFAE1E4, 0x512C39) }
    var onErrorContainer: Color { tone(0x7C2A3C, 0xFFD5DD) }
    var wash: Color { tone(0xCEE5F4, 0x273C4D) }
    var violet: Color { tone(0x8F8AD9, 0x8782CB) }

    func rowInk(selected: Bool, secondary: Bool = false) -> HierarchicalShapeStyle {
        selected || !secondary ? .primary : .secondary
    }

    func kind(_ kind: PluginKind) -> (fill: Color, ink: Color, symbol: String) {
        switch kind {
        case .effect:
            return dark ? (secondaryContainer, onSecondaryContainer, "slider.horizontal.3")
                        : (primaryContainer, onPrimaryContainer, "slider.horizontal.3")
        case .instrument:
            return dark ? (primaryContainer, onPrimaryContainer, "pianokeys")
                        : (secondaryContainer, onSecondaryContainer, "pianokeys")
        case .midi: return (roseContainer, onRoseContainer, "music.note.list")
        case .mixed: return (roseContainer, onRoseContainer, "square.stack")
        case .unknown: return (container, muted, "waveform")
        }
    }
}

extension EnvironmentValues {
    var shelfColors: ShelfColors {
        let highContrast = colorSchemeContrast == .increased
        var showBorders = highContrast
        #if compiler(>=6.4) && canImport(SwiftUI, _version: 8.0)
        if #available(macOS 27, *) { showBorders = showBorders || accessibilityShowBorders }
        #endif
        return ShelfColors(dark: colorScheme == .dark, contrast: highContrast, showBorders: showBorders)
    }
}

enum ShelfMetrics {
    static let margin: CGFloat = 20
    static let gap: CGFloat = 10
    static let cardRadius: CGFloat = 18
    static let insetRadius: CGFloat = 14
    static let inputHeight: CGFloat = 38
    static let actionHeight: CGFloat = 38
    static let compactHeight: CGFloat = 30

    static let borderWidth: CGFloat = 0.85
    static let accessibleBorderWidth: CGFloat = 1.85
    static let focusedBorderWidth: CGFloat = 2
}

enum ShelfMotion {
    static let spatial = Animation.spring(duration: 0.28, bounce: 0.16)
    static let effects = Animation.easeOut(duration: 0.14)
}

struct ShelfRowSecondary: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> some ShapeStyle {
        if environment.backgroundProminence == .increased {
            return AnyShapeStyle(HierarchicalShapeStyle.primary)
        }
        return AnyShapeStyle(environment.shelfColors.muted)
    }
}

struct ShelfButtonStyle: PrimitiveButtonStyle {
    @Environment(\.shelfColors) private var colors
    @Environment(\.accessibilityReduceTransparency) private var solid
    enum Emphasis { case filled, tonal, outlined, quiet, destructive }
    let emphasis: Emphasis
    var compact: Bool
    var iconOnly: Bool

    init(_ emphasis: Emphasis = .tonal, compact: Bool = false, iconOnly: Bool = false) {
        self.emphasis = emphasis
        self.compact = compact
        self.iconOnly = iconOnly
    }

    @ViewBuilder func makeBody(configuration: Configuration) -> some View {
        #if compiler(>=6.2) && canImport(SwiftUI, _version: 7.0)
        if #available(macOS 26, *), !solid, !colors.showBorders, emphasis != .quiet {
            let button = Button(configuration)
                .shelfType(compact ? .label : .control)
                .buttonBorderShape(.capsule)
                .controlSize(compact ? .regular : .large)
            switch emphasis {
            case .filled, .destructive:
                button.buttonStyle(.glassProminent).tint(emphasis == .destructive ? colors.error : colors.primary)
            default:
                button.buttonStyle(.glass)
            }
        } else { fallback(configuration) }
        #else
        fallback(configuration)
        #endif
    }

    private func fallback(_ configuration: Configuration) -> some View {
        Button(configuration).buttonStyle(Fallback(emphasis: emphasis, compact: compact, iconOnly: iconOnly))
    }

    private struct Fallback: ButtonStyle {
        let emphasis: Emphasis
        let compact: Bool
        let iconOnly: Bool
        func makeBody(configuration: Configuration) -> some View {
            Face(configuration: configuration, emphasis: emphasis, compact: compact, iconOnly: iconOnly)
        }
    }

    private struct Face: View {
        @Environment(\.shelfColors) private var colors
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var hovered = false
        let configuration: ButtonStyleConfiguration
        let emphasis: Emphasis
        let compact: Bool
        let iconOnly: Bool

        var body: some View {
            let height = compact ? ShelfMetrics.compactHeight : ShelfMetrics.actionHeight
            let pressed = configuration.isPressed && isEnabled
            return configuration.label
                .shelfType(compact ? .label : .control)
                .foregroundStyle(isEnabled ? foreground : colors.muted)
                .lineLimit(1)
                .padding(.horizontal, iconOnly ? 0 : compact ? 10 : 14)
                .frame(minWidth: height, minHeight: height)
                .background {
                    if emphasis == .quiet {
                        Capsule().fill(colors.primary.opacity(hovered && isEnabled ? 0.10 : 0))
                    }
                }
                .modifier(ButtonSurface(emphasis: emphasis, enabled: isEnabled))
                .contentShape(Capsule())
                .opacity(isEnabled ? 1 : 0.60)
                .scaleEffect(pressed && !reduceMotion ? 0.965 : 1)
                .animation(reduceMotion ? nil : ShelfMotion.spatial, value: pressed)
                .animation(reduceMotion ? nil : ShelfMotion.effects, value: hovered)
                .onHover { hovered = $0 }
        }

        private var foreground: Color {
            switch emphasis {
            case .filled: return colors.onPrimary
            case .destructive: return colors.onError
            case .tonal, .quiet: return colors.primary
            case .outlined: return colors.ink
            }
        }
    }

    private struct ButtonSurface: ViewModifier {
        @Environment(\.shelfColors) private var colors
        let emphasis: Emphasis
        let enabled: Bool

        func body(content: Content) -> some View {
            switch emphasis {
            case .quiet:
                content.overlay { if colors.showBorders { Capsule().strokeBorder(colors.outline) } }
            case .filled, .destructive:
                let pigment = emphasis == .destructive ? colors.error : colors.primary
                content.shelfGlass(in: Capsule(), tint: pigment, interactive: enabled)
            case .tonal, .outlined:
                content.shelfGlass(in: Capsule(), tint: emphasis == .tonal ? colors.primaryContainer : nil,
                                   interactive: enabled)
            }
        }
    }
}

struct ShelfChoices<Value: Hashable>: View {
    @Environment(\.shelfColors) private var colors
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var solid
    @Namespace private var motion
    @Binding var selection: Value
    let label: String
    let choices: [(String, Value)]

    var body: some View {
        ShelfGlassGroup {
            HStack(spacing: 2) {
                ForEach(choices.indices, id: \.self) { index in
                    let choice = choices[index]
                    let selected = selection == choice.1
                    Button {
                        withAnimation(reduceMotion ? nil : ShelfMotion.spatial) { selection = choice.1 }
                    } label: {
                        Text(choice.0).fixedSize()
                            .shelfType(.label, weight: selected ? .bold : .regular)
                            .foregroundStyle(selected ? colors.onPrimaryContainer : colors.muted)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 27)
                            .background { if selected { selectionSurface } }
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(3)
        }
        .background(colors.container.opacity(solid ? 1 : 0.74), in: Capsule())
        .overlay { if colors.showBorders { Capsule().strokeBorder(colors.outline) } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }

    @ViewBuilder private var selectionSurface: some View {
        #if compiler(>=6.2) && canImport(SwiftUI, _version: 7.0)
        if #available(macOS 26, *), !solid, !reduceMotion, !colors.contrast {
            Capsule().fill(.clear)
                .glassEffect(.regular.tint(colors.primaryContainer).interactive(), in: Capsule())
                .glassEffectID("selection", in: motion)
        } else { selectionFallback }
        #else
        selectionFallback
        #endif
    }

    @ViewBuilder private var selectionFallback: some View {
        let face = Capsule().fill(colors.panel)
            .overlay { Capsule().strokeBorder(colors.controlOutline, lineWidth: colors.controlBorderWidth) }
        if reduceMotion { face }
        else { face.matchedGeometryEffect(id: "selection", in: motion) }
    }
}

struct ShelfMenu<Choices: View>: View {
    @Environment(\.shelfColors) private var colors
    let title: String
    let symbol: String
    var active = false
    @ViewBuilder var choices: () -> Choices

    var body: some View {
        let shape = Capsule(style: .circular)
        Menu(content: choices) {
            Label(title, systemImage: symbol).shelfType(.label).lineLimit(1)
                .foregroundStyle(active ? colors.onRoseContainer : colors.ink)
        }
        .menuStyle(.borderlessButton)
        .controlSize(.regular)
        .shelfType(.label)
        .padding(.horizontal, 10)
        .frame(height: ShelfMetrics.compactHeight)
        .shelfGlass(in: shape, tint: active ? colors.roseContainer : nil, interactive: true)
    }
}

struct ShelfSearchField: View {
    @Environment(\.shelfColors) private var colors
    @FocusState private var localFocus: Bool
    @Binding var text: String
    let prompt: String
    let label: String
    var shortcut: String? = nil
    var focus: FocusState<Bool>.Binding? = nil

    var body: some View {
        let editing = focus ?? $localFocus
        let shape = Capsule(style: .circular)
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").font(.system(size: 15, weight: .medium))
                .foregroundStyle(colors.muted).accessibilityHidden(true)
            ZStack(alignment: .leading) {
                if text.isEmpty {
                    Text(prompt).foregroundStyle(colors.muted).lineLimit(1)
                        .accessibilityHidden(true).allowsHitTesting(false)
                }
                TextField("", text: $text)
                    .textFieldStyle(.plain)
                    .foregroundStyle(colors.ink)
                    .focused(editing)
                    .accessibilityLabel(label)
            }.shelfType(.body)
            if !text.isEmpty {
                Button {
                    text = ""
                    editing.wrappedValue = true
                } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(ShelfButtonStyle(.quiet, compact: true, iconOnly: true))
                    .accessibilityLabel("清空" + label)
            } else if let shortcut {
                Text(shortcut)
                    .shelfType(.data, weight: .medium)
                    .foregroundStyle(colors.muted)
                    .accessibilityHidden(true)
                    .padding(.trailing, 5)
            }
        }
        .padding(.leading, 15)
        .padding(.trailing, 7)
        .frame(height: ShelfMetrics.inputHeight)
        .shelfGlass(in: shape)
        .overlay {
            if editing.wrappedValue {
                shape.strokeBorder(colors.primary, lineWidth: ShelfMetrics.focusedBorderWidth).allowsHitTesting(false)
            }
        }
    }
}

struct ShelfCard: ViewModifier {
    @Environment(\.shelfColors) private var colors
    @Environment(\.accessibilityReduceTransparency) private var solid
    var toned = false
    var radius: CGFloat = ShelfMetrics.cardRadius

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let opaque = solid || colors.contrast
        return content
            .background((toned ? colors.container : colors.panel).opacity(opaque ? 1 : toned ? 0.57 : 0.78), in: shape)
            .clipShape(shape)
            .overlay {
                if colors.showBorders {
                    shape.strokeBorder(colors.outline, lineWidth: colors.controlBorderWidth)
                } else {
                    shape.strokeBorder(colors.rim, lineWidth: 1)
                }
            }
            .shadow(color: .black.opacity(colors.dark ? 0.12 : 0.04), radius: 5, y: 2)
    }
}

struct ShelfHeading: View {
    @Environment(\.shelfColors) private var colors
    let title: String
    var subtitle: String?
    var modal = false

    var body: some View {
        VStack(alignment: .leading, spacing: modal ? 7 : 5) {
            Text(title).shelfType(modal ? .sheetTitle : .heading)
                .foregroundStyle(colors.ink)
                .accessibilityAddTraits(.isHeader)
            if let subtitle {
                Text(subtitle).shelfType(.body).foregroundStyle(colors.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ShelfSymbol: View {
    let name: String
    let fill: Color
    let ink: Color
    var size: CGFloat = 32

    var body: some View {
        Image(systemName: name)
            .font(.system(size: size * 0.43, weight: .medium))
            .foregroundStyle(ink)
            .frame(width: size, height: size)
            .background(fill, in: RoundedRectangle(cornerRadius: size * 0.33))
            .accessibilityHidden(true)
    }
}

struct ShelfMark: View {
    var body: some View {
        Image(systemName: "waveform")
            .font(.system(size: 20, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 36, height: 36)
            .background(LinearGradient(colors: [Color(red: 0.39, green: 0.72, blue: 0.87),
                                                Color(red: 0.32, green: 0.33, blue: 0.69), .indigo],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: 11))
            .overlay { RoundedRectangle(cornerRadius: 11).strokeBorder(.white.opacity(0.44), lineWidth: 1) }
            .accessibilityHidden(true)
    }
}

struct ShelfBadge: View {
    let title: String
    let fill: Color
    let ink: Color

    var body: some View {
        Text(title).shelfType(.label)
            .foregroundStyle(ink)
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(fill, in: Capsule())
    }
}

struct ShelfEmptyState: View {
    @Environment(\.shelfColors) private var colors
    let title: String
    let symbol: String
    var description: String? = nil

    var body: some View {
        VStack(spacing: 10) {
            ShelfSymbol(name: symbol, fill: colors.primaryContainer, ink: colors.onPrimaryContainer, size: 47)
            Text(title).shelfType(.title).foregroundStyle(colors.ink)
            if let description {
                Text(description).shelfType(.body).foregroundStyle(colors.muted)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

struct ShelfSheet<Content: View>: View {
    @Environment(\.shelfColors) private var colors
    let title: String
    var subtitle: String?
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ShelfHeading(title: title, subtitle: subtitle, modal: true)
            content()
        }
        .padding(ShelfMetrics.margin)
        .background { ShelfBackdrop() }
        .shelfType(.body)
        .tint(colors.primary)
    }
}

extension View {
    func shelfList(toned: Bool = false) -> some View {
        listStyle(.inset)
            .scrollContentBackground(.hidden)
            .modifier(ShelfCard(toned: toned))
    }
}
