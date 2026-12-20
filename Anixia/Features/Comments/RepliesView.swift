import SwiftUI
import AnixCore

@MainActor
final class RepliesViewModel: ObservableObject {
    let releaseId: Int

    @Published var parent: ReleaseComment
    @Published var draftText = ""
    @Published var draftSpoiler = false
    @Published var replyTarget: CommentAuthor?
    @Published var editingComment: ReleaseComment?
    @Published private(set) var isSubmitting = false
    @Published var toast: String?

    let paginator: Paginator<ReleaseComment>

    init(parent: ReleaseComment, releaseId: Int) {
        self.parent = parent
        self.releaseId = releaseId
        let parentId = parent.id
        self.paginator = Paginator<ReleaseComment> { client, page in
            try await client.releaseCommentReplies(commentId: parentId, page: page, sort: .oldest)
        }
    }

    func targetReply(to author: CommentAuthor) {
        editingComment = nil
        replyTarget = author
        let mention = "@\(author.login), "
        if !author.login.isEmpty && !draftText.hasPrefix(mention) {
            draftText = mention + draftText
        }
    }

    func beginEdit(_ comment: ReleaseComment) {
        replyTarget = nil
        editingComment = comment
        draftText = comment.message
        draftSpoiler = comment.isSpoiler
    }

    func cancelBanner() {
        editingComment = nil
        replyTarget = nil
    }

    func submit(client: AnixClient) async {
        let message = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty, !isSubmitting else { return }
        isSubmitting = true
        defer { isSubmitting = false }

        do {
            if let editing = editingComment {
                try await client.editReleaseComment(commentId: editing.id, message: message, spoiler: draftSpoiler)
                let updated = editing.updating(message: message, isSpoiler: draftSpoiler, isEdited: true)
                if editing.id == parent.id {
                    parent = updated
                } else {
                    paginator.replace(updated)
                }
                editingComment = nil
                toast = "Ответ изменён"
            } else {
                let targetId = replyTarget?.id ?? parent.profile.id
                let created = try await client.addReleaseComment(
                    releaseId: releaseId,
                    message: message,
                    spoiler: draftSpoiler,
                    parentCommentId: parent.id,
                    replyToProfileId: targetId > 0 ? targetId : nil
                )
                paginator.prepend(created)
                parent = parent.updating(replyCount: parent.replyCount + 1)
                replyTarget = nil
                toast = "Ответ отправлен"
            }
            draftText = ""
            draftSpoiler = false
            Haptics.success()
        } catch {
            toast = error.localizedDescription
            Haptics.error()
        }
    }

    func voteParent(tapped: CommentVoteType, client: AnixClient) async {
        guard tapped != .none else { return }
        let next = CommentVoting.next(current: parent.voteType, tapped: tapped)
        let previous = parent
        parent = parent.applyingVote(next)
        do {
            try await client.voteReleaseComment(commentId: previous.id, vote: tapped)
        } catch {
            parent = previous
            toast = error.localizedDescription
            Haptics.error()
        }
    }

    func voteReply(_ reply: ReleaseComment, tapped: CommentVoteType, client: AnixClient) async {
        guard tapped != .none else { return }
        let next = CommentVoting.next(current: reply.voteType, tapped: tapped)
        let optimistic = reply.applyingVote(next)
        paginator.replace(optimistic)
        do {
            try await client.voteReleaseComment(commentId: reply.id, vote: tapped)
        } catch {
            paginator.replace(reply)
            toast = error.localizedDescription
            Haptics.error()
        }
    }

    func deleteReply(_ reply: ReleaseComment, client: AnixClient) async {
        do {
            try await client.deleteReleaseComment(commentId: reply.id)
            paginator.replace(reply.updating(message: "", isDeleted: true))
            toast = "Ответ удалён"
            Haptics.success()
        } catch {
            toast = error.localizedDescription
            Haptics.error()
        }
    }
}

/// Threaded comment replies screen (`fragment_replies.xml`).
struct RepliesView: View {
    let context: RepliesRouteContext

    @EnvironmentObject private var appState: AppState
    @Environment(\.anixNavigator) private var navigator
    @StateObject private var viewModel: RepliesViewModel
    @StateObject private var paginator: Paginator<ReleaseComment>

    init(context: RepliesRouteContext) {
        self.context = context
        let vm = RepliesViewModel(parent: context.parent, releaseId: context.releaseId)
        _viewModel = StateObject(wrappedValue: vm)
        _paginator = StateObject(wrappedValue: vm.paginator)
    }

    private var bannerText: String? {
        if viewModel.editingComment != nil {
            return "Редактирование ответа"
        }
        if let target = viewModel.replyTarget, !target.login.isEmpty {
            return "Ответ @\(target.login)"
        }
        return nil
    }

    var body: some View {
        VStack(spacing: 0) {
            AnixNavHeader(
                title: "Ответы",
                subtitle: viewModel.parent.replyCount > 0 ? "\(viewModel.parent.replyCount) \(AnixFormat.plural(viewModel.parent.replyCount, "ответ", "ответа", "ответов"))" : nil
            )

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    CommentRowView(
                        comment: viewModel.parent,
                        isOwn: appState.currentProfile?.id == viewModel.parent.profile.id,
                        showsRepliesLink: false,
                        onReply: {
                            viewModel.targetReply(to: viewModel.parent.profile)
                        },
                        onVote: { tapped in
                            guard appState.isAuthenticated else {
                                appState.showAuthSheet = true
                                return
                            }
                            Task { await viewModel.voteParent(tapped: tapped, client: appState.client) }
                        },
                        onEdit: {
                            viewModel.beginEdit(viewModel.parent)
                        },
                        onAuthorTap: {
                            if viewModel.parent.profile.id > 0 {
                                navigator.push(.profile(viewModel.parent.profile.id))
                            }
                        }
                    )
                    .background(AnixColors.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(AnixColors.border, lineWidth: 1)
                    )
                    .padding(.horizontal, AnixLayout.horizontalPadding)
                    .padding(.top, 8)
                    .padding(.bottom, 12)

                    Text("Ответы")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(AnixColors.textSecondary)
                        .padding(.horizontal, AnixLayout.horizontalPadding)
                        .padding(.bottom, 4)

                    repliesContent
                }
                .padding(.bottom, 16)
                .anixReadableWidth()
            }
            .scrollDismissesKeyboard(.interactively)
            .refreshable {
                await paginator.refresh(client: appState.client)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            CommentComposerBar(
                text: $viewModel.draftText,
                isSpoiler: $viewModel.draftSpoiler,
                placeholder: "Написать ответ...",
                bannerText: bannerText,
                onCancelBanner: { viewModel.cancelBanner() },
                isSubmitting: viewModel.isSubmitting,
                isAuthenticated: appState.isAuthenticated,
                onRequireAuth: { appState.showAuthSheet = true },
                onSubmit: {
                    Task { await viewModel.submit(client: appState.client) }
                }
            )
        }
        .task(id: PaginatorLoadKey(paginator)) {
            await paginator.loadIfNeeded(client: appState.client)
        }
        .anixToast($viewModel.toast, bottomPadding: 110)
    }

    @ViewBuilder
    private var repliesContent: some View {
        if paginator.items.isEmpty && (paginator.isLoading || !paginator.hasLoaded) {
            ForEach(0..<3, id: \.self) { _ in
                SkeletonCommentRow()
                CommentDivider()
            }
        } else if paginator.items.isEmpty, let error = paginator.errorMessage {
            EmptyStateView.error(error) {
                Task { await paginator.refresh(client: appState.client) }
            }
        } else if paginator.items.isEmpty {
            EmptyStateView(
                systemImage: "arrowshape.turn.up.left",
                title: "Ответов пока нет",
                message: "Напишите первый ответ в этой ветке."
            )
        } else {
            LazyVStack(spacing: 0) {
                ForEach(paginator.items) { reply in
                    CommentRowView(
                        comment: reply,
                        isOwn: appState.currentProfile?.id == reply.profile.id,
                        showsRepliesLink: false,
                        onReply: {
                            viewModel.targetReply(to: reply.profile)
                        },
                        onVote: { tapped in
                            guard appState.isAuthenticated else {
                                appState.showAuthSheet = true
                                return
                            }
                            Task { await viewModel.voteReply(reply, tapped: tapped, client: appState.client) }
                        },
                        onEdit: {
                            viewModel.beginEdit(reply)
                        },
                        onDelete: {
                            Task { await viewModel.deleteReply(reply, client: appState.client) }
                        },
                        onAuthorTap: {
                            if reply.profile.id > 0 {
                                navigator.push(.profile(reply.profile.id))
                            }
                        }
                    )
                    .padding(.leading, 14)
                    .onAppear {
                        Task { await paginator.loadMoreIfNeeded(current: reply, client: appState.client) }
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
        }
    }
}
