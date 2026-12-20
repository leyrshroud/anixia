import SwiftUI
import AnixCore

/// Sheet showing collections that contain a release, plus the user's own collections to add/remove it.
struct ReleaseCollectionsSheet: View {
    let releaseId: Int
    let releaseTitle: String
    let onOpenCollection: (Int) -> Void

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var releaseCollections: [AnimeCollection] = []
    @State private var myCollections: [AnimeCollection] = []
    @State private var memberIds: Set<Int> = []
    @State private var isLoading = false
    @State private var busyIds: Set<Int> = []
    @State private var errorMessage: String?
    @State private var toast: String?

    var body: some View {
        VStack(spacing: 0) {
            AnixSheetGrip()

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Коллекции")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(AnixColors.textPrimary)
                    Text(releaseTitle)
                        .font(.system(size: 13))
                        .foregroundStyle(AnixColors.textSecondary)
                        .lineLimit(1)
                }
                Spacer()
                AnixIconButton("xmark", accessibilityLabel: "Закрыть", color: AnixColors.textSecondary) {
                    dismiss()
                }
            }
            .padding(.leading, 20)
            .padding(.trailing, 8)
            .padding(.bottom, 8)

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if isLoading {
                        ProgressView()
                            .tint(AnixColors.indicatorLabel)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 40)
                    } else if let errorMessage, releaseCollections.isEmpty && myCollections.isEmpty {
                        EmptyStateView.error(errorMessage) {
                            Task { await load() }
                        }
                    } else {
                        if !myCollections.isEmpty {
                            myCollectionsSection
                        }

                        VStack(alignment: .leading, spacing: 10) {
                            Text("Встречается в коллекциях")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(AnixColors.textSecondary)
                                .padding(.horizontal, 16)

                            if releaseCollections.isEmpty {
                                Text("Этот релиз пока не добавлен в публичные коллекции.")
                                    .font(.system(size: 14))
                                    .foregroundStyle(AnixColors.textTertiary)
                                    .padding(.horizontal, 16)
                            } else {
                                LazyVStack(spacing: 8) {
                                    ForEach(releaseCollections) { col in
                                        publicRow(col)
                                    }
                                }
                                .padding(.horizontal, 16)
                            }
                        }
                    }
                }
                .padding(.vertical, 12)
            }
        }
        .background(AnixColors.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .task { await load() }
        .anixToast($toast)
    }

    private var myCollectionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Мои коллекции")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(AnixColors.textSecondary)
                .padding(.horizontal, 16)

            LazyVStack(spacing: 8) {
                ForEach(myCollections) { col in
                    let isAdded = memberIds.contains(col.id)
                    let isBusy = busyIds.contains(col.id)
                    Button {
                        Task { await toggleMembership(col) }
                    } label: {
                        HStack(spacing: 12) {
                            thumb(col)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(col.title)
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(AnixColors.textPrimary)
                                    .lineLimit(1)
                                Text(col.isPrivate ? "Приватная" : "Публичная")
                                    .font(.system(size: 12))
                                    .foregroundStyle(AnixColors.textSecondary)
                            }
                            Spacer()
                            if isBusy {
                                ProgressView().tint(AnixColors.indicatorLabel)
                            } else {
                                Image(systemName: isAdded ? "checkmark.circle.fill" : "plus.circle")
                                    .font(.system(size: 22))
                                    .foregroundStyle(isAdded ? AnixColors.votePositive : AnixColors.indicatorLabel)
                            }
                        }
                        .padding(10)
                        .anixCard(radius: 14)
                    }
                    .buttonStyle(.plain)
                    .disabled(isBusy)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func publicRow(_ col: AnimeCollection) -> some View {
        Button {
            Haptics.tap()
            dismiss()
            onOpenCollection(col.id)
        } label: {
            HStack(spacing: 12) {
                thumb(col)
                VStack(alignment: .leading, spacing: 3) {
                    Text(col.title)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(AnixColors.textPrimary)
                        .lineLimit(1)
                    HStack(spacing: 8) {
                        if let creator = col.creator, !creator.login.isEmpty {
                            Text(creator.login)
                                .font(.system(size: 12))
                                .foregroundStyle(AnixColors.textSecondary)
                                .lineLimit(1)
                        }
                        HStack(spacing: 3) {
                            Image(systemName: "heart.fill")
                                .font(.system(size: 10))
                            Text(AnixFormat.compact(col.favoritesCount))
                                .font(.system(size: 12).monospacedDigit())
                        }
                        .foregroundStyle(AnixColors.textTertiary)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AnixColors.textTertiary)
            }
            .padding(10)
            .anixCard(radius: 14)
        }
        .buttonStyle(.plain)
    }

    private func thumb(_ col: AnimeCollection) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return Color.clear
            .frame(width: 68, height: 42)
            .overlay {
                let url = col.image.isEmpty ? (col.releases.first?.image ?? "") : col.image
                if url.isEmpty {
                    ZStack {
                        AnixColors.iconContainer.opacity(0.4)
                        Image(systemName: "rectangle.stack")
                            .foregroundStyle(AnixColors.indicatorLabel)
                    }
                } else {
                    AsyncPosterImage(urlString: url, showsPlaceholderIcon: false)
                }
            }
            .clipShape(shape)
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            let publicRes = try await appState.client.releaseCollections(releaseId: releaseId, page: 0)
            releaseCollections = publicRes.content
            memberIds = Set(publicRes.content.map(\.id))
            if appState.isAuthenticated, let myId = appState.currentProfile?.id {
                if let myRes = try? await appState.client.profileCollections(profileId: myId, page: 0) {
                    myCollections = myRes.content
                }
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func toggleMembership(_ col: AnimeCollection) async {
        busyIds.insert(col.id)
        defer { busyIds.remove(col.id) }
        let isAdded = memberIds.contains(col.id)
        do {
            if isAdded {
                try await appState.client.removeReleaseFromCollection(collectionId: col.id, releaseId: releaseId)
                memberIds.remove(col.id)
                toast = "Удалено из «\(col.title)»"
            } else {
                try await appState.client.addReleaseToCollection(collectionId: col.id, releaseId: releaseId)
                memberIds.insert(col.id)
                toast = "Добавлено в «\(col.title)»"
            }
            Haptics.success()
        } catch {
            toast = error.localizedDescription
            Haptics.error()
        }
    }
}
