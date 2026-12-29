import SwiftUI

/// Shown instead of the page of a deleted or hidden title.
struct ReleaseUnavailableView: View {
    let showsRemoveButton: Bool
    let isRemoving: Bool
    let onBack: () -> Void
    let onRemove: () -> Void

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    AnixLottieView(name: "not-found-sticker")
                        .frame(width: 180, height: 180)
                        .accessibilityHidden(true)

                    Rectangle()
                        .fill(AnixColors.textPrimary.opacity(0.08))
                        .frame(width: 220, height: 1)

                    Text("Страница не найдена")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(AnixColors.textPrimary)
                        .padding(.top, 16)

                    Text("Возможно, она была удалена и больше недоступна")
                        .font(.system(size: 15))
                        .foregroundStyle(AnixColors.textSecondary)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 6)

                    VStack(spacing: 10) {
                        AnixFilledButton("Вернуться назад", action: onBack)
                        if showsRemoveButton {
                            AnixFilledButton(
                                "Удалить из закладок",
                                kind: .neutral,
                                isLoading: isRemoving,
                                action: onRemove
                            )
                        }
                    }
                    .frame(width: 268)
                    .padding(.top, 32)
                }
                .multilineTextAlignment(.center)
                .padding(32)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollIndicators(.hidden)
        }
    }
}
