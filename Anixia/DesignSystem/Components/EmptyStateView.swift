import SwiftUI

/// Empty / sign-in invitation / error state: `72×72` icon circle, bold title,
/// secondary message and an optional pill action.
struct EmptyStateView: View {
    enum Kind {
        case empty
        case invite
        case error
    }

    let systemImage: String
    let title: String
    var message: String?
    var actionTitle: String?
    var actionSystemImage: String?
    var kind: Kind
    var action: (() -> Void)?

    init(
        systemImage: String,
        title: String,
        message: String? = nil,
        actionTitle: String? = nil,
        actionSystemImage: String? = nil,
        kind: Kind = .empty,
        action: (() -> Void)? = nil
    ) {
        self.systemImage = systemImage
        self.title = title
        self.message = message
        self.actionTitle = actionTitle
        self.actionSystemImage = actionSystemImage
        self.kind = kind
        self.action = action
    }

    private var circleFill: Color {
        switch kind {
        case .empty: return AnixColors.surface
        case .invite: return AnixColors.indicator
        case .error: return AnixColors.voteNegative.opacity(0.18)
        }
    }

    private var iconColor: Color {
        switch kind {
        case .empty: return AnixColors.textSecondary
        case .invite: return AnixColors.indicatorLabel
        case .error: return Color(hex: "#F2A7A5")
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: systemImage)
                .font(.system(size: 28, weight: .regular))
                .foregroundStyle(iconColor)
                .frame(width: 72, height: 72)
                .background(circleFill, in: Circle())
                .padding(.bottom, 16)

            Text(title)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(AnixColors.textPrimary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            if let message, !message.isEmpty {
                Text(message)
                    .font(.system(size: 14))
                    .foregroundStyle(AnixColors.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
            }

            if let actionTitle, let action {
                AnixFilledButton(
                    actionTitle,
                    systemImage: actionSystemImage,
                    kind: kind == .error ? .primary : .tonal,
                    height: 44,
                    fullWidth: false,
                    action: action
                )
                .padding(.top, 20)
            }
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 32)
        .frame(maxWidth: .infinity)
    }
}

extension EmptyStateView {
    /// Standard error state with a «Повторить» button.
    static func error(_ message: String, retry: @escaping () -> Void) -> EmptyStateView {
        EmptyStateView(
            systemImage: "wifi.exclamationmark",
            title: "Не удалось загрузить",
            message: message,
            actionTitle: "Повторить",
            actionSystemImage: "arrow.clockwise",
            kind: .error,
            action: retry
        )
    }

    /// Sign-in invitation used by Bookmarks, Feed, Profile and Notifications.
    static func invite(title: String, message: String, action: @escaping () -> Void) -> EmptyStateView {
        EmptyStateView(
            systemImage: "person.crop.circle",
            title: title,
            message: message,
            actionTitle: "Войти",
            kind: .invite,
            action: action
        )
    }
}
