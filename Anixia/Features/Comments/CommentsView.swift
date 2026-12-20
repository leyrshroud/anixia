import SwiftUI
import AnixCore

@MainActor
final class CommentsViewModel: ObservableObject {
    let releaseId: Int

    @Published private(set) var sort: CommentSortType = .newest
    @Published private(set) var isSubmitting = false
    @Published var draftText = ""
    @Published var draftSpoiler = false
    @Published var editingComment: ReleaseComment?
    @Published var toast: String?

    let paginator: Paginator<ReleaseComment>

    init(releaseId: Int) {
        self.releaseId = releaseId
        self.paginator = Paginator<ReleaseComment> { client, page in
            try await client.releaseComments(releaseId: releaseId, page: page, sort: .newest)
        }
    }

    func changeSort(_ newSort: CommentSortType, client: AnixClient) async {
        guard newSort != sort else { return }
        sort = newSort
        let id = releaseId
        paginator.reset { client, page in
            try await client.releaseComments(releaseId: id, page: page, sort: newSort)
        }
        await paginator.loadIfNeeded(client: client)
    }

    func beginEdit(_ comment: ReleaseComment) {
        editingComment = comment
        draftText = comment.message
        draftSpoiler = comment.isSpoiler
    }

    func cancelEdit() {
        editingComment = nil
        draftText = ""
        draftSpoiler = false
    }

    func submit(client: AnixClient) async {
        let message = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty, !isSubmitting else { return }
        isSubmitting = true
        defer { isSubmitting = false }

        do {
            if let editing = editingComment {
                try await client.editReleaseComment(commentId: editing.id, message: message, spoiler: draftSpoiler)
                paginator.replace(editing.updating(message: message, isSpoiler: draftSpoiler, isEdited: true))
                editingComment = nil
                toast = "Комментарий изменён"
            } else {
                let created = try await client.addReleaseComment(
                    releaseId: releaseId,
                    message: message,
                    spoiler: draftSpoiler
                )
                paginator.prepend(created)
                toast = "Комментарий отправлен"
            }
            draftText = ""
            draftSpoiler = false
            Haptics.success()
        } catch {
            toast = error.localizedDescription
            Haptics.error()
        }
    }

    func vote(_ comment: ReleaseComment, tapped: CommentVoteType, client: AnixClient) async {
        guard tapped != .none else { return }
        let next = CommentVoting.next(current: comment.voteType, tapped: tapped)
        let optimistic = comment.applyingVote(next)
        paginator.replace(optimistic)
        do {
            try await client.voteReleaseComment(commentId: comment.id, vote: tapped)
        } catch {
            paginator.replace(comment)
            toast = error.localizedDescription
            Haptics.error()
        }
    }

    func delete(_ comment: ReleaseComment, client: AnixClient) async {
        do {
            try await client.deleteReleaseComment(commentId: comment.id)
            paginator.replace(comment.updating(message: "", isDeleted: true))
            toast = "Комментарий удалён"
            Haptics.success()
        } catch {
            toast = error.localizedDescription
            Haptics.error()
        }
    }
}

/// Full paginated release comments screen (`fragment_comments.xml`).
struct CommentsView: View {
    let context: CommentsRouteContext

    @EnvironmentObject private var appState: AppState
    @Environment(\.anixNavigator) private var navigator
    @StateObject private var viewModel: CommentsViewModel
    @StateObject private var paginator: Paginator<ReleaseComment>

    init(context: CommentsRouteContext) {
        self.context = context
        let vm = CommentsViewModel(releaseId: context.releaseId)
        _viewModel = StateObject(wrappedValue: vm)
        _paginator = StateObject(wrappedValue: vm.paginator)
    }

    private var displayedTotal: Int {
        paginator.totalCount > 0 ? paginator.totalCount : paginator.items.count
    }

    var body: some View {
        VStack(spacing: 0) {
            AnixNavHeader(title: "Комментарии")

            ScrollView {
                VStack(spacing: 0) {
                    filterBar
                    content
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
                placeholder: viewModel.editingComment == nil ? "Ваш комментарий" : "Редактировать комментарий...",
                bannerText: viewModel.editingComment != nil ? "Редактирование комментария" : nil,
                onCancelBanner: { viewModel.cancelEdit() },
                isSubmitting: viewModel.isSubmitting,
                isAuthenticated: appState.isAuthenticated,
                autoFocus: context.focusComposer,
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

    private var filterBar: some View {
        HStack(spacing: 12) {
            Text("\(displayedTotal) всего")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(AnixColors.textSecondary)
                .lineLimit(1)

            Spacer(minLength: 8)

            Menu {
                ForEach(CommentSortType.allCases) { option in
                    Button {
                        Haptics.selection()
                        Task { await viewModel.changeSort(option, client: appState.client) }
                    } label: {
                        HStack {
                            Text(option.title)
                            if viewModel.sort == option {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "line.3.horizontal.decrease")
                        .font(.system(size: 13, weight: .semibold))
                    Text(viewModel.sort.title)
                        .font(.system(size: 13.5, weight: .medium))
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(AnixColors.textSecondaryLight)
                .padding(.horizontal, 14)
                .frame(height: 36)
                .background(AnixColors.surface, in: Capsule())
                .overlay(Capsule().strokeBorder(AnixColors.border, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Сортировка комментариев")
        }
        .padding(.horizontal, AnixLayout.horizontalPadding)
        .padding(.top, 10)
        .padding(.bottom, 6)
    }

    @ViewBuilder
    private var content: some View {
        if paginator.items.isEmpty && (paginator.isLoading || !paginator.hasLoaded) {
            VStack(spacing: 0) {
                ForEach(0..<6, id: \.self) { _ in
                    SkeletonCommentRow()
                    CommentDivider()
                }
            }
        } else if paginator.items.isEmpty, let error = paginator.errorMessage {
            EmptyStateView.error(error) {
                Task { await paginator.refresh(client: appState.client) }
            }
            .padding(.top, 32)
        } else if paginator.items.isEmpty {
            EmptyStateView(
                systemImage: "bubble.left.and.bubble.right",
                title: "Нет комментариев",
                message: "Будьте первым, кто поделится впечатлением об этом релизе."
            )
            .padding(.top, 40)
        } else {
            LazyVStack(spacing: 0) {
                ForEach(paginator.items) { comment in
                    CommentRowView(
                        comment: comment,
                        isOwn: appState.currentProfile?.id == comment.profile.id,
                        onReply: {
                            navigator.push(.replies(RepliesRouteContext(parent: comment, releaseId: context.releaseId)))
                        },
                        onVote: { tapped in
                            guard appState.isAuthenticated else {
                                appState.showAuthSheet = true
                                return
                            }
                            Task { await viewModel.vote(comment, tapped: tapped, client: appState.client) }
                        },
                        onEdit: {
                            viewModel.beginEdit(comment)
                        },
                        onDelete: {
                            Task { await viewModel.delete(comment, client: appState.client) }
                        },
                        onShowReplies: {
                            navigator.push(.replies(RepliesRouteContext(parent: comment, releaseId: context.releaseId)))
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
        }
    }
}
