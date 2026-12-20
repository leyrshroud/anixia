import SwiftUI
import UIKit
import AnixCore

/// Official Anixart v11 bottom sheet for video actions (matches Screenshots #1 & #2).
struct VideoActionSheet: View {
    let video: ReleaseVideoItem
    var fallbackReleaseId: Int = 0
    var fallbackReleaseTitle: String = ""
    var fallbackCategoryName: String = ""
    let isSaved: Bool
    var isUpdatingFavorite: Bool = false
    var onGoToRelease: ((Int) -> Void)?
    let onToggleFavorite: () -> Void
    let onCopyLink: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    private var resolvedReleaseId: Int {
        video.releaseId > 0 ? video.releaseId : fallbackReleaseId
    }

    private var resolvedReleaseTitle: String {
        video.releaseTitle.isEmpty ? fallbackReleaseTitle : video.releaseTitle
    }

    private var resolvedCategoryName: String {
        video.categoryName.isEmpty ? fallbackCategoryName : video.categoryName
    }

    private var authorAndDateLine: String {
        let author = video.authorLogin.isEmpty ? video.hostingName : video.authorLogin
        let date = video.timestamp > 0 ? FeedDateFormatter.articleTimestamp(video.timestamp) : ""
        if !author.isEmpty && !date.isEmpty { return "\(author) • \(date)" }
        return !author.isEmpty ? author : date
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            AnixSheetGrip()
                .frame(maxWidth: .infinity)

            // Video metadata header
            VStack(alignment: .leading, spacing: 4) {
                Text(video.title)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(AnixColors.textPrimary)
                    .lineLimit(2)

                if !authorAndDateLine.isEmpty {
                    Text(authorAndDateLine)
                        .font(.system(size: 13))
                        .foregroundStyle(AnixColors.textSecondary)
                        .lineLimit(1)
                }

                if !resolvedReleaseTitle.isEmpty {
                    Text(resolvedReleaseTitle)
                        .font(.system(size: 13))
                        .foregroundStyle(AnixColors.textSecondary)
                        .lineLimit(1)
                }

                if !resolvedCategoryName.isEmpty {
                    Text(resolvedCategoryName)
                        .font(.system(size: 13))
                        .foregroundStyle(AnixColors.textSecondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 14)

            Rectangle()
                .fill(AnixColors.border)
                .frame(height: 1)

            // Actions list
            VStack(spacing: 0) {
                if resolvedReleaseId > 0, let onGoToRelease {
                    actionRow(systemName: "info.circle", title: "Перейти к релизу") {
                        Haptics.tap()
                        dismiss()
                        onGoToRelease(resolvedReleaseId)
                    }
                }

                if !video.url.isEmpty {
                    actionRow(systemName: "arrow.up.forward.square", title: "Открыть в...") {
                        Haptics.tap()
                        if let url = URL(string: video.url), url.scheme?.hasPrefix("http") == true {
                            openURL(url)
                        }
                        dismiss()
                    }

                    actionRow(systemName: "link", title: "Скопировать ссылку") {
                        Haptics.success()
                        UIPasteboard.general.string = video.url
                        onCopyLink()
                        dismiss()
                    }
                }

                Button {
                    guard !isUpdatingFavorite else { return }
                    Haptics.tap()
                    onToggleFavorite()
                    dismiss()
                } label: {
                    HStack(spacing: 16) {
                        if isUpdatingFavorite {
                            ProgressView()
                                .tint(isSaved ? AnixColors.badgeRed : AnixColors.textPrimary)
                                .frame(width: 24, height: 24)
                        } else {
                            Image(systemName: isSaved ? "trash" : "plus")
                                .font(.system(size: 19, weight: .regular))
                                .foregroundStyle(isSaved ? AnixColors.badgeRed : AnixColors.textSecondaryLight)
                                .frame(width: 24)
                        }

                        Text(isSaved ? "Удалить из своих видео" : "Добавить к себе")
                            .font(.system(size: 15.5, weight: .medium))
                            .foregroundStyle(isSaved ? AnixColors.badgeRed : AnixColors.textPrimary)

                        Spacer()
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isUpdatingFavorite)
            }
            .padding(.top, 4)

            Spacer(minLength: 8)

            // Bottom close pill
            Button {
                Haptics.tap()
                dismiss()
            } label: {
                Text("Закрыть")
                    .font(.system(size: 15.5, weight: .semibold))
                    .foregroundStyle(AnixColors.textPrimary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(AnixColors.surface, in: Capsule())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16)
            .padding(.bottom, 14)
        }
        .background(AnixColors.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }

    private func actionRow(systemName: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(systemName: systemName)
                    .font(.system(size: 19, weight: .regular))
                    .foregroundStyle(AnixColors.textSecondaryLight)
                    .frame(width: 24)

                Text(title)
                    .font(.system(size: 15.5, weight: .medium))
                    .foregroundStyle(AnixColors.textPrimary)

                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
