import SwiftUI
import PhotosUI
import UIKit
import AnixCore

// MARK: - Image Compression Helper

enum ChannelImageHelper {
    static func compressToJPEG(_ data: Data, maxDimension: CGFloat = 1920, quality: CGFloat = 0.85) -> (UIImage, Data)? {
        guard let image = UIImage(data: data) else { return nil }
        let resized = resizeIfNeeded(image, maxDimension: maxDimension)
        guard let jpeg = resized.jpegData(compressionQuality: quality) else { return nil }
        return (resized, jpeg)
    }

    private static func resizeIfNeeded(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let size = image.size
        let longest = max(size.width, size.height)
        guard longest > maxDimension, longest > 0 else { return image }
        let scale = maxDimension / longest
        let target = CGSize(width: floor(size.width * scale), height: floor(size.height * scale))
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: target, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }
}

// MARK: - Channel Create / Edit Sheet

struct ChannelEditorSheet: View {
    enum Mode {
        case create
        case edit(FeedChannel)

        var existingChannel: FeedChannel? {
            if case .edit(let ch) = self { return ch }
            return nil
        }

        var isCreate: Bool {
            if case .create = self { return true }
            return false
        }
    }

    let mode: Mode
    let onSaved: (FeedChannel) -> Void
    var onDeleted: ((Int) -> Void)? = nil

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var topSafeInset: CGFloat = 0
    @State private var title: String
    @State private var description: String
    @State private var isCommentingEnabled: Bool
    @State private var isArticleSuggestionEnabled: Bool

    @State private var existingAvatarURL: String
    @State private var existingCoverURL: String
    @State private var avatarPickerItem: PhotosPickerItem?
    @State private var coverPickerItem: PhotosPickerItem?
    @State private var selectedAvatarImage: UIImage?
    @State private var selectedCoverImage: UIImage?
    @State private var avatarJPEGData: Data?
    @State private var coverJPEGData: Data?
    @State private var isDeletingCover = false

    @State private var isSubmitting = false
    @State private var errorMessage: String?
    @State private var toast: String?

    @State private var showRulesSheet = false
    @State private var showAdminsSheet = false
    @State private var showBlocksSheet = false
    @State private var showDeleteConfirmStep1 = false
    @State private var showDeleteConfirmStep2 = false

    private static let rulesURL = URL(string: "https://anixart-app.com/rules/")!

    init(
        mode: Mode,
        onSaved: @escaping (FeedChannel) -> Void,
        onDeleted: ((Int) -> Void)? = nil
    ) {
        self.mode = mode
        self.onSaved = onSaved
        self.onDeleted = onDeleted

        let ch = mode.existingChannel
        _title = State(initialValue: ch?.title ?? "")
        _description = State(initialValue: ch?.description ?? "")
        _isCommentingEnabled = State(initialValue: ch?.isCommentingEnabled ?? true)
        _isArticleSuggestionEnabled = State(initialValue: ch?.isArticleSuggestionEnabled ?? false)
        _existingAvatarURL = State(initialValue: ch?.avatar ?? "")
        _existingCoverURL = State(initialValue: ch?.cover ?? "")
    }

    private var canEditAppearance: Bool {
        if mode.isCreate { return true }
        return mode.existingChannel?.isChannelCreator ?? false
    }

    private var canDeleteChannel: Bool {
        guard let ch = mode.existingChannel else { return false }
        return ch.isChannelCreator
    }

    private var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedDescription: String {
        description.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isTitleValid: Bool {
        trimmedTitle.count >= 5 && trimmedTitle.count <= 60
    }

    private var isDescriptionValid: Bool {
        trimmedDescription.count <= 1000
    }

    private var canSubmit: Bool {
        isTitleValid && isDescriptionValid && !isSubmitting
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            AnixColors.background.ignoresSafeArea()

            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        heroHeader

                        VStack(alignment: .leading, spacing: 14) {
                            if !canEditAppearance {
                                Text("Обложку и аватар меняет только создатель канала")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(AnixColors.textTertiary)
                            }

                            if let errorMessage {
                                HStack(alignment: .top, spacing: 10) {
                                    Image(systemName: "exclamationmark.circle.fill")
                                        .font(.system(size: 16))
                                        .foregroundStyle(AnixColors.voteNegative)
                                    Text(errorMessage)
                                        .font(.system(size: 13.5))
                                        .foregroundStyle(AnixColors.textPrimary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .padding(12)
                                .background(
                                    AnixColors.voteNegative.opacity(0.14),
                                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                                )
                            }

                            titleField
                            descriptionField
                            permissionsSection

                            if mode.isCreate {
                                rulesNotice
                            } else if let ch = mode.existingChannel {
                                membersSection(channel: ch)
                                if canDeleteChannel {
                                    deleteSection
                                }
                            }
                        }
                        .padding(.horizontal, AnixLayout.horizontalPadding)
                        .padding(.top, 10)
                        .padding(.bottom, 100)
                    }
                }
                .ignoresSafeArea(edges: .top)
                .scrollDismissesKeyboard(.interactively)
            }

            submitFooter
        }
        .overlay(alignment: .top) { topBar }
        .background(
            // Read on a view that respects the safe area: inside `.ignoresSafeArea()` the
            // reported inset is 0, which is what pushed the buttons under the clock.
            GeometryReader { proxy in
                Color.clear
                    .onAppear { topSafeInset = proxy.safeAreaInsets.top }
                    .onChange(of: proxy.safeAreaInsets.top) { topSafeInset = $0 }
            }
        )
        .preferredColorScheme(.dark)
        .onChange(of: avatarPickerItem) { item in
            guard let item else { return }
            Task { await handlePickedAvatar(item) }
        }
        .onChange(of: coverPickerItem) { item in
            guard let item else { return }
            Task { await handlePickedCover(item) }
        }
        .sheet(isPresented: $showRulesSheet) {
            CommentRulesSheet(url: Self.rulesURL, title: "Правила сообщества")
        }
        .sheet(isPresented: $showAdminsSheet) {
            if let ch = mode.existingChannel {
                ChannelAdminsSheet(channelId: ch.id, isCreator: ch.isChannelCreator)
                    .environmentObject(appState)
                    .presentationDetents([.large])
                    .presentationDragIndicator(.hidden)
            }
        }
        .sheet(isPresented: $showBlocksSheet) {
            if let ch = mode.existingChannel {
                ChannelBlocksSheet(channelId: ch.id)
                    .environmentObject(appState)
                    .presentationDetents([.large])
                    .presentationDragIndicator(.hidden)
            }
        }
        .alert("Удалить канал?", isPresented: $showDeleteConfirmStep1) {
            Button("Отмена", role: .cancel) {}
            Button("Продолжить", role: .destructive) {
                showDeleteConfirmStep2 = true
            }
        } message: {
            Text("Канал и все его записи станут недоступны для всех пользователей. Вы уверены, что хотите удалить канал?")
        }
        .alert("Вы уверены?", isPresented: $showDeleteConfirmStep2) {
            Button("Отмена", role: .cancel) {}
            Button("Удалить навсегда", role: .destructive) {
                Task { await performDelete() }
            }
        } message: {
            Text("Канал «\(mode.existingChannel?.title ?? trimmedTitle)» будет удалён вместе со всеми записями. Отменить удаление будет невозможно.")
        }
        .interactiveDismissDisabled(isSubmitting)
        .anixToast($toast)
    }

    // MARK: - Top bar

    /// The close button, pinned in the screen's safe area so it never slides under the
    /// status bar / Dynamic Island.
    private var topBar: some View {
        HStack(spacing: 8) {
            Button {
                Haptics.tap()
                dismiss()
            } label: {
                FloatingSquircleIcon(systemName: mode.isCreate ? "arrow.left" : "xmark")
            }
            .buttonStyle(.plain)
            .disabled(isSubmitting)
            .accessibilityLabel("Закрыть")

            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
    }

    // MARK: - Cover controls

    /// Cover buttons live on the cover and scroll away with it; only «закрыть» stays pinned.
    @ViewBuilder
    private var coverControls: some View {
        if canEditAppearance {
            HStack(spacing: 8) {
                if !mode.isCreate && (!existingCoverURL.isEmpty || selectedCoverImage != nil) {
                    Button {
                        Haptics.tap()
                        Task { await removeCover() }
                    } label: {
                        Image(systemName: isDeletingCover ? "hourglass" : "trash")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(AnixColors.textPrimary)
                            .frame(width: 38, height: 38)
                            .background(Color.black.opacity(0.58), in: Circle())
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .disabled(isDeletingCover || isSubmitting)
                    .accessibilityLabel("Удалить обложку")
                }

                PhotosPicker(selection: $coverPickerItem, matching: .images) {
                    HStack(spacing: 6) {
                        Image(systemName: "camera.fill")
                            .font(.system(size: 13))
                        Text(hasCover ? "Сменить обложку" : "Установить обложку")
                            .font(.system(size: 13.5, weight: .semibold))
                    }
                    .foregroundStyle(AnixColors.textPrimary)
                    .padding(.horizontal, 14)
                    .frame(height: 38)
                    .background(Color.black.opacity(0.58), in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(isSubmitting)
            }
        }
    }

    // MARK: - Hero Cover & Avatar

    private var heroHeader: some View {
        ZStack(alignment: .bottomLeading) {
            VStack(spacing: 0) {
                ZStack {
                    if let selectedCoverImage {
                        Image(uiImage: selectedCoverImage)
                            .resizable()
                            .scaledToFill()
                    } else if !existingCoverURL.isEmpty {
                        AsyncPosterImage(
                            urlString: existingCoverURL,
                            contentMode: .fill,
                            showsPlaceholderIcon: false
                        )
                    } else {
                        LinearGradient(
                            colors: [Color(hex: "#27252B"), Color(hex: "#19191B")],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 176 + topSafeInset)
                .clipped()
                .overlay(alignment: .topTrailing) {
                    coverControls
                        .padding(.top, topSafeInset + 8)
                        .padding(.trailing, 14)
                }
                .overlay(
                    LinearGradient(
                        colors: [Color.black.opacity(0.45), .clear, Color.black.opacity(0.35)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

                // Rounded sheet surface meeting the bottom edge of the cover
                RoundedCornerSurface()
                    .frame(height: 46)
                    .offset(y: -22)
                    .padding(.bottom, -22)
            }

            // Overlapping avatar picker
            ZStack(alignment: .bottomTrailing) {
                Group {
                    if let selectedAvatarImage {
                        Image(uiImage: selectedAvatarImage)
                            .resizable()
                            .scaledToFill()
                    } else if !existingAvatarURL.isEmpty {
                        AsyncPosterImage(
                            urlString: existingAvatarURL,
                            contentMode: .fill,
                            showsPlaceholderIcon: false
                        )
                    } else {
                        ZStack {
                            Color(hex: "#2B2B2D")
                            Image(systemName: "antenna.radiowaves.left.and.right")
                                .font(.system(size: 32, weight: .medium))
                                .foregroundStyle(Color(hex: "#59595D"))
                        }
                    }
                }
                .frame(width: 82, height: 82)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(AnixColors.background, lineWidth: 4))

                if canEditAppearance {
                    PhotosPicker(selection: $avatarPickerItem, matching: .images) {
                        Image(systemName: "camera.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 28, height: 28)
                            .background(AnixColors.badgeRed, in: Circle())
                            .overlay(Circle().strokeBorder(AnixColors.background, lineWidth: 2))
                    }
                    .buttonStyle(.plain)
                    .disabled(isSubmitting)
                    .accessibilityLabel(existingAvatarURL.isEmpty ? "Добавить аватар" : "Сменить аватар")
                    .offset(x: 2, y: -2)
                }
            }
            .padding(.leading, AnixLayout.horizontalPadding)
            .padding(.bottom, 6)
        }
    }

    private var hasCover: Bool {
        selectedCoverImage != nil || !existingCoverURL.isEmpty
    }

    // MARK: - Form Fields

    private var titleField: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField(
                "",
                text: $title,
                prompt: Text("Название канала").foregroundColor(AnixColors.textTertiary)
            )
            .font(.system(size: 16))
            .foregroundStyle(AnixColors.textPrimary)
            .padding(.horizontal, 16)
            .frame(height: 54)
            .background(AnixColors.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        !title.isEmpty && !isTitleValid ? AnixColors.voteNegative.opacity(0.7) : AnixColors.border,
                        lineWidth: 1
                    )
            )

            HStack {
                Text("От 5 до 60 символов")
                    .foregroundStyle(!title.isEmpty && !isTitleValid ? AnixColors.voteNegative : AnixColors.textTertiary)
                Spacer()
                Text("\(title.count)/60")
                    .foregroundStyle(title.count > 60 ? AnixColors.voteNegative : AnixColors.textTertiary)
                    .monospacedDigit()
            }
            .font(.system(size: 12))
            .padding(.horizontal, 4)
        }
    }

    private var descriptionField: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField(
                "",
                text: $description,
                prompt: Text("Описание").foregroundColor(AnixColors.textTertiary),
                axis: .vertical
            )
            .font(.system(size: 15.5))
            .foregroundStyle(AnixColors.textPrimary)
            .lineLimit(4...8)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(AnixColors.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        !isDescriptionValid ? AnixColors.voteNegative.opacity(0.7) : AnixColors.border,
                        lineWidth: 1
                    )
            )

            HStack {
                if !isDescriptionValid {
                    Text("Не больше 1000 символов")
                        .foregroundStyle(AnixColors.voteNegative)
                }
                Spacer()
                Text("\(description.count)/1000")
                    .foregroundStyle(!isDescriptionValid ? AnixColors.voteNegative : AnixColors.textTertiary)
                    .monospacedDigit()
            }
            .font(.system(size: 12))
            .padding(.horizontal, 4)
        }
    }

    private var permissionsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Разрешения")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(AnixColors.textSecondaryLight)
                .padding(.horizontal, 4)
                .padding(.top, 6)

            VStack(spacing: 0) {
                toggleRow(
                    title: "Комментарии",
                    subtitle: "Подписчики могут комментировать записи",
                    isOn: $isCommentingEnabled
                )
                Rectangle()
                    .fill(AnixColors.border)
                    .frame(height: 1)
                    .padding(.leading, 16)
                toggleRow(
                    title: "Предложение записей",
                    subtitle: "Подписчики могут предлагать записи",
                    isOn: $isArticleSuggestionEnabled
                )
            }
            .background(AnixColors.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(AnixColors.border, lineWidth: 1))
        }
    }

    private func toggleRow(title: String, subtitle: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 15.5, weight: .medium))
                    .foregroundStyle(AnixColors.textPrimary)
                Text(subtitle)
                    .font(.system(size: 12.5))
                    .foregroundStyle(AnixColors.textSecondary)
            }
        }
        .tint(AnixColors.indicatorLabel)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var rulesNotice: some View {
        Button {
            Haptics.tap()
            showRulesSheet = true
        } label: {
            Text(rulesAttributedText)
                .font(.system(size: 13))
                .multilineTextAlignment(.leading)
                .padding(.horizontal, 4)
                .padding(.top, 4)
        }
        .buttonStyle(.plain)
    }

    private var rulesAttributedText: AttributedString {
        var prefix = AttributedString("Создавая канал, Вы подтверждаете, что ознакомлены с ")
        prefix.foregroundColor = AnixColors.textSecondary
        var link = AttributedString("правилами")
        link.foregroundColor = AnixColors.textPrimary
        link.underlineStyle = .single
        var suffix = AttributedString(" »")
        suffix.foregroundColor = AnixColors.textSecondary
        return prefix + link + suffix
    }

    private func membersSection(channel: FeedChannel) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Участники")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(AnixColors.textSecondaryLight)
                .padding(.horizontal, 4)
                .padding(.top, 6)

            VStack(spacing: 0) {
                Button {
                    Haptics.tap()
                    showAdminsSheet = true
                } label: {
                    navRow(title: "Администраторы", subtitle: "Кто может вести канал", tint: AnixColors.textPrimary)
                }
                .buttonStyle(.plain)

                Rectangle()
                    .fill(AnixColors.border)
                    .frame(height: 1)
                    .padding(.leading, 16)

                Button {
                    Haptics.tap()
                    showBlocksSheet = true
                } label: {
                    navRow(title: "Блоклист", subtitle: "Заблокированные в канале", tint: AnixColors.textPrimary)
                }
                .buttonStyle(.plain)
            }
            .background(AnixColors.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(AnixColors.border, lineWidth: 1))
        }
    }

    private var deleteSection: some View {
        Button {
            Haptics.tap()
            showDeleteConfirmStep1 = true
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Удалить канал")
                        .font(.system(size: 15.5, weight: .medium))
                        .foregroundStyle(AnixColors.badgeRed)
                    Text("Вместе со всеми записями, навсегда")
                        .font(.system(size: 12.5))
                        .foregroundStyle(AnixColors.textSecondary)
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(AnixColors.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(AnixColors.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .padding(.top, 6)
    }

    private func navRow(title: String, subtitle: String, tint: Color) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 15.5, weight: .medium))
                    .foregroundStyle(tint)
                Text(subtitle)
                    .font(.system(size: 12.5))
                    .foregroundStyle(AnixColors.textSecondary)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(AnixColors.textTertiary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }

    private var submitFooter: some View {
        VStack(spacing: 0) {
            LinearGradient(
                colors: [AnixColors.background.opacity(0), AnixColors.background],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 18)

            Button {
                Haptics.tap()
                Task { await submit() }
            } label: {
                HStack(spacing: 8) {
                    if isSubmitting {
                        ProgressView()
                            .tint(canSubmit ? AnixColors.watchButtonFg : AnixColors.textSecondary)
                    }
                    Text(mode.isCreate ? "Создать канал" : "Сохранить")
                        .font(.system(size: 15.5, weight: .semibold))
                }
                .foregroundStyle(canSubmit ? AnixColors.watchButtonFg : AnixColors.textTertiary)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(
                    canSubmit ? AnixColors.watchButtonBg : AnixColors.surface,
                    in: Capsule()
                )
            }
            .buttonStyle(.plain)
            .disabled(!canSubmit)
            .padding(.horizontal, AnixLayout.horizontalPadding)
            .padding(.bottom, 16)
            .background(AnixColors.background)
        }
    }

    // MARK: - Actions

    private func handlePickedAvatar(_ item: PhotosPickerItem) async {
        guard let raw = try? await item.loadTransferable(type: Data.self),
              let (img, jpeg) = ChannelImageHelper.compressToJPEG(raw, maxDimension: 1024, quality: 0.85) else {
            toast = "Выбран неверный аватар канала"
            return
        }
        selectedAvatarImage = img
        avatarJPEGData = jpeg
    }

    private func handlePickedCover(_ item: PhotosPickerItem) async {
        guard let raw = try? await item.loadTransferable(type: Data.self),
              let (img, jpeg) = ChannelImageHelper.compressToJPEG(raw, maxDimension: 1920, quality: 0.85) else {
            toast = "Выбрана неверная обложка канала"
            return
        }
        selectedCoverImage = img
        coverJPEGData = jpeg
    }

    private func removeCover() async {
        guard let existing = mode.existingChannel else {
            selectedCoverImage = nil
            coverJPEGData = nil
            return
        }
        if selectedCoverImage != nil && existingCoverURL.isEmpty {
            selectedCoverImage = nil
            coverJPEGData = nil
            return
        }
        isDeletingCover = true
        defer { isDeletingCover = false }
        do {
            _ = try await appState.client.deleteChannelCover(channelId: existing.id)
            selectedCoverImage = nil
            coverJPEGData = nil
            existingCoverURL = ""
            toast = "Обложка удалена"
            Haptics.success()
        } catch {
            toast = error.localizedDescription
            Haptics.error()
        }
    }

    private func submit() async {
        guard canSubmit else { return }
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }

        let req = ChannelCreateEditRequest(
            title: trimmedTitle,
            description: trimmedDescription,
            isCommentingEnabled: isCommentingEnabled,
            isArticleSuggestionEnabled: isArticleSuggestionEnabled
        )

        do {
            let savedChannel: FeedChannel
            switch mode {
            case .create:
                let res = try await appState.client.createChannel(req)
                guard let created = res.channel, created.id > 0 else {
                    errorMessage = "Не удалось создать канал"
                    return
                }
                savedChannel = created
            case .edit(let existing):
                let res = try await appState.client.editChannel(id: existing.id, req)
                savedChannel = res.channel ?? existing
            }

            if canEditAppearance {
                if let avatarJPEGData {
                    _ = try? await appState.client.uploadChannelAvatar(channelId: savedChannel.id, imageData: avatarJPEGData)
                }
                if let coverJPEGData {
                    _ = try? await appState.client.uploadChannelCover(channelId: savedChannel.id, imageData: coverJPEGData)
                }
            }

            let fresh = (try? await appState.client.channel(id: savedChannel.id))?.channel ?? savedChannel
            Haptics.success()
            onSaved(fresh)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
            Haptics.error()
        }
    }

    private func performDelete() async {
        guard let existing = mode.existingChannel else { return }
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }
        do {
            try await appState.client.deleteChannel(id: existing.id)
            Haptics.success()
            onDeleted?(existing.id)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
            Haptics.error()
        }
    }
}

private struct RoundedCornerSurface: View {
    var body: some View {
        CornerRadiiRectangle(topLeading: 22, topTrailing: 22)
            .fill(AnixColors.background)
    }
}

// MARK: - Channel Admins Sheet

struct ChannelAdminsSheet: View {
    let channelId: Int
    let isCreator: Bool

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @StateObject private var paginator: Paginator<ChannelMember>
    @State private var showUserSearch = false
    @State private var pendingRemoval: ChannelMember?
    @State private var busyIds: Set<Int> = []
    @State private var toast: String?

    init(channelId: Int, isCreator: Bool) {
        self.channelId = channelId
        self.isCreator = isCreator
        _paginator = StateObject(wrappedValue: Paginator<ChannelMember> { client, page in
            try await client.channelPermissions(channelId: channelId, page: page, permission: 1)
        })
    }

    var body: some View {
        VStack(spacing: 0) {
            AnixSheetGrip()
            HStack {
                Text("Администраторы")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(AnixColors.textPrimary)
                Spacer()
                if isCreator {
                    Button {
                        Haptics.tap()
                        showUserSearch = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "plus")
                                .font(.system(size: 12, weight: .bold))
                            Text("Добавить")
                                .font(.system(size: 13.5, weight: .semibold))
                        }
                        .foregroundStyle(AnixColors.indicatorLabel)
                        .padding(.horizontal, 12)
                        .frame(height: 32)
                        .background(AnixColors.indicator.opacity(0.6), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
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
                        systemImage: "person.badge.shield.checkmark",
                        title: "Нет администраторов",
                        message: "Добавьте подписчиков канала, чтобы они могли публиковать записи и помогать с модерацией."
                    )
                    .padding(.top, 48)
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(paginator.items) { member in
                            adminRow(member)
                                .onAppear {
                                    Task { await paginator.loadMoreIfNeeded(current: member, client: appState.client) }
                                }
                        }
                        PaginationFooter(isLoading: paginator.isLoadingMore, failed: paginator.loadMoreFailed) {
                            Task { await paginator.loadMore(client: appState.client) }
                        }
                    }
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
        .sheet(isPresented: $showUserSearch) {
            ProfileSearchSheet { profileId in
                showUserSearch = false
                Task { await addAdmin(profileId: profileId) }
            }
            .environmentObject(appState)
            .presentationDetents([.large])
            .presentationDragIndicator(.hidden)
        }
        .alert("Убрать администратора?", isPresented: Binding(
            get: { pendingRemoval != nil },
            set: { if !$0 { pendingRemoval = nil } }
        )) {
            Button("Отмена", role: .cancel) { pendingRemoval = nil }
            Button("Убрать", role: .destructive) {
                if let member = pendingRemoval {
                    pendingRemoval = nil
                    Task { await removeAdmin(member) }
                }
            }
        } message: {
            Text("\(pendingRemoval?.login ?? "Пользователь") больше не сможет управлять каналом.")
        }
        .anixToast($toast)
    }

    private func adminRow(_ member: ChannelMember) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                AvatarView(urlString: member.avatar, size: 46)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(member.login.isEmpty ? "Пользователь" : member.login)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(AnixColors.textPrimary)
                            .lineLimit(1)
                        ProfileMarks(
                            isVerified: member.isVerified,
                            isSponsor: member.isSponsor,
                            badgeImage: member.badgeImage,
                            badgeName: member.badgeName
                        )
                    }
                    Text(member.permission >= 2 ? "Создатель" : "Администратор")
                        .font(.system(size: 12.5))
                        .foregroundStyle(AnixColors.textSecondary)
                }
                Spacer()
                if isCreator && member.permission < 2 {
                    Button {
                        Haptics.tap()
                        pendingRemoval = member
                    } label: {
                        Text(busyIds.contains(member.id) ? "..." : "Убрать")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(AnixColors.badgeRed)
                            .padding(.horizontal, 12)
                            .frame(height: 32)
                            .background(AnixColors.badgeRed.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(busyIds.contains(member.id))
                }
            }
            .padding(.horizontal, AnixLayout.horizontalPadding)
            .padding(.vertical, 10)

            Rectangle().fill(AnixColors.border).frame(height: 1).padding(.leading, 74)
        }
    }

    private func addAdmin(profileId: Int) async {
        do {
            try await appState.client.manageChannelPermission(
                channelId: channelId,
                targetProfileId: profileId,
                permission: 1
            )
            toast = "Администратор назначен"
            Haptics.success()
            await paginator.refresh(client: appState.client)
        } catch {
            toast = error.localizedDescription
            Haptics.error()
        }
    }

    private func removeAdmin(_ member: ChannelMember) async {
        busyIds.insert(member.id)
        defer { busyIds.remove(member.id) }
        do {
            try await appState.client.manageChannelPermission(
                channelId: channelId,
                targetProfileId: member.id,
                permission: 0
            )
            paginator.remove(id: member.id)
            toast = "Права сняты"
            Haptics.success()
        } catch {
            toast = error.localizedDescription
            Haptics.error()
        }
    }
}

// MARK: - Channel Blocklist Sheet

struct ChannelBlocksSheet: View {
    let channelId: Int

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @StateObject private var paginator: Paginator<ChannelMember>
    @State private var showUserSearch = false
    @State private var blockTargetId: Int?
    @State private var busyIds: Set<Int> = []
    @State private var toast: String?

    init(channelId: Int) {
        self.channelId = channelId
        _paginator = StateObject(wrappedValue: Paginator<ChannelMember> { client, page in
            try await client.channelBlocks(channelId: channelId, page: page)
        })
    }

    var body: some View {
        VStack(spacing: 0) {
            AnixSheetGrip()
            HStack {
                Text("Блоклист канала")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(AnixColors.textPrimary)
                Spacer()
                Button {
                    Haptics.tap()
                    showUserSearch = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                            .font(.system(size: 12, weight: .bold))
                        Text("Заблокировать")
                            .font(.system(size: 13.5, weight: .semibold))
                    }
                    .foregroundStyle(AnixColors.badgeRed)
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                    .background(AnixColors.badgeRed.opacity(0.14), in: Capsule())
                }
                .buttonStyle(.plain)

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
                        systemImage: "hand.raised",
                        title: "Блоклист пуст",
                        message: "Заблокированные пользователи не смогут комментировать и предлагать записи в канале."
                    )
                    .padding(.top, 48)
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(paginator.items) { member in
                            blockedRow(member)
                                .onAppear {
                                    Task { await paginator.loadMoreIfNeeded(current: member, client: appState.client) }
                                }
                        }
                        PaginationFooter(isLoading: paginator.isLoadingMore, failed: paginator.loadMoreFailed) {
                            Task { await paginator.loadMore(client: appState.client) }
                        }
                    }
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
        .sheet(isPresented: $showUserSearch) {
            ProfileSearchSheet { profileId in
                showUserSearch = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                    blockTargetId = profileId
                }
            }
            .environmentObject(appState)
            .presentationDetents([.large])
            .presentationDragIndicator(.hidden)
        }
        .sheet(isPresented: Binding(
            get: { blockTargetId != nil },
            set: { if !$0 { blockTargetId = nil } }
        )) {
            if let targetId = blockTargetId {
                ChannelBlockUserSheet(channelId: channelId, targetProfileId: targetId) {
                    blockTargetId = nil
                    toast = "Блокировка применена"
                    Task { await paginator.refresh(client: appState.client) }
                }
                .environmentObject(appState)
                .presentationDetents([.medium])
                .presentationDragIndicator(.hidden)
            }
        }
        .anixToast($toast)
    }

    private func blockedRow(_ member: ChannelMember) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                AvatarView(urlString: member.avatar, size: 46)
                VStack(alignment: .leading, spacing: 2) {
                    Text(member.login.isEmpty ? "Пользователь" : member.login)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(AnixColors.textPrimary)
                        .lineLimit(1)
                    if let reason = member.blockReason, !reason.isEmpty {
                        Text(reason)
                            .font(.system(size: 12.5))
                            .foregroundStyle(AnixColors.textSecondary)
                            .lineLimit(2)
                    }
                    Text(expiryLabel(for: member))
                        .font(.system(size: 12))
                        .foregroundStyle(AnixColors.textTertiary)
                }
                Spacer()
                Button {
                    Haptics.tap()
                    Task { await unblock(member) }
                } label: {
                    Text(busyIds.contains(member.id) ? "..." : "Снять")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(AnixColors.indicatorLabel)
                        .padding(.horizontal, 12)
                        .frame(height: 32)
                        .background(AnixColors.surface, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(busyIds.contains(member.id))
            }
            .padding(.horizontal, AnixLayout.horizontalPadding)
            .padding(.vertical, 10)

            Rectangle().fill(AnixColors.border).frame(height: 1).padding(.leading, 74)
        }
    }

    private func expiryLabel(for member: ChannelMember) -> String {
        if member.isPermBlocked { return "Блокировка навсегда" }
        guard let expire = member.blockExpireDate, expire > 0 else { return "Временная блокировка" }
        let date = Date(timeIntervalSince1970: TimeInterval(expire))
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "ru_RU")
        fmt.dateFormat = "d MMM yyyy"
        return "До \(fmt.string(from: date))"
    }

    private func unblock(_ member: ChannelMember) async {
        busyIds.insert(member.id)
        defer { busyIds.remove(member.id) }
        do {
            try await appState.client.manageChannelBlock(
                channelId: channelId,
                request: ChannelBlockManageRequest(
                    targetProfileId: member.id,
                    isBlocked: false
                )
            )
            paginator.remove(id: member.id)
            toast = "Пользователь разблокирован"
            Haptics.success()
        } catch {
            toast = error.localizedDescription
            Haptics.error()
        }
    }
}

private struct ChannelBlockUserSheet: View {
    let channelId: Int
    let targetProfileId: Int
    let onBlocked: () -> Void

    enum DurationOption: String, CaseIterable, Identifiable {
        case day = "1 день"
        case week = "7 дней"
        case month = "30 дней"

        var id: String { rawValue }

        var seconds: Int {
            switch self {
            case .day: return 86_400
            case .week: return 7 * 86_400
            case .month: return 30 * 86_400
            }
        }
    }

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var reason = ""
    @State private var showReason = true
    @State private var isPermanent = true
    @State private var duration: DurationOption = .week
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            AnixSheetGrip()
            HStack {
                Text("Блокировка пользователя")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(AnixColors.textPrimary)
                Spacer()
                AnixIconButton("xmark", accessibilityLabel: "Закрыть", color: AnixColors.textSecondary) {
                    dismiss()
                }
            }
            .padding(.leading, 20)
            .padding(.trailing, 8)
            .padding(.bottom, 10)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let errorMessage {
                        Text(errorMessage)
                            .font(.system(size: 13))
                            .foregroundStyle(AnixColors.badgeRed)
                    }

                    TextField(
                        "",
                        text: $reason,
                        prompt: Text("Причина (необязательно)").foregroundColor(AnixColors.textTertiary)
                    )
                    .font(.system(size: 15))
                    .foregroundStyle(AnixColors.textPrimary)
                    .padding(.horizontal, 14)
                    .frame(height: 48)
                    .background(AnixColors.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(AnixColors.border, lineWidth: 1))

                    VStack(spacing: 0) {
                        Toggle("Показывать причину пользователю", isOn: $showReason)
                            .font(.system(size: 14.5))
                            .tint(AnixColors.indicatorLabel)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)

                        Rectangle().fill(AnixColors.border).frame(height: 1)

                        Toggle("Блокировка навсегда", isOn: $isPermanent)
                            .font(.system(size: 14.5))
                            .tint(AnixColors.indicatorLabel)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                    }
                    .background(AnixColors.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                    if !isPermanent {
                        Picker("Срок", selection: $duration) {
                            ForEach(DurationOption.allCases) { opt in
                                Text(opt.rawValue).tag(opt)
                            }
                        }
                        .pickerStyle(.segmented)
                    }

                    Button {
                        Haptics.tap()
                        Task { await submitBlock() }
                    } label: {
                        HStack {
                            if isSubmitting { ProgressView().tint(.white) }
                            Text("Заблокировать")
                                .font(.system(size: 15, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(AnixColors.badgeRed, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(isSubmitting)
                }
                .padding(.horizontal, AnixLayout.horizontalPadding)
                .padding(.top, 4)
                .padding(.bottom, 24)
            }
        }
        .background(AnixColors.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }

    private func submitBlock() async {
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }
        let trimmed = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        let expireDate: Int? = isPermanent ? nil : Int(Date().timeIntervalSince1970) + duration.seconds
        let req = ChannelBlockManageRequest(
            targetProfileId: targetProfileId,
            isBlocked: true,
            reason: trimmed.isEmpty ? nil : trimmed,
            expireDate: expireDate,
            isReasonShowingEnabled: showReason && !trimmed.isEmpty,
            isPermBlocked: isPermanent
        )
        do {
            try await appState.client.manageChannelBlock(channelId: channelId, request: req)
            Haptics.success()
            onBlocked()
        } catch {
            errorMessage = error.localizedDescription
            Haptics.error()
        }
    }
}
