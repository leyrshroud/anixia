import SwiftUI

/// Reputation level in a coloured frame: green above zero, red below.
struct ReputationBadge: View {
    let level: Int

    private var color: Color {
        if level > 0 { return AnixColors.votePositive }
        return level < 0 ? AnixColors.voteNegative : AnixColors.textSecondary
    }

    var body: some View {
        Text("\(level)")
            .font(.system(size: 13, weight: .semibold).monospacedDigit())
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .frame(height: 20)
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(color.opacity(0.85), lineWidth: 1.2)
            )
            .accessibilityLabel("Уровень репутации: \(level)")
    }
}

/// «Уровень репутации»: opens from the level in the profile. The limits of every level are on the
/// site page behind «Узнать подробнее», as in the original app.
struct ReputationSheet: View {
    let level: Int

    @Environment(\.dismiss) private var dismiss
    @State private var showDetails = false

    private static let detailsURL = URL(string: "https://anixart-app.com/in-app/about-reputation?dark=true")!

    var body: some View {
        VStack(spacing: 0) {
            AnixSheetGrip()

            ScrollView {
                VStack(spacing: 14) {
                    Image("AnixaLike")
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: 160, height: 160)
                        .accessibilityHidden(true)

                    HStack(spacing: 10) {
                        Text("Уровень репутации")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(AnixColors.textPrimary)
                        ReputationBadge(level: level)
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        Text("Повышайте репутацию, оставляя полезные комментарии, создавая интересные коллекции и заводя новых друзей.")
                        Text("Помните: в случае токсичного поведения уровень репутации будет падать. Чем ниже уровень, тем больше ограничений на социальную активность в приложении.")
                    }
                    .font(.system(size: 15))
                    .lineSpacing(2)
                    .foregroundStyle(AnixColors.textBody)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 24)
                .padding(.top, 12)
                .padding(.bottom, 16)
            }
            .scrollIndicators(.hidden)

            VStack(spacing: 4) {
                Button {
                    Haptics.tap()
                    showDetails = true
                } label: {
                    Text("Узнать подробнее")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(AnixColors.watchButtonFg)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(AnixColors.watchButtonBg, in: Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    Haptics.tap()
                    dismiss()
                } label: {
                    Text("Понятно")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(AnixColors.textSecondaryLight)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 8)
        }
        .background(AnixColors.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .presentationDetents([.height(530), .large])
        .presentationDragIndicator(.hidden)
        .sheet(isPresented: $showDetails) {
            CommentRulesSheet(url: Self.detailsURL, title: "Уровни репутации")
        }
    }
}
