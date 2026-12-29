import SwiftUI
import AnixCore

struct StreamingPlatformsRoute: Hashable {
    let releaseId: Int
    let title: String
    /// Nothing but the official platforms may be offered for this title.
    let isOfficialOnly: Bool
    /// Already loaded by the title page, if it got that far.
    let platforms: [StreamingPlatform]

    init(release: Release, platforms: [StreamingPlatform] = []) {
        self.releaseId = release.id
        self.title = release.displayTitle
        self.isOfficialOnly = release.watchAccess == .officialOnly
        self.platforms = platforms
    }
}

/// «Онлайн просмотр»: licensed services that show the title.
struct StreamingPlatformsView: View {
    let route: StreamingPlatformsRoute

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var platforms: [StreamingPlatform]
    @State private var isLoading: Bool
    @State private var errorMessage: String?

    init(route: StreamingPlatformsRoute) {
        self.route = route
        _platforms = State(initialValue: route.platforms)
        _isLoading = State(initialValue: route.platforms.isEmpty)
    }

    var body: some View {
        VStack(spacing: 0) {
            header

            ScrollView {
                content
                    .padding(.horizontal, AnixLayout.horizontalPadding)
                    .padding(.top, 8)
                    .padding(.bottom, 32)
            }
            .anixReadableWidth()
        }
        .background(AnixColors.background.ignoresSafeArea())
        .task {
            if platforms.isEmpty { await load() }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Button {
                Haptics.tap()
                dismiss()
            } label: {
                AnixSquareIcon(systemName: "arrow.left")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Назад")

            VStack(alignment: .leading, spacing: 1) {
                Text("Онлайн просмотр")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(AnixColors.textPrimary)
                Text(route.title)
                    .font(.system(size: 12.5))
                    .foregroundStyle(AnixColors.textSecondary)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 8)
        .frame(height: 56)
        .background(AnixColors.background)
    }

    @ViewBuilder
    private var content: some View {
        if isLoading {
            SkeletonView(height: 128, cornerRadius: SettingsStyle.cardRadius)
        } else if let errorMessage {
            EmptyStateView.error(errorMessage) {
                Task { await load() }
            }
            .padding(.top, 32)
        } else if platforms.isEmpty {
            EmptyStateView(
                systemImage: "play.slash",
                title: "Площадок пока нет",
                message: "Не удалось найти официальный сервис, где можно посмотреть этот тайтл."
            )
            .padding(.top, 32)
        } else {
            SettingsGroup(
                footer: route.isOfficialOnly
                    ? "Другие источники скрыты в вашем регионе по требованию правообладателей."
                    : nil
            ) {
                ForEach(platforms) { platform in
                    row(platform)
                    if platform.id != platforms.last?.id {
                        SettingsDivider(inset: 72)
                    }
                }
            }
        }
    }

    private func row(_ platform: StreamingPlatform) -> some View {
        Button {
            Haptics.tap()
            if let link = platform.link { openURL(link) }
        } label: {
            HStack(spacing: 14) {
                PlatformIcon(platform: platform, size: 42, cornerRadius: 11)
                Text(platform.name)
                    .font(.system(size: 17))
                    .foregroundStyle(AnixColors.textPrimary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(AnixColors.textTertiary)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 64)
            .contentShape(Rectangle())
        }
        .buttonStyle(SettingsRowButtonStyle())
        .accessibilityHint("Откроется вне приложения")
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            platforms = try await appState.client.streamingPlatforms(releaseId: route.releaseId)
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

/// Entry to the licensed services above the list of voiceovers.
struct OfficialPlatformsRow: View {
    let platforms: [StreamingPlatform]
    let action: () -> Void

    var body: some View {
        SettingsGroup {
            Button {
                Haptics.tap()
                action()
            } label: {
                HStack(spacing: 8) {
                    Text("Официальные площадки")
                        .font(.system(size: 17))
                        .foregroundStyle(AnixColors.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Spacer(minLength: 8)
                    HStack(spacing: 4) {
                        ForEach(platforms.prefix(3)) { platform in
                            PlatformIcon(platform: platform, size: 26, cornerRadius: 7)
                        }
                    }
                    .accessibilityHidden(true)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(AnixColors.textTertiary)
                }
                .padding(.horizontal, 16)
                .frame(minHeight: SettingsStyle.rowMinHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(SettingsRowButtonStyle())
        }
    }
}

private struct PlatformIcon: View {
    let platform: StreamingPlatform
    let size: CGFloat
    let cornerRadius: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            AnixColors.surface
            if platform.icon.isEmpty {
                Image(systemName: "play.tv")
                    .font(.system(size: size * 0.4))
                    .foregroundStyle(AnixColors.textTertiary)
            } else {
                AsyncPosterImage(urlString: platform.icon, showsPlaceholderIcon: false)
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay(shape.strokeBorder(AnixColors.border, lineWidth: 1))
    }
}
