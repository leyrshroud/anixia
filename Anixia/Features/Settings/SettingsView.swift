import SwiftUI
import AnixCore

/// «Настройки»: every group of the Anixart v11 preferences, rebuilt as a modern iOS
/// settings hub — account card, card groups, one pushed page per section.
struct SettingsView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.anixNavigator) private var navigator

    @State private var showSignOutConfirm = false
    @State private var toast: String?

    private static let rulesURL = URL(string: "https://anixart-app.com/rules/")!
    private static let termsURL = URL(string: "https://anixart-app.com/terms/")!

    private var appVersion: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }

    var body: some View {
        SettingsScreen(title: "Настройки", leadingIcon: "xmark") {
            accountCard

            SettingsGroup {
                SettingsNavigationRow(icon: "bell.badge.fill", title: "Уведомления") {
                    NotificationSettingsView()
                }
                SettingsDivider()
                SettingsNavigationRow(icon: "play.rectangle.fill", title: "Воспроизведение") {
                    PlaybackSettingsView()
                }
                SettingsDivider()
                SettingsNavigationRow(icon: "paintpalette.fill", title: "Внешний вид") {
                    AppearanceSettingsView()
                }
            }

            SettingsGroup {
                SettingsNavigationRow(icon: "internaldrive.fill", title: "Данные и память") {
                    DataSettingsView()
                }
                SettingsDivider()
                SettingsNavigationRow(icon: "slider.horizontal.3", title: "Дополнительно") {
                    AdvancedSettingsView()
                }
            }

            SettingsGroup(header: "Сообщество") {
                SettingsLinkRow(icon: "person.3.fill", title: "Правила сообщества", url: Self.rulesURL)
                SettingsDivider()
                SettingsLinkRow(icon: "doc.text.fill", title: "Пользовательское соглашение", url: Self.termsURL)
            }

            if appState.isAuthenticated {
                SettingsGroup {
                    Button {
                        Haptics.tap()
                        showSignOutConfirm = true
                    } label: {
                        Text("Выйти из аккаунта")
                            .font(.system(size: 17))
                            .foregroundStyle(SettingsStyle.destructive)
                            .frame(maxWidth: .infinity, minHeight: SettingsStyle.rowMinHeight)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(SettingsRowButtonStyle())
                }
            }

            versionFooter
        }
        .confirmationDialog(
            "Выйти из аккаунта \(appState.currentProfile?.login ?? "")?",
            isPresented: $showSignOutConfirm,
            titleVisibility: .visible
        ) {
            Button("Выйти", role: .destructive) {
                Task {
                    await appState.signOut()
                    toast = "Вы вышли из аккаунта"
                }
            }
            Button("Отмена", role: .cancel) {}
        }
        .anixToast($toast)
    }

    // MARK: - Account

    @ViewBuilder
    private var accountCard: some View {
        if appState.isAuthenticated, let profile = appState.currentProfile {
            Button {
                Haptics.tap()
                navigator.push(.profile(profile.id))
            } label: {
                HStack(spacing: 14) {
                    AvatarView(urlString: profile.avatar, size: 60)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(profile.login)
                            .font(.system(size: 21, weight: .semibold))
                            .foregroundStyle(AnixColors.textPrimary)
                            .lineLimit(1)
                        Text("Открыть профиль")
                            .font(.system(size: 14))
                            .foregroundStyle(AnixColors.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(AnixColors.textTertiary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(SettingsRowButtonStyle())
            .background(SettingsStyle.card)
            .clipShape(RoundedRectangle(cornerRadius: SettingsStyle.cardRadius, style: .continuous))
        } else if !appState.isAuthenticated {
            Button {
                Haptics.tap()
                appState.showAuthSheet = true
            } label: {
                HStack(spacing: 14) {
                    AnixartLogoView(size: 40)
                        .frame(width: 60, height: 60)
                        .background(Circle().fill(SettingsStyle.iconGradient))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Войти в Anixart")
                            .font(.system(size: 21, weight: .semibold))
                            .foregroundStyle(AnixColors.textPrimary)
                        Text("Закладки и история на всех устройствах")
                            .font(.system(size: 14))
                            .foregroundStyle(AnixColors.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(AnixColors.textTertiary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(SettingsRowButtonStyle())
            .background(SettingsStyle.card)
            .clipShape(RoundedRectangle(cornerRadius: SettingsStyle.cardRadius, style: .continuous))
        }
    }

    private var versionFooter: some View {
        VStack(spacing: 6) {
            AnixartLogoView(size: 26)
                .opacity(0.55)
            Text("Anixia \(appVersion)")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(AnixColors.textSecondary)
            Text("Неофициальный клиент Anixart для iOS")
                .font(.system(size: 12.5))
                .foregroundStyle(AnixColors.textTertiary)

            authorCredit
                .padding(.top, 8)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
    }

    /// «Порт на iOS — @KioDmitry»: a small capsule that opens the author's Telegram.
    private var authorCredit: some View {
        Link(destination: URL(string: "https://t.me/KioDmitry")!) {
            HStack(spacing: 8) {
                Image(systemName: "paperplane.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 22, height: 22)
                    .background(
                        LinearGradient(
                            colors: [Color(hex: "#37AEE2"), Color(hex: "#1E96C8")],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        in: Circle()
                    )
                (Text("Порт на iOS ")
                    .foregroundColor(AnixColors.textSecondary)
                 + Text("by ")
                    .foregroundColor(AnixColors.textTertiary)
                 + Text("@KioDmitry")
                    .foregroundColor(AnixColors.indicatorLabel)
                    .fontWeight(.semibold))
                    .font(.system(size: 13))
            }
            .padding(.leading, 5)
            .padding(.trailing, 14)
            .frame(height: 32)
            .background(SettingsStyle.card, in: Capsule())
            .overlay(Capsule().strokeBorder(AnixColors.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Порт на iOS: KioDmitry в Telegram")
    }
}
