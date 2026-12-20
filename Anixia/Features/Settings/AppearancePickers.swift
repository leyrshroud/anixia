import SwiftUI
import UIKit
import AnixCore

// MARK: - App icon

/// Launcher icons of Anixart v11 (`AppIcon` enum: Default, Classic, Dream, Rime).
enum AppIconChoice: String, CaseIterable, Identifiable {
    case standard
    case classic
    case dream
    case rime

    var id: String { rawValue }

    /// `nil` — the primary `AppIcon`; otherwise an alternate icon set from the asset catalog.
    var alternateName: String? {
        switch self {
        case .standard: return nil
        case .classic: return "AppIcon-Classic"
        case .dream: return "AppIcon-Dream"
        case .rime: return "AppIcon-Rime"
        }
    }

    var title: String {
        switch self {
        case .standard: return "Основная"
        case .classic: return "Классика"
        case .dream: return "Мечта"
        case .rime: return "Иней"
        }
    }

    var previewAsset: String {
        switch self {
        case .standard: return "AppIconPreview-Default"
        case .classic: return "AppIconPreview-Classic"
        case .dream: return "AppIconPreview-Dream"
        case .rime: return "AppIconPreview-Rime"
        }
    }

    @MainActor
    static var current: AppIconChoice {
        let name = UIApplication.shared.alternateIconName
        return allCases.first { $0.alternateName == name } ?? .standard
    }
}

/// «Иконка приложения»: horizontal row of icon previews; tap to switch.
struct AppIconPicker: View {
    @State private var selection: AppIconChoice = .standard
    @State private var isChanging = false
    var onMessage: (String) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 16) {
                ForEach(AppIconChoice.allCases) { icon in
                    Button {
                        choose(icon)
                    } label: {
                        tile(icon)
                    }
                    .buttonStyle(.plain)
                    .disabled(isChanging)
                    .accessibilityLabel("Иконка «\(icon.title)»")
                    .accessibilityAddTraits(icon == selection ? .isSelected : [])
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
        .onAppear { selection = AppIconChoice.current }
    }

    private func tile(_ icon: AppIconChoice) -> some View {
        let isSelected = icon == selection
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return VStack(spacing: 8) {
            Image(icon.previewAsset)
                .resizable()
                .interpolation(.high)
                .frame(width: 64, height: 64)
                .clipShape(shape)
                .overlay(shape.strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                .padding(3)
                .overlay(
                    RoundedRectangle(cornerRadius: 19, style: .continuous)
                        .strokeBorder(isSelected ? SettingsStyle.accent : Color.clear, lineWidth: 2.5)
                )
                .overlay(alignment: .bottomTrailing) {
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 20))
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(AnixColors.background, SettingsStyle.accent)
                            .background(Circle().fill(AnixColors.background).padding(2))
                            .offset(x: 4, y: 4)
                    }
                }
            Text(icon.title)
                .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? AnixColors.textPrimary : AnixColors.textSecondary)
        }
        .animation(.easeOut(duration: 0.15), value: isSelected)
    }

    private func choose(_ icon: AppIconChoice) {
        guard icon != selection else {
            Haptics.tap()
            onMessage("Эта иконка уже стоит")
            return
        }
        guard UIApplication.shared.supportsAlternateIcons else {
            Haptics.error()
            onMessage("Смена иконки недоступна на этом устройстве")
            return
        }
        Haptics.selection()
        isChanging = true
        let previous = selection
        selection = icon
        UIApplication.shared.setAlternateIconName(icon.alternateName) { error in
            Task { @MainActor in
                isChanging = false
                if error != nil {
                    selection = previous
                    Haptics.error()
                    onMessage("Не удалось сменить иконку")
                }
            }
        }
    }
}

// MARK: - Release view type

/// «Вид отображения релизов»: two preview cards («Списком» / «Карточками»), like the
/// original `CardRadioButton` pair.
struct ReleaseViewTypePicker: View {
    @Binding var selection: ReleaseViewType

    var body: some View {
        HStack(spacing: 12) {
            ForEach(ReleaseViewType.allCases) { type in
                Button {
                    guard selection != type else { return }
                    Haptics.selection()
                    withAnimation(.easeOut(duration: 0.18)) { selection = type }
                } label: {
                    card(type)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(type.title)
                .accessibilityAddTraits(selection == type ? .isSelected : [])
            }
        }
        .padding(14)
    }

    private func card(_ type: ReleaseViewType) -> some View {
        let isSelected = selection == type
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return VStack(spacing: 10) {
            preview(type)
                .frame(height: 92)
                .frame(maxWidth: .infinity)
                .padding(10)
                .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            HStack(spacing: 6) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 16))
                    .foregroundStyle(isSelected ? SettingsStyle.accent : AnixColors.textTertiary)
                Text(type.title)
                    .font(.system(size: 15, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? AnixColors.textPrimary : AnixColors.textSecondary)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity)
        .background(shape.fill(isSelected ? AnixColors.indicator.opacity(0.35) : Color.white.opacity(0.03)))
        .overlay(shape.strokeBorder(isSelected ? SettingsStyle.accent : SettingsStyle.separator, lineWidth: isSelected ? 1.5 : 1))
        .contentShape(shape)
    }

    @ViewBuilder
    private func preview(_ type: ReleaseViewType) -> some View {
        let tint = selection == type ? SettingsStyle.accent : AnixColors.textTertiary
        switch type {
        case .list:
            VStack(spacing: 7) {
                ForEach(0..<3, id: \.self) { _ in
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(tint.opacity(0.85))
                            .frame(width: 16, height: 24)
                        VStack(alignment: .leading, spacing: 4) {
                            Capsule().fill(tint.opacity(0.7)).frame(height: 4)
                            Capsule().fill(tint.opacity(0.35)).frame(width: 30, height: 4)
                        }
                    }
                }
            }
        case .cards:
            VStack(spacing: 7) {
                ForEach(0..<2, id: \.self) { _ in
                    HStack(spacing: 6) {
                        ForEach(0..<3, id: \.self) { _ in
                            VStack(spacing: 3) {
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .fill(tint.opacity(0.85))
                                    .frame(height: 30)
                                Capsule().fill(tint.opacity(0.45)).frame(height: 4)
                            }
                        }
                    }
                }
            }
        }
    }
}
