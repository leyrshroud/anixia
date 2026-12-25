import SwiftUI
import AnixCore

/// `UserDefaults` keys for settings that leaf views (avatars, covers) read without `AppState`.
enum AppPreferenceKeys {
    static let economyMode = "anix.settings.economyMode"
}

// MARK: - Style

/// Modern iOS settings look in the app palette: large-radius cards, monochrome lavender glyph tiles.
enum SettingsStyle {
    static let cardRadius: CGFloat = 26
    static let card = Color(hex: "#1C1C1F")
    static let rowHighlight = Color.white.opacity(0.07)
    static let separator = Color.white.opacity(0.08)
    static let accent = AnixColors.indicatorLabel
    static let toggleTint = AnixColors.indicatorLabel
    static let destructive = Color(hex: "#FF7B7B")
    static let rowMinHeight: CGFloat = 54
    /// Leading inset of separators under rows with an icon (16 padding + 32 tile + 12 gap).
    static let iconInset: CGFloat = 60

    static let iconGradient = LinearGradient(
        colors: [Color(hex: "#5E5677"), Color(hex: "#433D53")],
        startPoint: .top,
        endPoint: .bottom
    )
    static let destructiveIconGradient = LinearGradient(
        colors: [Color(hex: "#6A3237"), Color(hex: "#4C2428")],
        startPoint: .top,
        endPoint: .bottom
    )
}

// MARK: - Screen

private struct SettingsScrollOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

/// Settings page: large title that collapses into a blurred compact bar while scrolling,
/// round back / close button, card groups below.
struct SettingsScreen<Content: View>: View {
    let title: String
    var leadingIcon: String = "arrow.left"
    @ViewBuilder var content: () -> Content

    @Environment(\.dismiss) private var dismiss
    @State private var isCollapsed = false

    private let barHeight: CGFloat = 56
    private let spaceName = "settings-scroll"

    var body: some View {
        ZStack(alignment: .top) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(title)
                        .font(.system(size: 34, weight: .bold))
                        .foregroundStyle(AnixColors.textPrimary)
                        .lineLimit(2)
                        .padding(.horizontal, 20)
                        .padding(.top, barHeight + 4)
                        .padding(.bottom, 18)
                        .background(
                            GeometryReader { proxy in
                                Color.clear.preference(
                                    key: SettingsScrollOffsetKey.self,
                                    value: proxy.frame(in: .named(spaceName)).minY
                                )
                            }
                        )

                    VStack(alignment: .leading, spacing: 28) {
                        content()
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 40)
                }
                .anixReadableWidth()
            }
            .coordinateSpace(name: spaceName)
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .onPreferenceChange(SettingsScrollOffsetKey.self) { offset in
                // The large title has slid under the bar once its block moved up ~40pt.
                let collapsed = offset < -40
                if collapsed != isCollapsed {
                    withAnimation(.easeOut(duration: 0.18)) { isCollapsed = collapsed }
                }
            }

            topBar
        }
        .background(AnixColors.background.ignoresSafeArea())
        .tint(SettingsStyle.accent)
    }

    private var topBar: some View {
        ZStack {
            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(AnixColors.textPrimary)
                .lineLimit(1)
                .padding(.horizontal, 64)
                .opacity(isCollapsed ? 1 : 0)

            HStack {
                Button {
                    Haptics.tap()
                    dismiss()
                } label: {
                    AnixSquareIcon(systemName: leadingIcon)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(leadingIcon == "xmark" ? "Закрыть" : "Назад")

                Spacer()
            }
        }
        .padding(.horizontal, 16)
        .frame(height: barHeight)
        .frame(maxWidth: .infinity)
        .background {
            if isCollapsed {
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .overlay(AnixColors.background.opacity(0.55))
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(SettingsStyle.separator).frame(height: 0.5)
                    }
                    .ignoresSafeArea(edges: .top)
                    .transition(.opacity)
            }
        }
    }
}

// MARK: - Groups

/// Rounded card with an optional caption above and explanation below.
struct SettingsGroup<Content: View>: View {
    var header: String?
    var footer: String?
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let header {
                Text(header)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(AnixColors.textSecondaryLight)
                    .padding(.horizontal, 16)
            }

            VStack(spacing: 0) {
                content()
            }
            .background(SettingsStyle.card)
            .clipShape(RoundedRectangle(cornerRadius: SettingsStyle.cardRadius, style: .continuous))

            if let footer {
                Text(footer)
                    .font(.system(size: 13))
                    .foregroundStyle(AnixColors.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16)
            }
        }
    }
}

/// Hairline between rows; inset to the text column.
struct SettingsDivider: View {
    var inset: CGFloat = SettingsStyle.iconInset

    var body: some View {
        Rectangle()
            .fill(SettingsStyle.separator)
            .frame(height: 0.5)
            .padding(.leading, inset)
    }
}

// MARK: - Rows

/// Monochrome lavender glyph tile.
struct SettingsIcon: View {
    let systemName: String
    var isDestructive = false

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 15, weight: .semibold))
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(isDestructive ? SettingsStyle.destructive : AnixColors.indicatorLabel)
            .frame(width: 32, height: 32)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(isDestructive ? SettingsStyle.destructiveIconGradient : SettingsStyle.iconGradient)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.07), lineWidth: 0.5)
            )
    }
}

enum SettingsAccessory {
    case none
    case chevron
    case external
    case checkmark
    case menu
}

/// The visual body of every row: icon, title (+ subtitle), value, accessory.
struct SettingsRowContent: View {
    var icon: String?
    /// Draws the icon in this color, without the usual tile.
    var iconColor: Color?
    let title: String
    var subtitle: String?
    var value: String?
    var accessory: SettingsAccessory = .none
    var isDestructive = false

    var body: some View {
        HStack(spacing: 12) {
            if let icon {
                if let iconColor {
                    Image(systemName: icon)
                        .font(.system(size: 20))
                        .foregroundStyle(iconColor)
                        .frame(width: 32, height: 32)
                } else {
                    SettingsIcon(systemName: icon, isDestructive: isDestructive)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 17))
                    .foregroundStyle(isDestructive ? SettingsStyle.destructive : AnixColors.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 13.5))
                        .foregroundStyle(AnixColors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            if let value, !value.isEmpty {
                Text(value)
                    .font(.system(size: 17))
                    .foregroundStyle(AnixColors.textSecondary)
                    .lineLimit(1)
            }
            accessoryView
        }
        .padding(.horizontal, 16)
        .padding(.vertical, subtitle == nil ? 6 : 10)
        .frame(minHeight: SettingsStyle.rowMinHeight)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var accessoryView: some View {
        switch accessory {
        case .none:
            EmptyView()
        case .chevron:
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(AnixColors.textTertiary)
        case .external:
            Image(systemName: "arrow.up.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(AnixColors.textTertiary)
        case .checkmark:
            Image(systemName: "checkmark")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(SettingsStyle.accent)
        case .menu:
            Image(systemName: "chevron.up.chevron.down")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AnixColors.textTertiary)
        }
    }
}

/// Soft row highlight while pressed (the card clips it to its corners).
struct SettingsRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? SettingsStyle.rowHighlight : Color.clear)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Row that pushes another settings page.
struct SettingsNavigationRow<Destination: View>: View {
    var icon: String?
    let title: String
    var subtitle: String?
    var value: String?
    @ViewBuilder var destination: () -> Destination

    var body: some View {
        NavigationLink {
            destination().anixScreen()
        } label: {
            SettingsRowContent(icon: icon, title: title, subtitle: subtitle, value: value, accessory: .chevron)
        }
        .buttonStyle(SettingsRowButtonStyle())
    }
}

/// Tappable row running an action.
struct SettingsButtonRow: View {
    var icon: String?
    var iconColor: Color?
    let title: String
    var subtitle: String?
    var value: String?
    var accessory: SettingsAccessory = .none
    var isDestructive = false
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            SettingsRowContent(
                icon: icon,
                iconColor: iconColor,
                title: title,
                subtitle: subtitle,
                value: value,
                accessory: accessory,
                isDestructive: isDestructive
            )
        }
        .buttonStyle(SettingsRowButtonStyle())
    }
}

/// Row with a switch.
struct SettingsToggleRow: View {
    var icon: String?
    let title: String
    var subtitle: String?
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: 0) {
            SettingsRowContent(icon: icon, title: title, subtitle: subtitle)
                .padding(.trailing, -8)
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .tint(SettingsStyle.toggleTint)
                .padding(.trailing, 16)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Row opening a pop-up menu with the options (modern iOS «pull-down» picker).
struct SettingsOption<Value: Hashable>: Identifiable {
    let value: Value
    let title: String

    var id: Value { value }
}

struct SettingsMenuRow<Value: Hashable>: View {
    var icon: String?
    let title: String
    let options: [SettingsOption<Value>]
    @Binding var selection: Value

    var body: some View {
        Menu {
            Picker(title, selection: $selection) {
                ForEach(options) { option in
                    Text(option.title).tag(option.value)
                }
            }
        } label: {
            SettingsRowContent(
                icon: icon,
                title: title,
                value: options.first(where: { $0.value == selection })?.title,
                accessory: .menu
            )
        }
        .buttonStyle(SettingsRowButtonStyle())
    }
}

/// Outbound link row with the `↗` glyph.
struct SettingsLinkRow: View {
    var icon: String?
    let title: String
    let url: URL

    var body: some View {
        Link(destination: url) {
            SettingsRowContent(icon: icon, title: title, accessory: .external)
        }
        .buttonStyle(SettingsRowButtonStyle())
    }
}

// MARK: - Single choice page

/// One option of a `SettingsChoicePage`.
struct SettingsChoice<Value: Hashable>: Identifiable {
    let value: Value
    let title: String
    var subtitle: String?

    var id: Value { value }
}

/// Pushed checklist for picking one value.
struct SettingsChoicePage<Value: Hashable>: View {
    let title: String
    let choices: [SettingsChoice<Value>]
    let selection: Value
    var footer: String?
    let onSelect: (Value) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        SettingsScreen(title: title) {
            SettingsGroup(footer: footer) {
                ForEach(Array(choices.enumerated()), id: \.element.id) { index, choice in
                    if index > 0 { SettingsDivider(inset: 16) }
                    Button {
                        Haptics.selection()
                        onSelect(choice.value)
                        Task {
                            try? await Task.sleep(nanoseconds: 220_000_000)
                            dismiss()
                        }
                    } label: {
                        SettingsRowContent(
                            title: choice.title,
                            subtitle: choice.subtitle,
                            accessory: choice.value == selection ? .checkmark : .none
                        )
                    }
                    .buttonStyle(SettingsRowButtonStyle())
                    .accessibilityAddTraits(choice.value == selection ? .isSelected : [])
                }
            }
        }
    }
}

/// Row that pushes a `SettingsChoicePage` and shows the current choice.
struct SettingsChoiceLink<Value: Hashable>: View {
    var icon: String?
    let title: String
    let choices: [SettingsChoice<Value>]
    let selection: Value
    var footer: String?
    let onSelect: (Value) -> Void

    var body: some View {
        SettingsNavigationRow(
            icon: icon,
            title: title,
            value: choices.first(where: { $0.value == selection })?.title
        ) {
            SettingsChoicePage(
                title: title,
                choices: choices,
                selection: selection,
                footer: footer,
                onSelect: onSelect
            )
        }
    }
}
