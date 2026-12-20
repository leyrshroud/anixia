import SwiftUI
import PhotosUI
import UIKit
import AnixCore

// MARK: - Article Composer / Editor / Suggestion Sheet

struct ArticleComposerSheet: View {
    enum Mode {
        case create(FeedChannel)
        case edit(FeedChannel, FeedArticle)
        case suggest(FeedChannel)

        var channel: FeedChannel {
            switch self {
            case .create(let ch), .edit(let ch, _), .suggest(let ch):
                return ch
            }
        }

        var isSuggestion: Bool {
            if case .suggest = self { return true }
            return false
        }

        var isEditMode: Bool {
            if case .edit = self { return true }
            return false
        }

        var navigationTitle: String {
            switch self {
            case .create: return "Новая запись"
            case .edit: return "Редактировать запись"
            case .suggest: return "Предложить запись"
            }
        }

        var submitTitle: String {
            switch self {
            case .create: return "Опубликовать"
            case .edit: return "Сохранить"
            case .suggest: return "Предложить запись"
            }
        }
    }

    let mode: Mode
    let onSubmitted: (FeedArticle?) -> Void

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var headerText = ""
    @State private var bodyText = ""
    @State private var showQuoteSection = false
    @State private var quoteText = ""
    @State private var quoteCaption = ""
    @State private var isSigned = false

    @State private var uploadedImages: [ArticleUploadedImage] = []
    @State private var imagePickerItem: PhotosPickerItem?
    @State private var isUploadingImage = false

    @State private var mediaUploadToken: String?
    @State private var isCheckingEditor = true
    @State private var editorBlockedMessage: String?

    @State private var isSubmitting = false
    @State private var errorMessage: String?
    @State private var showRulesSheet = false

    private static let rulesURL = URL(string: "https://anixart-app.com/rules/")!

    init(mode: Mode, onSubmitted: @escaping (FeedArticle?) -> Void) {
        self.mode = mode
        self.onSubmitted = onSubmitted

        if case .edit(_, let article) = mode {
            let header = article.blocks.first(where: { $0.type == "header" })?.text ?? ""
            let paragraphs = article.blocks
                .filter { $0.type == "paragraph" }
                .map { FeedHTML.stripTags($0.text) }
                .filter { !$0.isEmpty }
            let quote = article.blocks.first(where: { $0.type == "quote" })
            let existingImages: [ArticleUploadedImage] = article.blocks
                .filter { $0.type == "media" }
                .flatMap { $0.imageURLs }
                .map { ArticleUploadedImage(id: UUID().uuidString, url: $0) }

            _headerText = State(initialValue: FeedHTML.stripTags(header))
            _bodyText = State(initialValue: paragraphs.joined(separator: "\n\n"))
            if let quote, !quote.text.isEmpty {
                _showQuoteSection = State(initialValue: true)
                _quoteText = State(initialValue: FeedHTML.stripTags(quote.text))
                _quoteCaption = State(initialValue: FeedHTML.stripTags(quote.caption))
            }
            _uploadedImages = State(initialValue: existingImages)
            _isSigned = State(initialValue: article.isSigned)
        } else {
            _isSigned = State(initialValue: mode.isSuggestion)
        }
    }

    private var hasContent: Bool {
        !headerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !quoteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !uploadedImages.isEmpty
    }

    private var canSubmit: Bool {
        hasContent && !isSubmitting && !isUploadingImage && !isCheckingEditor && editorBlockedMessage == nil
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            AnixColors.background.ignoresSafeArea()

            VStack(spacing: 0) {
                AnixSheetGrip()
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(mode.navigationTitle)
                            .font(.system(size: 18.5, weight: .bold))
                            .foregroundStyle(AnixColors.textPrimary)
                        Text(mode.channel.title)
                            .font(.system(size: 12.5))
                            .foregroundStyle(AnixColors.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    AnixIconButton("xmark", accessibilityLabel: "Закрыть", color: AnixColors.textSecondary) {
                        dismiss()
                    }
                    .disabled(isSubmitting)
                }
                .padding(.leading, 20)
                .padding(.trailing, 8)
                .padding(.bottom, 10)

                Rectangle().fill(AnixColors.border).frame(height: 1)

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if isCheckingEditor {
                            HStack(spacing: 10) {
                                ProgressView().tint(AnixColors.indicatorLabel)
                                Text("Проверяем доступность редактора...")
                                    .font(.system(size: 13.5))
                                    .foregroundStyle(AnixColors.textSecondary)
                            }
                            .padding(.vertical, 12)
                        } else if let blocked = editorBlockedMessage {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(alignment: .top, spacing: 10) {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .foregroundStyle(AnixColors.badgeRed)
                                    Text(blocked)
                                        .font(.system(size: 14))
                                        .foregroundStyle(AnixColors.textPrimary)
                                }
                                Button("Повторить") {
                                    Task { await checkEditor() }
                                }
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(AnixColors.indicatorLabel)
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(AnixColors.badgeRed.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }

                        if let errorMessage {
                            Text(errorMessage)
                                .font(.system(size: 13.5))
                                .foregroundStyle(AnixColors.badgeRed)
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(AnixColors.badgeRed.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }

                        // Header field
                        TextField(
                            "",
                            text: $headerText,
                            prompt: Text("Заголовок (необязательно)").foregroundColor(AnixColors.textTertiary)
                        )
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(AnixColors.textPrimary)
                        .padding(.horizontal, 16)
                        .frame(height: 50)
                        .background(AnixColors.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(AnixColors.border, lineWidth: 1))

                        // Body field
                        TextField(
                            "",
                            text: $bodyText,
                            prompt: Text("Текст записи...").foregroundColor(AnixColors.textTertiary),
                            axis: .vertical
                        )
                        .font(.system(size: 15.5))
                        .foregroundStyle(AnixColors.textPrimary)
                        .lineLimit(6...16)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                        .background(AnixColors.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(AnixColors.border, lineWidth: 1))

                        // Optional Quote section
                        quoteSection

                        // Images strip
                        imagesSection

                        // Sign toggle
                        VStack(spacing: 0) {
                            Toggle(isOn: $isSigned) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Подписать запись")
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundStyle(AnixColors.textPrimary)
                                    Text("Указать ваше имя под публикацией")
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(AnixColors.textSecondary)
                                }
                            }
                            .tint(AnixColors.indicatorLabel)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                        }
                        .background(AnixColors.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(AnixColors.border, lineWidth: 1))

                        // Rules notice
                        Button {
                            Haptics.tap()
                            showRulesSheet = true
                        } label: {
                            Text("Убедитесь, что запись соответствует правилам сообщества »")
                                .font(.system(size: 12.5))
                                .foregroundStyle(AnixColors.textSecondary)
                                .underline()
                                .padding(.horizontal, 4)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, AnixLayout.horizontalPadding)
                    .padding(.top, 14)
                    .padding(.bottom, 100)
                }
                .scrollDismissesKeyboard(.interactively)
            }

            // Bottom submit bar
            VStack(spacing: 0) {
                LinearGradient(
                    colors: [AnixColors.background.opacity(0), AnixColors.background],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 16)

                Button {
                    Haptics.tap()
                    Task { await submit() }
                } label: {
                    HStack(spacing: 8) {
                        if isSubmitting {
                            ProgressView().tint(canSubmit ? AnixColors.watchButtonFg : AnixColors.textSecondary)
                        }
                        Text(mode.submitTitle)
                            .font(.system(size: 15.5, weight: .semibold))
                    }
                    .foregroundStyle(canSubmit ? AnixColors.watchButtonFg : AnixColors.textTertiary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(canSubmit ? AnixColors.watchButtonBg : AnixColors.surface, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(!canSubmit)
                .padding(.horizontal, AnixLayout.horizontalPadding)
                .padding(.bottom, 16)
                .background(AnixColors.background)
            }
        }
        .preferredColorScheme(.dark)
        .task {
            await checkEditor()
        }
        .onChange(of: imagePickerItem) { item in
            guard let item else { return }
            Task { await handlePickedImage(item) }
        }
        .sheet(isPresented: $showRulesSheet) {
            CommentRulesSheet(url: Self.rulesURL, title: "Правила сообщества")
        }
        .interactiveDismissDisabled(isSubmitting)
    }

    // MARK: - Subsections

    @ViewBuilder
    private var quoteSection: some View {
        if showQuoteSection {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("Цитата", systemImage: "text.quote")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(AnixColors.textSecondaryLight)
                    Spacer()
                    Button("Убрать") {
                        showQuoteSection = false
                        quoteText = ""
                        quoteCaption = ""
                    }
                    .font(.system(size: 12.5))
                    .foregroundStyle(AnixColors.textTertiary)
                }
                TextField(
                    "",
                    text: $quoteText,
                    prompt: Text("Текст цитаты").foregroundColor(AnixColors.textTertiary),
                    axis: .vertical
                )
                .font(.system(size: 14.5))
                .foregroundStyle(AnixColors.textPrimary)
                .lineLimit(2...5)
                .padding(12)
                .background(AnixColors.surface.opacity(0.65), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                TextField(
                    "",
                    text: $quoteCaption,
                    prompt: Text("Автор цитаты (необязательно)").foregroundColor(AnixColors.textTertiary)
                )
                .font(.system(size: 13.5))
                .foregroundStyle(AnixColors.textPrimary)
                .padding(.horizontal, 12)
                .frame(height: 40)
                .background(AnixColors.surface.opacity(0.65), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .padding(12)
            .background(AnixColors.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(AnixColors.border, lineWidth: 1))
        } else {
            Button {
                Haptics.tap()
                withAnimation(.easeInOut(duration: 0.2)) { showQuoteSection = true }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "text.quote")
                    Text("Добавить цитату")
                }
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(AnixColors.indicatorLabel)
                .padding(.horizontal, 14)
                .frame(height: 36)
                .background(AnixColors.card, in: Capsule())
                .overlay(Capsule().strokeBorder(AnixColors.border, lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
    }

    private var imagesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Изображения")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(AnixColors.textSecondaryLight)
                .padding(.horizontal, 4)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    PhotosPicker(selection: $imagePickerItem, matching: .images) {
                        VStack(spacing: 6) {
                            if isUploadingImage {
                                ProgressView().tint(AnixColors.indicatorLabel)
                            } else {
                                Image(systemName: "photo.badge.plus")
                                    .font(.system(size: 22))
                                    .foregroundStyle(AnixColors.indicatorLabel)
                                Text("Добавить")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(AnixColors.textSecondary)
                            }
                        }
                        .frame(width: 88, height: 88)
                        .background(AnixColors.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(AnixColors.border, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(isUploadingImage || mediaUploadToken == nil || isSubmitting)

                    ForEach(uploadedImages) { img in
                        ZStack(alignment: .topTrailing) {
                            AsyncPosterImage(urlString: img.url, contentMode: .fill, showsPlaceholderIcon: false)
                                .frame(width: 88, height: 88)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(AnixColors.border, lineWidth: 1)
                                )

                            Button {
                                Haptics.tap()
                                uploadedImages.removeAll { $0.id == img.id }
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 22, height: 22)
                                    .background(Color.black.opacity(0.72), in: Circle())
                            }
                            .buttonStyle(.plain)
                            .padding(5)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Networking

    private func checkEditor() async {
        isCheckingEditor = true
        editorBlockedMessage = nil
        defer { isCheckingEditor = false }
        do {
            let res = try await appState.client.editorAvailable(
                channelId: mode.channel.id,
                isSuggestion: mode.isSuggestion,
                isEditMode: mode.isEditMode
            )
            mediaUploadToken = res.mediaUploadToken
        } catch {
            editorBlockedMessage = error.localizedDescription
        }
    }

    private func handlePickedImage(_ item: PhotosPickerItem) async {
        guard let mediaToken = mediaUploadToken else {
            errorMessage = "Токен загрузки изображений недоступен"
            return
        }
        guard let raw = try? await item.loadTransferable(type: Data.self),
              let (_, jpeg) = ChannelImageHelper.compressToJPEG(raw, maxDimension: 1920, quality: 0.85) else {
            errorMessage = "Не удалось прочитать изображение"
            return
        }
        isUploadingImage = true
        errorMessage = nil
        defer {
            isUploadingImage = false
            imagePickerItem = nil
        }
        do {
            let uploaded = try await appState.client.uploadArticleImage(mediaToken: mediaToken, imageData: jpeg)
            uploadedImages.append(uploaded)
            Haptics.success()
        } catch {
            errorMessage = error.localizedDescription
            Haptics.error()
        }
    }

    private func buildPayload() -> ArticlePayloadInput {
        var blocks: [ArticlePayloadBlockInput] = []
        let trimmedHeader = headerText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedHeader.isEmpty {
            blocks.append(.header(text: trimmedHeader, level: 2))
        }
        let paragraphs = bodyText
            .components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        for paragraph in paragraphs {
            let htmlSafe = paragraph.replacingOccurrences(of: "\n", with: "<br>")
            blocks.append(.paragraph(text: htmlSafe))
        }
        let trimmedQuote = quoteText.trimmingCharacters(in: .whitespacesAndNewlines)
        if showQuoteSection && !trimmedQuote.isEmpty {
            blocks.append(.quote(
                text: trimmedQuote,
                caption: quoteCaption.trimmingCharacters(in: .whitespacesAndNewlines)
            ))
        }
        if !uploadedImages.isEmpty {
            blocks.append(.media(items: uploadedImages))
        }
        return ArticlePayloadInput(blocks: blocks)
    }

    private func submit() async {
        guard canSubmit else { return }
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }
        let payload = buildPayload()

        do {
            let resultArticle: FeedArticle?
            switch mode {
            case .create(let channel):
                let res = try await appState.client.createArticle(
                    channelId: channel.id,
                    request: ArticleCreateEditRequest(isSigned: isSigned, payload: payload)
                )
                resultArticle = res.article
            case .edit(_, let existing):
                let res = try await appState.client.editArticle(
                    articleId: existing.id,
                    request: ArticleCreateEditRequest(isSigned: isSigned, payload: payload)
                )
                resultArticle = res.article
            case .suggest(let channel):
                let res = try await appState.client.createArticleSuggestion(
                    channelId: channel.id,
                    request: ArticleSuggestionCreateEditRequest(isSigned: isSigned, payload: payload)
                )
                resultArticle = res.article
            }
            Haptics.success()
            onSubmitted(resultArticle)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
            Haptics.error()
        }
    }
}

// MARK: - Channel Suggestions Moderation Sheet

struct ChannelSuggestionsSheet: View {
    let channel: FeedChannel
    let onChanged: () -> Void

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @StateObject private var paginator: Paginator<FeedArticle>
    @State private var busyIds: Set<Int> = []
    @State private var toast: String?

    init(channel: FeedChannel, onChanged: @escaping () -> Void) {
        self.channel = channel
        self.onChanged = onChanged
        let id = channel.id
        _paginator = StateObject(wrappedValue: Paginator<FeedArticle> { client, page in
            try await client.channelSuggestions(channelId: id, page: page)
        })
    }

    var body: some View {
        VStack(spacing: 0) {
            AnixSheetGrip()
            HStack {
                Text("Предложенные записи")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(AnixColors.textPrimary)
                Spacer()
                AnixIconButton("xmark", accessibilityLabel: "Закрыть", color: AnixColors.textSecondary) {
                    dismiss()
                }
            }
            .padding(.leading, 20)
            .padding(.trailing, 8)
            .padding(.bottom, 8)

            Rectangle().fill(AnixColors.border).frame(height: 1)

            ScrollView {
                if paginator.items.isEmpty && (paginator.isLoading || !paginator.hasLoaded) {
                    ProgressView().tint(AnixColors.indicatorLabel).frame(maxWidth: .infinity).padding(.top, 48)
                } else if paginator.items.isEmpty, let error = paginator.errorMessage {
                    EmptyStateView.error(error) {
                        Task { await paginator.refresh(client: appState.client) }
                    }
                    .padding(.top, 32)
                } else if paginator.items.isEmpty {
                    EmptyStateView(
                        systemImage: "tray",
                        title: "Нет предложений",
                        message: "Здесь появятся записи, предложенные подписчиками."
                    )
                    .padding(.top, 48)
                } else {
                    LazyVStack(spacing: 10) {
                        ForEach(paginator.items) { suggestion in
                            suggestionCard(suggestion)
                                .onAppear {
                                    Task { await paginator.loadMoreIfNeeded(current: suggestion, client: appState.client) }
                                }
                        }
                        PaginationFooter(isLoading: paginator.isLoadingMore, failed: paginator.loadMoreFailed) {
                            Task { await paginator.loadMore(client: appState.client) }
                        }
                    }
                    .padding(.vertical, 12)
                }
            }
            .refreshable {
                await paginator.refresh(client: appState.client)
            }
            .task(id: PaginatorLoadKey(paginator)) {
                await paginator.loadIfNeeded(client: appState.client)
            }
        }
        .background(AnixColors.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .anixToast($toast)
    }

    private func suggestionCard(_ article: FeedArticle) -> some View {
        let isBusy = busyIds.contains(article.id)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                AvatarView(urlString: article.author?.avatar ?? "", size: 36)
                VStack(alignment: .leading, spacing: 1) {
                    Text(article.author?.login ?? "Подписчик")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(AnixColors.textPrimary)
                    Text(FeedDateFormatter.articleTimestamp(article.creationDate))
                        .font(.system(size: 12))
                        .foregroundStyle(AnixColors.textTertiary)
                }
                Spacer()
            }
            .padding(.horizontal, 16)

            if article.blocks.isEmpty {
                if !article.summaryText.isEmpty {
                    Text(FeedHTML.stripTags(article.summaryText))
                        .font(.system(size: 14.5))
                        .foregroundStyle(AnixColors.textBody)
                        .padding(.horizontal, 16)
                }
            } else {
                ForEach(article.blocks.prefix(4)) { block in
                    FeedBlockRenderer(block: block, isPreview: true) { _ in }
                }
            }

            HStack(spacing: 8) {
                Menu {
                    Button {
                        Task { await publish(article, isSigned: true) }
                    } label: {
                        Label("С подписью автора", systemImage: "signature")
                    }
                    Button {
                        Task { await publish(article, isSigned: false) }
                    } label: {
                        Label("Без подписи", systemImage: "doc.text")
                    }
                } label: {
                    Text(isBusy ? "..." : "Опубликовать")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(AnixColors.watchButtonFg)
                        .frame(maxWidth: .infinity)
                        .frame(height: 38)
                        .background(AnixColors.watchButtonBg, in: Capsule())
                }
                .disabled(isBusy)

                Button {
                    Haptics.tap()
                    Task { await deleteSuggestion(article) }
                } label: {
                    Text("Удалить")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(AnixColors.badgeRed)
                        .padding(.horizontal, 18)
                        .frame(height: 38)
                        .background(AnixColors.badgeRed.opacity(0.14), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(isBusy)
            }
            .padding(.horizontal, 16)
        }
        .padding(.vertical, 14)
        .background(AnixColors.card)
    }

    private func publish(_ article: FeedArticle, isSigned: Bool) async {
        busyIds.insert(article.id)
        defer { busyIds.remove(article.id) }
        do {
            _ = try await appState.client.publishArticleSuggestion(articleId: article.id, isSigned: isSigned)
            paginator.remove(id: article.id)
            toast = "Запись опубликована!"
            Haptics.success()
            onChanged()
        } catch {
            toast = error.localizedDescription
            Haptics.error()
        }
    }

    private func deleteSuggestion(_ article: FeedArticle) async {
        busyIds.insert(article.id)
        defer { busyIds.remove(article.id) }
        do {
            try await appState.client.deleteArticleSuggestion(articleId: article.id)
            paginator.remove(id: article.id)
            toast = "Предложение удалено"
            Haptics.success()
            onChanged()
        } catch {
            toast = error.localizedDescription
            Haptics.error()
        }
    }
}
