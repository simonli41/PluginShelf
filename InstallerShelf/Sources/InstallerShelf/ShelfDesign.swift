import SwiftUI

enum ShelfMetrics {
    static let margin: CGFloat = 24
    static let gap: CGFloat = 12
    static let cardRadius: CGFloat = 22
    static let insetRadius: CGFloat = 14
    static let inputHeight: CGFloat = 42
    static let actionHeight: CGFloat = 38
    static let compactHeight: CGFloat = 34

    static let borderWidth: CGFloat = 1.5
    static let accessibleBorderWidth: CGFloat = 1.85
    static let focusedBorderWidth: CGFloat = 2
}

enum ShelfMotion {
    static let spatial = Animation.spring(duration: 0.28, bounce: 0.16)
    static let effects = Animation.easeOut(duration: 0.14)
}

struct ShelfButtonStyle: ButtonStyle {
    enum Emphasis { case filled, tonal, outlined, quiet }
    let emphasis: Emphasis
    var compact: Bool
    var iconOnly: Bool

    init(_ emphasis: Emphasis = .tonal, compact: Bool = false, iconOnly: Bool = false) {
        self.emphasis = emphasis
        self.compact = compact
        self.iconOnly = iconOnly
    }

    func makeBody(configuration: Configuration) -> some View {
        Face(configuration: configuration, emphasis: emphasis, compact: compact, iconOnly: iconOnly)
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
            let shape = RoundedRectangle(cornerRadius: pressed && !reduceMotion ? 12 : height / 2, style: .circular)
            let hasBorder = colors.showBorders || emphasis == .outlined || emphasis == .tonal
            configuration.label
                .shelfType(compact ? .label : .control)
                .foregroundStyle(isEnabled ? foreground : colors.muted.opacity(0.64))
                .lineLimit(1)
                .padding(.horizontal, iconOnly ? 0 : compact ? 11 : 15)
                .frame(minWidth: height, minHeight: height)
                .background {
                    shape.fill(isEnabled ? background : emphasis == .quiet ? .clear : colors.containerHigh)
                    shape.fill(foreground.opacity(pressed ? 0.16 : (hovered && isEnabled ? 0.09 : 0)))
                    if isEnabled && hasBorder {
                        shape.strokeBorder(colors.controlOutline, lineWidth: colors.controlBorderWidth)
                    }
                }
                .contentShape(shape)
                .animation(reduceMotion ? nil : ShelfMotion.spatial, value: pressed)
                .animation(reduceMotion ? nil : ShelfMotion.effects, value: hovered)
                .onHover { hovered = $0 }
        }

        private var foreground: Color {
            switch emphasis {
            case .filled: return colors.onPrimary
            case .tonal: return colors.onSecondaryContainer
            case .outlined, .quiet: return colors.primary
            }
        }

        private var background: Color {
            switch emphasis {
            case .filled: return colors.primary
            case .tonal: return colors.secondaryContainer
            case .outlined: return colors.panel
            case .quiet: return .clear
            }
        }
    }
}

struct ShelfChoices<Value: Hashable>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered: Int?
    @Binding var selection: Value
    let label: String
    let choices: [(String, Value)]

    var body: some View {
        HStack(spacing: 3) {
            ForEach(choices.indices, id: \.self) { index in
                let choice = choices[index]
                let selected = choice.1 == selection
                Button {
                    selection = choice.1
                } label: {
                    Text(choice.0).fixedSize()
                }
                .buttonStyle(ShelfChoiceStyle(selected: selected, hovered: hovered == index,
                                              leading: index == 0, trailing: index == choices.count - 1))
                .onHover { inside in
                    if inside { hovered = index }
                    else if hovered == index { hovered = nil }
                }
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .animation(reduceMotion ? nil : ShelfMotion.spatial, value: selection)
        .animation(reduceMotion ? nil : ShelfMotion.effects, value: hovered)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }

    private struct ShelfChoiceStyle: ButtonStyle {
        @Environment(\.shelfColors) private var colors
        let selected: Bool
        let hovered: Bool
        let leading: Bool
        let trailing: Bool

        func makeBody(configuration: Configuration) -> some View {
            let shape = UnevenRoundedRectangle(topLeadingRadius: selected || leading ? 17 : 6,
                                               bottomLeadingRadius: selected || leading ? 17 : 6,
                                               bottomTrailingRadius: selected || trailing ? 17 : 6,
                                               topTrailingRadius: selected || trailing ? 17 : 6)
            let ink = selected ? colors.onRowSelection : colors.muted
            return HStack(spacing: 5) {
                if selected {
                    Image(systemName: "checkmark").font(.system(size: 9, weight: .bold))
                        .accessibilityHidden(true)
                }
                configuration.label
            }
            .shelfType(.label, weight: selected ? .bold : .medium)
            .foregroundStyle(ink)
            .padding(.horizontal, 11)
            .frame(minWidth: ShelfMetrics.compactHeight, minHeight: ShelfMetrics.compactHeight)
            .background {
                shape.fill(selected ? colors.rowSelection : colors.container)
                shape.fill(ink.opacity(configuration.isPressed ? 0.12 : (hovered ? 0.08 : 0)))
                shape.strokeBorder(colors.controlOutline, lineWidth: colors.controlBorderWidth)
            }
            .contentShape(shape)
        }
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
        .background {
            shape.fill(active ? colors.roseContainer : colors.container)
            shape.strokeBorder(colors.controlOutline, lineWidth: colors.controlBorderWidth)
        }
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
        .background {
            shape.fill(colors.containerHigh)
            shape.strokeBorder(editing.wrappedValue ? colors.primary : colors.controlOutline,
                               lineWidth: editing.wrappedValue ? ShelfMetrics.focusedBorderWidth : colors.controlBorderWidth)
        }
    }
}

struct ShelfCard: ViewModifier {
    @Environment(\.shelfColors) private var colors
    var toned = false
    var radius: CGFloat = ShelfMetrics.cardRadius

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        content
            .background(toned ? colors.container : colors.panel, in: shape)
            .clipShape(shape)
            .overlay { shape.strokeBorder(colors.divider, lineWidth: ShelfMetrics.borderWidth).allowsHitTesting(false) }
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
        .background(colors.surface)
        .shelfType(.body)
        .tint(colors.primary)
    }
}
