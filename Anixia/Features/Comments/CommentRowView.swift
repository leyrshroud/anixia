import SwiftUI
import UIKit
import AnixCore

// MARK: - Shared comment helpers

enum CommentVoting {
    /// Tapping the active arrow again clears the vote.
    static func next(current: CommentVoteType, tapped: CommentVoteType) -> CommentVoteType {
        current == tapped ? .none : tapped
    }

    /// `#70A873` positive, `#C24F4E` negative, `#9E9E9E` zero.
    static func scoreColor(_ score: Int) -> Color {
        if score > 0 { return AnixColors.votePositive }
        if score < 0 { return AnixColors.voteNegative }
        return AnixColors.textSecondary
    }
}

extension ReleaseComment {
    /// Returns a copy with selected fields replaced (models are immutable).
    func updating(
        message: String? = nil,
        isSpoiler: Bool? = nil,
        isEdited: Bool? = nil,
        isDeleted: Bool? = nil,
        replyCount: Int? = nil
    ) -> ReleaseComment {
        ReleaseComment(
            id: id,
            message: message ?? self.message,
            timestamp: timestamp,
            type: type,
            vote: vote,
            profile: profile,
            parentCommentId: parentCommentId,
            voteCount: voteCount,
            likesCount: likesCount,
            isSpoiler: isSpoiler ?? self.isSpoiler,
            isEdited: isEdited ?? self.isEdited,
            isDeleted: isDeleted ?? self.isDeleted,
            isReply: isReply,
            replyCount: replyCount ?? self.replyCount,
            canLike: canLike,
            postedAtEpisode: postedAtEpisode,
            release: release
        )
    }
}

// MARK: - Comment row (`item_comment.xml`)

/// 42pt avatar, bold login + marks + relative date, `⋮` menu, spoiler box, «Ответить»,
/// colored vote cluster and the curved «Показать ответы (N) ›» thread link.
struct CommentRowView: View {
    let comment: ReleaseComment
    var isOwn: Bool = false
    var showsRepliesLink: Bool = true
    var messageLineLimit: Int? = nil
    var onReply: (() -> Void)? = nil
    var onVote: ((CommentVoteType) -> Void)? = nil
    var onEdit: (() -> Void)? = nil
    var onDelete: (() -> Void)? = nil
    var onShowReplies: (() -> Void)? = nil
    var onAuthorTap: (() -> Void)? = nil

    @State private var isRevealed = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button {
                onAuthorTap?()
            } label: {
                AvatarView(urlString: comment.profile.avatar, size: 42)
            }
            .buttonStyle(.plain)
            .disabled(onAuthorTap == nil)
            .accessibilityLabel("Профиль \(comment.profile.login)")

            VStack(alignment: .leading, spacing: 6) {
                header
                messageBody
                if !comment.isDeleted && comment.postedAtEpisode > 0 {
                    Text("На момент выхода \(comment.postedAtEpisode) серии")
                        .font(.system(size: 12))
                        .foregroundStyle(AnixColors.textTertiary)
                }
                footer
                if showsRepliesLink && comment.replyCount > 0, let onShowReplies {
                    repliesLink(action: onShowReplies)
                }
            }
        }
        .padding(.horizontal, AnixLayout.horizontalPadding)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 4) {
            Text(comment.profile.login.isEmpty ? "Пользователь" : comment.profile.login)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(AnixColors.textPrimary)
                .lineLimit(1)
            ProfileMarks(
                isVerified: comment.profile.isVerified,
                isSponsor: comment.profile.isSponsor,
                badgeImage: comment.profile.badgeImage,
                badgeName: comment.profile.badgeName
            )
            Text("· \(AnixFormat.relativeDate(comment.timestamp))\(comment.isEdited ? " · изм." : "")")
                .font(.system(size: 12))
                .foregroundStyle(AnixColors.textTertiary)
                .lineLimit(1)
                .fixedSize()
            Spacer(minLength: 4)
            if !comment.isDeleted {
                menu
            }
        }
    }

    private var menu: some View {
        Menu {
            Button {
                UIPasteboard.general.string = comment.message
                Haptics.success()
            } label: {
                Label("Копировать", systemImage: "doc.on.doc")
            }
            if isOwn {
                if let onEdit {
                    Button {
                        onEdit()
                    } label: {
                        Label("Редактировать", systemImage: "pencil")
                    }
                }
                if let onDelete {
                    Button(role: .destructive) {
                        onDelete()
                    } label: {
                        Label("Удалить", systemImage: "trash")
                    }
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .rotationEffect(.degrees(90))
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(AnixColors.textSecondary)
                .frame(width: 28, height: 24)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Действия с комментарием")
    }

    // MARK: Body

    @ViewBuilder
    private var messageBody: some View {
        if comment.isDeleted {
            Text("Комментарий удалён")
                .font(.system(size: 14).italic())
                .foregroundStyle(AnixColors.textTertiary)
        } else if comment.isSpoiler && !isRevealed {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "eye.slash")
                        .font(.system(size: 13))
                    Text("Комментарий содержит спойлер")
                        .font(.system(size: 14, weight: .medium))
                }
                .foregroundStyle(AnixColors.textSecondaryLight)
                Button {
                    Haptics.tap()
                    withAnimation(.easeOut(duration: 0.2)) { isRevealed = true }
                } label: {
                    Text("Показать")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(AnixColors.indicatorLabel)
                        .padding(.horizontal, 12)
                        .frame(height: 28)
                        .background(AnixColors.indicator, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AnixColors.spoilerBg, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(AnixColors.border, lineWidth: 1)
            )
        } else {
            Text(comment.message)
                .font(.system(size: 14.5))
                .foregroundStyle(AnixColors.textBody)
                .lineSpacing(2)
                .lineLimit(messageLineLimit)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 0) {
            if let onReply, !comment.isDeleted {
                Button {
                    Haptics.tap()
                    onReply()
                } label: {
                    Text("Ответить")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(AnixColors.textSecondary)
                        .frame(height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 8)
            voteCluster
        }
    }

    private var voteCluster: some View {
        let vote = comment.voteType
        return HStack(spacing: 2) {
            voteButton(systemName: "chevron.down", isActive: vote == .dislike, activeColor: AnixColors.voteNegative) {
                onVote?(.dislike)
            }
            .accessibilityLabel("Не нравится")

            Text("\(comment.voteCount)")
                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                .foregroundStyle(CommentVoting.scoreColor(comment.voteCount))
                .frame(minWidth: 24)

            voteButton(systemName: "chevron.up", isActive: vote == .like, activeColor: AnixColors.votePositive) {
                onVote?(.like)
            }
            .accessibilityLabel("Нравится")
        }
        .disabled(onVote == nil || !comment.canLike || comment.isDeleted)
    }

    private func voteButton(systemName: String, isActive: Bool, activeColor: Color, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.selection()
            action()
        } label: {
            Image(systemName: systemName)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(isActive ? activeColor : AnixColors.textSecondary)
                .frame(width: 30, height: 28)
                .background(isActive ? activeColor.opacity(0.16) : Color.clear, in: Capsule())
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Replies link

    private func repliesLink(action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            HStack(spacing: 6) {
                ThreadConnector()
                    .stroke(AnixColors.separator, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    .frame(width: 14, height: 14)
                    .offset(y: -4)
                Text("Показать ответы (\(comment.replyCount)) ›")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(AnixColors.indicatorLabel)
            }
            .frame(height: 26)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Small curved «└» thread line drawn before the replies link.
struct ThreadConnector: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + 1, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX + 1, y: rect.maxY - 6))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + 7, y: rect.maxY),
            control: CGPoint(x: rect.minX + 1, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        return path
    }
}

/// Hairline divider between comment rows (inset past the avatar).
struct CommentDivider: View {
    var body: some View {
        Rectangle()
            .fill(AnixColors.border)
            .frame(height: 1)
            .padding(.leading, AnixLayout.horizontalPadding + 54)
    }
}
