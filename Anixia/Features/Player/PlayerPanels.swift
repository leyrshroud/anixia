import SwiftUI
import AVFoundation
import AnixCore

enum PlayerPanel: Equatable {
    case speed
    case quality
    case episodes
}

/// How the video fills the screen. The button goes through the modes in a circle.
enum VideoScaleMode: CaseIterable {
    case fit, fill, stretch

    var gravity: AVLayerVideoGravity {
        switch self {
        case .fit: return .resizeAspect
        case .fill: return .resizeAspectFill
        case .stretch: return .resize
        }
    }

    var title: String {
        switch self {
        case .fit: return "Вписать в экран"
        case .fill: return "Заполнить экран"
        case .stretch: return "Растянуть"
        }
    }

    /// Drawn on the button that switches to this mode.
    var icon: String {
        switch self {
        case .fit: return "arrow.down.right.and.arrow.up.left"
        case .fill: return "arrow.up.left.and.arrow.down.right"
        case .stretch: return "arrow.left.and.right"
        }
    }

    var next: VideoScaleMode {
        let all = Self.allCases
        let index = all.firstIndex(of: self) ?? 0
        return all[(index + 1) % all.count]
    }
}

/// Bottom card with the speed, the quality or the episode list. Drawn inside the player: a system sheet would cover
/// the whole screen in landscape.
struct PlayerPanelView: View {
    @ObservedObject var controller: PlayerController
    let panel: PlayerPanel
    let onClose: () -> Void

    private let palette = PlayerPalette()

    var body: some View {
        VStack(spacing: 0) {
            header
            if panel == .episodes {
                PlayerEpisodeList(controller: controller, onClose: onClose)
            } else {
                ViewThatFits(in: .vertical) {
                    content
                    ScrollView { content }
                }
            }
        }
        .frame(maxWidth: 480)
        .playerGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous), dim: 0.5)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: .black.opacity(0.4), radius: 16, y: 6)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, onClose)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(palette.text)
            Text(value)
                .font(.system(size: 15).monospacedDigit())
                .foregroundStyle(palette.textSecondary)
                .lineLimit(1)
            Spacer()
            Button {
                Haptics.tap()
                onClose()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(palette.text.opacity(0.8))
                    .frame(width: 30, height: 30)
                    .background(palette.card, in: Circle())
                    .frame(width: 46, height: 46)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Закрыть")
        }
        .padding(.leading, 20)
        .padding(.trailing, 8)
        .frame(height: 54)
    }

    private var title: String {
        switch panel {
        case .speed: return "Скорость"
        case .quality: return "Качество"
        case .episodes: return "Серии"
        }
    }

    private var value: String {
        switch panel {
        case .speed: return Self.rateTitle(controller.playbackRate)
        case .quality: return controller.selectedStream?.quality.label ?? ""
        case .episodes: return controller.context.voiceover.name
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch panel {
            case .speed: speed
            case .quality: quality
            case .episodes: EmptyView()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
    }

    // MARK: - Speed

    @ViewBuilder
    private var speed: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
            ForEach(PlayerController.rates, id: \.self) { rate in
                let isSelected = abs(rate - controller.playbackRate) < 0.01
                let isAvailable = controller.isRateAvailable(rate)
                Button {
                    Haptics.selection()
                    controller.setRate(rate)
                } label: {
                    Text(Self.rateTitle(rate))
                        .font(.system(size: 15, weight: .medium).monospacedDigit())
                        .foregroundStyle(isSelected ? palette.accentOnSolid : palette.text)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(
                            isSelected ? palette.accentSolid : palette.card,
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                        )
                }
                .buttonStyle(.plain)
                .disabled(!isAvailable)
                .opacity(isAvailable ? 1 : 0.38)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        if controller.isEnhancementEnabled {
            note("С улучшением доступно до \(Self.rateTitle(PlayerController.maximumEnhancedRate))")
        }
    }

    static func rateTitle(_ rate: Float) -> String {
        String(format: "%g", rate).replacingOccurrences(of: ".", with: ",") + "×"
    }

    // MARK: - Quality

    @ViewBuilder
    private var quality: some View {
        VStack(spacing: 0) {
            ForEach(Array(controller.availableStreams.enumerated()), id: \.element.id) { index, stream in
                let isSelected = stream.id == controller.selectedStream?.id
                PlayerPanelRow(title: stream.quality.label, isSelected: isSelected, showsDivider: index > 0) {
                    controller.selectStream(stream)
                    onClose()
                } trailing: {
                    if isSelected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 15, weight: .semibold))
                    }
                }
            }
        }
        .background(palette.card)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        enhancement
        if !controller.resolverName.isEmpty {
            note("Источник: \(controller.resolverName)")
        }
    }

    private var enhancement: some View {
        let isSupported = controller.enhancementAvailability != .unsupportedDevice
        return Toggle(isOn: Binding(
            get: { controller.isEnhancementEnabled },
            set: { controller.setEnhancement($0) }
        )) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Улучшение")
                    .font(.system(size: 16))
                    .foregroundStyle(palette.text)
                Text(enhancementNote)
                    .font(.system(size: 13))
                    .foregroundStyle(palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .tint(AnixColors.indicatorLabel)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(palette.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .disabled(!isSupported)
        .opacity(isSupported ? 1 : 0.5)
    }

    private var enhancementNote: String {
        switch controller.enhancementAvailability {
        case .available: return controller.isEnhancementEnabled
            ? enhancementStatus
            : "Картинка станет чётче, но заряд будет расходоваться быстрее"
        case .unsupportedDevice: return "Устройство не поддерживает улучшение видео"
        case .qualityTooHigh: return "Работает в качестве до \(EnhancementPlan.maximumSourceHeight)p"
        }
    }

    private var enhancementStatus: String {
        guard let activity = controller.enhancementActivity else { return "Пока не работает: ждёт видео" }
        let source = "\(activity.source.shortSide)p", output = "\(activity.output.shortSide)p"
        let sizes = source == output ? source : "\(source) → \(output)"
        switch activity.tier {
        case .medium: return "Работает: \(sizes)"
        case .small: return "Работает: \(sizes), облегчённый режим"
        case .lite: return "Работает: \(sizes), самый лёгкий режим"
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundStyle(palette.textSecondary)
            .padding(.horizontal, 8)
    }
}

// MARK: - Rows

/// A row of a grouped list: the selected one is slightly brighter.
private struct PlayerPanelRow<Trailing: View>: View {
    static var height: CGFloat { 48 }

    let title: String
    let isSelected: Bool
    let showsDivider: Bool
    let action: () -> Void
    @ViewBuilder let trailing: Trailing

    private let palette = PlayerPalette()

    init(
        title: String,
        isSelected: Bool,
        showsDivider: Bool,
        action: @escaping () -> Void,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.title = title
        self.isSelected = isSelected
        self.showsDivider = showsDivider
        self.action = action
        self.trailing = trailing()
    }

    var body: some View {
        Button {
            Haptics.selection()
            action()
        } label: {
            HStack(spacing: 12) {
                Text(title)
                    .font(.system(size: 16, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)
                Spacer(minLength: 0)
                trailing
            }
            .foregroundStyle(palette.text)
            .padding(.horizontal, 16)
            .frame(height: Self.height)
            .background(isSelected ? palette.cardSelected : .clear)
            .overlay(alignment: .top) {
                if showsDivider {
                    Rectangle()
                        .fill(palette.divider)
                        .frame(height: 0.5)
                        .padding(.leading, 16)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Episodes of the current voiceover, opened at the one that is playing.
private struct PlayerEpisodeList: View {
    @ObservedObject var controller: PlayerController
    let onClose: () -> Void

    private let palette = PlayerPalette()

    var body: some View {
        let episodes = controller.episodes
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(episodes.enumerated()), id: \.element.id) { index, episode in
                        let isCurrent = index == controller.currentEpisodeIndex
                        PlayerPanelRow(title: episode.displayName, isSelected: isCurrent, showsDivider: index > 0) {
                            onClose()
                            guard !isCurrent || controller.errorMessage != nil else { return }
                            Task { await controller.loadEpisode(at: index, resumeAt: 0) }
                        } trailing: {
                            if isCurrent {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 13))
                                    .accessibilityLabel("Сейчас")
                            } else if episode.isWatched {
                                Text("Просмотрено")
                                    .font(.system(size: 13))
                                    .foregroundStyle(palette.textSecondary)
                            }
                        }
                        .id(index)
                    }
                }
                .background(palette.card)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
            .frame(maxHeight: min(CGFloat(episodes.count) * PlayerPanelRow<EmptyView>.height + 16, 420))
            .onAppear {
                proxy.scrollTo(controller.currentEpisodeIndex, anchor: .center)
            }
        }
    }
}
