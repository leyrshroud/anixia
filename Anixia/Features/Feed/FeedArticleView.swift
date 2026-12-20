import SwiftUI
import UIKit
import AnixCore

// MARK: - Shared EditorJS Block Renderer & HTML Helper

enum FeedHTML {
    static func decodeEntities(_ input: String) -> String {
        HTMLText.decodeEntities(input)
    }

    static func stripTags(_ input: String) -> String {
        HTMLText.plain(input)
    }

    /// Server HTML → styled text: bold / italic / underline / strike, tappable links,
    /// `<br>`, paragraphs and list bullets. Unknown `<…>` stays as plain text.
    static func attributedString(
        from html: String,
        fontSize: CGFloat = 15,
        textColor: Color = AnixColors.textBody,
        linkColor: Color = AnixColors.verifiedBlue
    ) -> AttributedString {
        var output = AttributedString()
        var boldDepth = 0
        var italicDepth = 0
        var underlineDepth = 0
        var strikeDepth = 0
        var currentLink: URL?

        func append(_ text: String) {
            guard !text.isEmpty else { return }
            var chunk = AttributedString(text)
            var font = Font.system(size: fontSize, weight: boldDepth > 0 ? .bold : .regular)
            if italicDepth > 0 { font = font.italic() }
            chunk.font = font
            if underlineDepth > 0 { chunk.underlineStyle = .single }
            if strikeDepth > 0 { chunk.strikethroughStyle = .single }
            if let currentLink {
                chunk.link = currentLink
                chunk.foregroundColor = linkColor
            } else {
                chunk.foregroundColor = textColor
            }
            output.append(chunk)
        }

        func adjust(_ depth: inout Int, closing: Bool) {
            depth = closing ? max(depth - 1, 0) : depth + 1
        }

        var pending = ""
        func flush() {
            append(pending)
            pending = ""
        }

        for token in HTMLText.tokenize(html) {
            switch token {
            case .text(let text):
                pending += text
            case .lineBreak:
                pending += "\n"
            case .paragraphBreak:
                pending += "\n\n"
            case .listItem:
                pending += "\n• "
            case .tag(let name, let isClosing, let href):
                flush()
                switch name {
                case "b", "strong": adjust(&boldDepth, closing: isClosing)
                case "i", "em": adjust(&italicDepth, closing: isClosing)
                case "u", "ins": adjust(&underlineDepth, closing: isClosing)
                case "s", "strike", "del": adjust(&strikeDepth, closing: isClosing)
                case "a": currentLink = isClosing ? nil : href
                default: break
                }
            }
        }
        flush()
        return trimmed(output)
    }

    /// Drops leading / trailing blank lines and collapses 3+ newlines produced by nested blocks.
    private static func trimmed(_ input: AttributedString) -> AttributedString {
        var result = input
        while let first = result.characters.first, first.isWhitespace {
            result.removeSubrange(result.startIndex..<result.index(afterCharacter: result.startIndex))
        }
        while let last = result.characters.last, last.isWhitespace {
            let lastIndex = result.index(beforeCharacter: result.endIndex)
            result.removeSubrange(lastIndex..<result.endIndex)
        }
        while let range = result.range(of: "\n\n\n") {
            result.replaceSubrange(range, with: AttributedString("\n\n"))
        }
        return result
    }
}

enum FeedDateFormatter {
    private static let monthsShort = [
        "янв.", "фев.", "мар.", "апр.", "мая", "июн.",
        "июл.", "авг.", "сен.", "окт.", "ноя.", "дек.",
    ]

    /// Formats feed post dates like Screenshot #2: `вчера в 14:45`, `сегодня в 09:12`, `15 дек. в 18:20`.
    static func articleTimestamp(_ timestamp: Int) -> String {
        guard timestamp > 0 else { return "" }
        let date = Date(timeIntervalSince1970: TimeInterval(timestamp))
        let delta = Date().timeIntervalSince(date)
        if delta >= 0 && delta < 60 { return "только что" }
        if delta >= 0 && delta < 3600 { return "\(Int(delta / 60)) мин. назад" }

        let calendar = Calendar.current
        let timeParts = calendar.dateComponents([.hour, .minute], from: date)
        let timeStr = String(format: "%02d:%02d", timeParts.hour ?? 0, timeParts.minute ?? 0)

        if calendar.isDateInToday(date) {
            return "сегодня в \(timeStr)"
        }
        if calendar.isDateInYesterday(date) {
            return "вчера в \(timeStr)"
        }

        let parts = calendar.dateComponents([.day, .month, .year], from: date)
        let day = parts.day ?? 1
        let month = monthsShort[max(0, min(11, (parts.month ?? 1) - 1))]
        let currentYear = calendar.component(.year, from: Date())
        if parts.year == currentYear {
            return "\(day) \(month) в \(timeStr)"
        }
        return "\(day) \(month) \(parts.year ?? currentYear)"
    }
}

/// Shared block renderer used in both `FeedPostCard` (inline feed preview) and `FeedArticleView` (full post).
struct FeedBlockRenderer: View {
    let block: FeedArticleBlock
    var isPreview: Bool = false
    var onTapMedia: ((String) -> Void)? = nil

    @Environment(\.openURL) private var openURL
    @State private var currentMediaIndex = 0

    var body: some View {
        switch block.type.lowercased() {
        case "header":
            if !block.text.isEmpty {
                Text(FeedHTML.attributedString(from: block.text, fontSize: isPreview ? 17 : 20, textColor: AnixColors.textPrimary))
                    .fontWeight(.bold)
                    .lineSpacing(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, isPreview ? 16 : 0)
            }

        case "delimiter":
            Rectangle()
                .fill(AnixColors.separator)
                .frame(height: 1)
                .padding(.vertical, 6)
                .padding(.horizontal, isPreview ? 16 : 0)

        case "quote":
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(AnixColors.indicatorLabel)
                    .frame(width: 3)
                VStack(alignment: .leading, spacing: 4) {
                    Text(FeedHTML.attributedString(from: block.text, fontSize: 15, textColor: AnixColors.textBody))
                        .italic()
                        .lineSpacing(3)
                    if !block.caption.isEmpty {
                        Text("— \(FeedHTML.stripTags(block.caption))")
                            .font(.system(size: 13))
                            .foregroundStyle(AnixColors.textSecondary)
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AnixColors.surfaceBlock, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(.horizontal, isPreview ? 16 : 0)

        case "media", "image":
            if !block.imageURLs.isEmpty {
                let ratio = CGFloat(min(2.0, max(0.58, block.imageAspectRatio ?? (4.0 / 3.0))))
                VStack(spacing: 6) {
                    if block.imageURLs.count == 1, let firstURL = block.imageURLs.first {
                        mediaTile(url: firstURL, aspectRatio: ratio)
                    } else {
                        TabView(selection: $currentMediaIndex) {
                            ForEach(Array(block.imageURLs.enumerated()), id: \.offset) { idx, url in
                                mediaTile(url: url, aspectRatio: ratio)
                                    .tag(idx)
                            }
                        }
                        .tabViewStyle(.page(indexDisplayMode: .automatic))
                        .aspectRatio(ratio, contentMode: .fit)
                    }

                    if !block.caption.isEmpty {
                        Text(FeedHTML.stripTags(block.caption))
                            .font(.system(size: 12))
                            .foregroundStyle(AnixColors.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, isPreview ? 16 : 0)
                    }
                }
            }

        case "list":
            if !block.text.isEmpty {
                Text(FeedHTML.attributedString(from: block.text, fontSize: 15, textColor: AnixColors.textBody))
                    .lineSpacing(4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, isPreview ? 16 : 0)
            }

        case "embed":
            embedCard

        default:
            if !block.text.isEmpty {
                Text(FeedHTML.attributedString(from: block.text, fontSize: isPreview ? 15 : 15.5, textColor: AnixColors.textBody))
                    .lineSpacing(3)
                    .lineLimit(isPreview ? 8 : nil)
                    .tint(AnixColors.verifiedBlue)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, isPreview ? 16 : 0)
            }
        }
    }

    private func mediaTile(url: String, aspectRatio: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: isPreview ? 0 : 14, style: .continuous)
        return Color.clear
            .aspectRatio(aspectRatio, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .overlay(
                AsyncPosterImage(
                    urlString: url,
                    contentMode: .fill,
                    showsPlaceholderIcon: false
                )
            )
            .clipShape(shape)
            .contentShape(shape)
            .onTapGesture {
                onTapMedia?(url)
            }
    }

    @ViewBuilder
    private var embedCard: some View {
        let title = block.embedTitle.isEmpty ? block.embedURL : block.embedTitle
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        if !title.isEmpty {
            Button {
                if let url = URL(string: block.embedURL), url.scheme != nil {
                    openURL(url)
                }
            } label: {
                HStack(spacing: 12) {
                    if !block.embedImage.isEmpty {
                        Color.clear
                            .frame(width: 64, height: 64)
                            .overlay(AsyncPosterImage(urlString: block.embedImage, showsPlaceholderIcon: false))
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    } else {
                        ZStack {
                            AnixColors.surface
                            Image(systemName: "link")
                                .font(.system(size: 18))
                                .foregroundStyle(AnixColors.verifiedBlue)
                        }
                        .frame(width: 52, height: 52)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        if !block.embedService.isEmpty {
                            Text(block.embedService)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(AnixColors.verifiedBlue)
                                .lineLimit(1)
                        }
                        Text(title)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(AnixColors.textPrimary)
                            .lineLimit(2)
                    }

                    Spacer(minLength: 0)

                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(AnixColors.textTertiary)
                }
                .padding(10)
                .background(AnixColors.surfaceBlock, in: shape)
                .overlay(shape.strokeBorder(AnixColors.border, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, isPreview ? 16 : 0)
        }
    }
}

// MARK: - Full Article + Comments Screen

@MainActor
private final class ArticleCommentsViewModel: ObservableObject {
    let articleId: Int

    @Published private(set) var sort: CommentSortType = .popular
    @Published private(set) var isSubmitting = false
    @Published var draftText = ""
    @Published var draftSpoiler = false
    @Published var editingComment: ReleaseComment?
    @Published var replyingTo: ReleaseComment?
    @Published var toast: String?

    let paginator: Paginator<ReleaseComment>

    init(articleId: Int) {
        self.articleId = articleId
        self.paginator = Paginator<ReleaseComment> { client, page in
            try await client.articleComments(articleId: articleId, page: page, sort: .popular)
        }
    }

    func changeSort(_ newSort: CommentSortType, client: AnixClient) async {
        guard newSort != sort else { return }
        sort = newSort
        let id = articleId
        paginator.reset { client, page in
            try await client.articleComments(articleId: id, page: page, sort: newSort)
        }
        await paginator.loadIfNeeded(client: client)
    }

    func beginEdit(_ comment: ReleaseComment) {
        replyingTo = nil
        editingComment = comment
        draftText = comment.message
        draftSpoiler = comment.isSpoiler
    }

    func beginReply(_ comment: ReleaseComment) {
        editingComment = nil
        replyingTo = comment
        if draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !comment.profile.login.isEmpty {
            draftText = "\(comment.profile.login), "
        }
    }

    func cancelBanner() {
        if editingComment != nil {
            editingComment = nil
            draftText = ""
            draftSpoiler = false
        } else {
            replyingTo = nil
        }
    }

    func submit(client: AnixClient) async -> Int? {
        let message = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty, !isSubmitting else { return nil }
        isSubmitting = true
        defer { isSubmitting = false }

        do {
            if let editing = editingComment {
                try await client.editArticleComment(commentId: editing.id, message: message, spoiler: draftSpoiler)
                paginator.replace(editing.updating(message: message, isSpoiler: draftSpoiler, isEdited: true))
                editingComment = nil
                toast = "Комментарий изменён"
            } else {
                let parent = replyingTo
                let created = try await client.addArticleComment(
                    articleId: articleId,
                    message: message,
                    spoiler: draftSpoiler,
                    parentCommentId: parent?.id,
                    replyToProfileId: parent?.profile.id
                )
                if let parent {
                    paginator.replace(parent.updating(replyCount: parent.replyCount + 1))
                } else {
                    paginator.prepend(created)
                }
                replyingTo = nil
                toast = "Комментарий отправлен"
            }
            draftText = ""
            draftSpoiler = false
            Haptics.success()
            return paginator.totalCount > 0 ? paginator.totalCount : paginator.items.count
        } catch {
            toast = error.localizedDescription
            Haptics.error()
            return nil
        }
    }

    func vote(_ comment: ReleaseComment, tapped: CommentVoteType, client: AnixClient) async {
        guard tapped != .none else { return }
        let next = CommentVoting.next(current: comment.voteType, tapped: tapped)
        let optimistic = comment.applyingVote(next)
        paginator.replace(optimistic)
        do {
            try await client.voteArticleComment(commentId: comment.id, vote: tapped)
        } catch {
            paginator.replace(comment)
            toast = error.localizedDescription
            Haptics.error()
        }
    }

    func delete(_ comment: ReleaseComment, client: AnixClient) async {
        do {
            try await client.deleteArticleComment(commentId: comment.id)
            paginator.replace(comment.updating(message: "", isDeleted: true))
            toast = "Комментарий удалён"
            Haptics.success()
        } catch {
            toast = error.localizedDescription
            Haptics.error()
        }
    }
}

/// Full article reader with rich blocks, voting, channel subscription, and real comments.
struct FeedArticleView: View {
    @State private var article: FeedArticle

    @EnvironmentObject private var appState: AppState
    @Environment(\.anixNavigator) private var navigator
    @StateObject private var commentsVM: ArticleCommentsViewModel
    @StateObject private var paginator: Paginator<ReleaseComment>
    @State private var isTogglingSub = false

    init(article: FeedArticle) {
        _article = State(initialValue: article)
        let vm = ArticleCommentsViewModel(articleId: article.id)
        _commentsVM = StateObject(wrappedValue: vm)
        _paginator = StateObject(wrappedValue: vm.paginator)
    }

    private var shareURL: URL? {
        URL(string: "https://anixart.tv/article/\(article.id)")
    }

    private var bannerText: String? {
        if commentsVM.editingComment != nil { return "Редактирование комментария" }
        if let replying = commentsVM.replyingTo { return "Ответ пользователю \(replying.profile.login)" }
        return nil
    }

    var body: some View {
        VStack(spacing: 0) {
            AnixNavHeader(
                title: article.channel?.title ?? article.author?.login ?? "Запись",
                subtitle: FeedDateFormatter.articleTimestamp(article.creationDate)
            ) {
                if let shareURL {
                    ShareLink(item: shareURL) {
                        AnixHeaderIcon(systemName: "square.and.arrow.up")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Поделиться")
                }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    articleHeader

                    if !article.title.isEmpty && !article.blocks.contains(where: { $0.type.lowercased() == "header" }) {
                        Text(FeedHTML.stripTags(article.title))
                            .font(.system(size: 21, weight: .bold))
                            .foregroundStyle(AnixColors.textPrimary)
                    }

                    if article.blocks.isEmpty {
                        if !article.summaryText.isEmpty {
                            Text(FeedHTML.attributedString(from: article.summaryText, fontSize: 15.5, textColor: AnixColors.textBody))
                                .lineSpacing(4)
                        }
                        if !article.previewImage.isEmpty {
                            Color.clear
                                .aspectRatio(4.0 / 3.0, contentMode: .fit)
                                .overlay(AsyncPosterImage(urlString: article.previewImage, contentMode: .fill, showsPlaceholderIcon: false))
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                    } else {
                        ForEach(article.blocks) { block in
                            FeedBlockRenderer(block: block, isPreview: false)
                        }
                    }

                    if article.isSigned, let author = article.author, !author.login.isEmpty {
                        Button {
                            if author.id > 0 { navigator.push(.profile(author.id)) }
                        } label: {
                            Text("Автор: \(author.login)")
                                .font(.system(size: 13))
                                .foregroundStyle(AnixColors.textSecondary)
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 2)
                    }

                    actionFooter

                    Rectangle()
                        .fill(AnixColors.separator)
                        .frame(height: 1)
                        .padding(.vertical, 4)

                    commentsSection
                }
                .padding(.horizontal, AnixLayout.horizontalPadding)
                .padding(.vertical, 14)
                .anixReadableWidth()
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .refreshable {
                await paginator.refresh(client: appState.client)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            CommentComposerBar(
                text: $commentsVM.draftText,
                isSpoiler: $commentsVM.draftSpoiler,
                placeholder: commentsVM.editingComment == nil ? "Ваш комментарий..." : "Редактировать комментарий...",
                bannerText: bannerText,
                onCancelBanner: { commentsVM.cancelBanner() },
                isSubmitting: commentsVM.isSubmitting,
                isAuthenticated: appState.isAuthenticated,
                onRequireAuth: { appState.showAuthSheet = true },
                onSubmit: {
                    Task {
                        if let updated = await commentsVM.submit(client: appState.client) {
                            article = article.updatingCommentCount(updated)
                        }
                    }
                }
            )
        }
        .task(id: PaginatorLoadKey(paginator)) {
            await paginator.loadIfNeeded(client: appState.client)
            if paginator.totalCount > 0 {
                article = article.updatingCommentCount(paginator.totalCount)
            }
        }
        .anixToast($commentsVM.toast, bottomPadding: 110)
    }

    private var articleHeader: some View {
        HStack(spacing: 10) {
            AvatarView(
                urlString: article.channel?.avatar ?? article.author?.avatar ?? "",
                size: 40
            )
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(article.channel?.title ?? article.author?.login ?? "Запись")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(AnixColors.textPrimary)
                        .lineLimit(1)
                    if article.channel?.isVerified == true || article.author?.isVerified == true {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(AnixColors.verifiedBlue)
                    }
                }
                Text(FeedDateFormatter.articleTimestamp(article.creationDate))
                    .font(.system(size: 12))
                    .foregroundStyle(AnixColors.textTertiary)
            }
            Spacer(minLength: 8)

            if let channel = article.channel, channel.id > 0 {
                Button {
                    toggleSubscription(channel: channel)
                } label: {
                    Text(channel.isSubscribed ? "Вы подписаны" : "Подписаться")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(channel.isSubscribed ? AnixColors.textSecondaryLight : AnixColors.textPrimary)
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .background(
                            channel.isSubscribed ? AnixColors.surfaceBlock : AnixColors.surface,
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(AnixColors.border, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .disabled(isTogglingSub)
            }
        }
    }

    private var actionFooter: some View {
        HStack(spacing: 10) {
            HStack(spacing: 5) {
                Image(systemName: "bubble.left")
                    .font(.system(size: 13))
                Text(AnixFormat.compact(article.commentCount))
                    .font(.system(size: 13, weight: .medium).monospacedDigit())
            }
            .foregroundStyle(AnixColors.textSecondaryLight)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(AnixColors.surface, in: Capsule())

            if let shareURL {
                ShareLink(item: shareURL) {
                    HStack(spacing: 5) {
                        Image(systemName: "arrowshape.turn.up.right")
                            .font(.system(size: 13))
                        Text(AnixFormat.compact(article.repostCount))
                            .font(.system(size: 13, weight: .medium).monospacedDigit())
                    }
                    .foregroundStyle(AnixColors.textSecondaryLight)
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                    .background(AnixColors.surface, in: Capsule())
                }
                .buttonStyle(.plain)
            }

            Spacer()

            HStack(spacing: 2) {
                Button {
                    vote(.dislike)
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(article.voteType == .dislike ? AnixColors.voteNegative : AnixColors.textTertiary)
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)

                Text("\(article.voteCount)")
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    .foregroundStyle(CommentVoting.scoreColor(article.voteCount))
                    .frame(minWidth: 24)

                Button {
                    vote(.like)
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(article.voteType == .like ? AnixColors.votePositive : AnixColors.textTertiary)
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.top, 2)
    }

    private var commentsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(paginator.totalCount > 0 ? "Комментарии · \(AnixFormat.compact(paginator.totalCount))" : "Комментарии")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(AnixColors.textPrimary)

                Spacer()

                Menu {
                    ForEach(CommentSortType.allCases) { option in
                        Button {
                            Haptics.selection()
                            Task { await commentsVM.changeSort(option, client: appState.client) }
                        } label: {
                            HStack {
                                Text(option.title)
                                if commentsVM.sort == option {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(commentsVM.sort.title)
                            .font(.system(size: 12, weight: .medium))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundStyle(AnixColors.textSecondaryLight)
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(AnixColors.surface, in: Capsule())
                }
            }

            if paginator.items.isEmpty && (paginator.isLoading || !paginator.hasLoaded) {
                VStack(spacing: 0) {
                    ForEach(0..<4, id: \.self) { _ in
                        SkeletonCommentRow()
                        CommentDivider()
                    }
                }
            } else if paginator.items.isEmpty, let error = paginator.errorMessage {
                EmptyStateView.error(error) {
                    Task { await paginator.refresh(client: appState.client) }
                }
            } else if paginator.items.isEmpty {
                Text("Комментариев пока нет. Напишите первым!")
                    .font(.system(size: 14))
                    .foregroundStyle(AnixColors.textSecondary)
                    .padding(.vertical, 16)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(paginator.items) { comment in
                        CommentRowView(
                            comment: comment,
                            isOwn: appState.currentProfile?.id == comment.profile.id,
                            showsRepliesLink: false,
                            onReply: {
                                guard appState.isAuthenticated else {
                                    appState.showAuthSheet = true
                                    return
                                }
                                commentsVM.beginReply(comment)
                            },
                            onVote: { tapped in
                                guard appState.isAuthenticated else {
                                    appState.showAuthSheet = true
                                    return
                                }
                                Task { await commentsVM.vote(comment, tapped: tapped, client: appState.client) }
                            },
                            onEdit: {
                                commentsVM.beginEdit(comment)
                            },
                            onDelete: {
                                Task { await commentsVM.delete(comment, client: appState.client) }
                            },
                            onAuthorTap: {
                                if comment.profile.id > 0 {
                                    navigator.push(.profile(comment.profile.id))
                                }
                            }
                        )
                        .onAppear {
                            Task { await paginator.loadMoreIfNeeded(current: comment, client: appState.client) }
                        }
                        CommentDivider()
                    }

                    PaginationFooter(
                        isLoading: paginator.isLoadingMore,
                        failed: paginator.loadMoreFailed
                    ) {
                        Task { await paginator.loadMore(client: appState.client) }
                    }
                }
                .padding(.horizontal, -AnixLayout.horizontalPadding)
            }
        }
    }

    private func vote(_ tapped: CommentVoteType) {
        guard tapped != .none else { return }
        guard appState.isAuthenticated else {
            appState.showAuthSheet = true
            return
        }
        Haptics.tap()
        let prev = article
        let next = CommentVoting.next(current: article.voteType, tapped: tapped)
        article = article.applyingVote(next)
        Task {
            do {
                try await appState.client.voteArticle(articleId: article.id, vote: tapped)
            } catch {
                article = prev
                commentsVM.toast = error.localizedDescription
                Haptics.error()
            }
        }
    }

    private func toggleSubscription(channel: FeedChannel) {
        guard appState.isAuthenticated else {
            appState.showAuthSheet = true
            return
        }
        isTogglingSub = true
        let prev = article
        let target = !channel.isSubscribed
        article = article.updatingChannelSubscribed(target)
        Haptics.tap()
        Task {
            defer { isTogglingSub = false }
            do {
                if target {
                    try await appState.client.subscribeChannel(channelId: channel.id)
                } else {
                    try await appState.client.unsubscribeChannel(channelId: channel.id)
                }
            } catch {
                article = prev
                commentsVM.toast = error.localizedDescription
                Haptics.error()
            }
        }
    }
}
