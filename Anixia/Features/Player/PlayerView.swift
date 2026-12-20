import SwiftUI
import UIKit
import AVKit
import AVFoundation
import AnixCore

/// Full-screen player in the original mobile style: blurred-poster loading veil, a flat
/// `--player-dim` HUD, a `40pt` touch scrubber, a text speed button and floating skip /
/// auto-next cards. Always dark, regardless of the app theme.
struct PlayerView: View {
    @StateObject private var controller: PlayerController

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var isHUDVisible = true
    @State private var hideTask: Task<Void, Never>?
    @State private var isScrubbing = false
    @State private var scrubTime: Double = 0
    @State private var showEpisodes = false
    @State private var seekFeedback: SeekFeedback?
    @State private var seekFeedbackTask: Task<Void, Never>?
    @State private var pipTrigger = PiPTrigger()
    @State private var isFillMode = false
    @State private var isLandscape = false

    private let palette = PlayerPalette()
    private static let rates: [Float] = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0]

    init(context: PlayerLaunchContext, appState: AppState) {
        _controller = StateObject(wrappedValue: PlayerController(context: context, appState: appState))
    }

    private var skipSeconds: Int {
        max(appState.settings.player.skipForwardSeconds, 1)
    }

    private var displayedTime: Double {
        isScrubbing ? scrubTime : controller.currentTime
    }

    private var horizontalPadding: CGFloat {
        isLandscape ? 24 : 8
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.black.ignoresSafeArea()

                AVPlayerContainerView(
                    player: controller.player,
                    videoGravity: isFillMode ? .resizeAspectFill : .resizeAspect,
                    pipTrigger: pipTrigger,
                    onPiPPossibleChange: { possible in controller.isPiPPossible = possible },
                    onPiPActiveChange: { active in controller.isPiPActive = active }
                )
                .ignoresSafeArea()

                gestureLayer

                if let feedback = seekFeedback {
                    seekFeedbackView(feedback, width: proxy.size.width)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }

                if controller.isLoading && controller.errorMessage == nil {
                    loadingVeil
                        .transition(.opacity)
                } else {
                    if controller.isBuffering && controller.errorMessage == nil {
                        PlayerSpinnerRing(color: palette.accentSolid, track: palette.videoTrack)
                            .allowsHitTesting(false)
                    }

                    if isHUDVisible && controller.errorMessage == nil {
                        hud
                            .transition(.opacity)
                    }
                }

                if let error = controller.errorMessage {
                    errorOverlay(error)
                }

                floatingOverlays
            }
            .onAppear {
                isLandscape = proxy.size.width > proxy.size.height
            }
            .onChange(of: proxy.size) { newSize in
                isLandscape = newSize.width > newSize.height
            }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(!isHUDVisible)
        .persistentSystemOverlays(isHUDVisible ? .automatic : .hidden)
        .animation(.easeInOut(duration: 0.25), value: isHUDVisible)
        .animation(.easeInOut(duration: 0.3), value: controller.isLoading)
        .animation(.easeInOut(duration: 0.2), value: controller.activeSkipPrompt)
        .animation(.easeInOut(duration: 0.2), value: controller.autoNextCountdown)
        .onAppear {
            controller.start()
            scheduleHide()
            if appState.settings.player.startInLandscape {
                rotate(toLandscape: true)
            }
        }
        .onDisappear {
            hideTask?.cancel()
            seekFeedbackTask?.cancel()
            controller.cleanup()
            rotate(toLandscape: false)
        }
        .onChange(of: controller.isPlaying) { playing in
            if playing {
                scheduleHide()
            } else {
                showHUD(autoHide: false)
            }
        }
        .onChange(of: controller.currentEpisodeIndex) { _ in
            showHUD()
        }
        .sheet(isPresented: $showEpisodes) {
            PlayerEpisodesDrawer(controller: controller) {
                showEpisodes = false
            }
            .preferredColorScheme(.dark)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.hidden)
        }
    }

    // MARK: - Loading veil

    /// Blurred poster + `imageVeil` + `48pt` spinning accent ring while a stream resolves.
    private var loadingVeil: some View {
        ZStack {
            AsyncPosterImage(urlString: controller.context.release.image, showsPlaceholderIcon: false)
                .blur(radius: 32)
                .scaleEffect(1.2)
                .ignoresSafeArea()
                .clipped()
            palette.imageVeil.ignoresSafeArea()

            VStack(spacing: 16) {
                PlayerSpinnerRing(color: palette.accentSolid, track: palette.videoTrack)
                    .padding(.bottom, 8)
                Text(controller.context.release.displayTitle)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(palette.onImage)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                Text(episodeLine)
                    .font(.system(size: 16))
                    .foregroundStyle(palette.onImage.opacity(0.8))
                    .lineLimit(1)
                Text("Загружаем серию…")
                    .font(.system(size: 14))
                    .foregroundStyle(palette.onImage.opacity(0.64))
            }
            .padding(.horizontal, 32)

            VStack {
                HStack {
                    hudButton("arrow.left", label: "Закрыть плеер") { close() }
                    Spacer()
                }
                Spacer()
            }
            .padding(.horizontal, horizontalPadding)
            .padding(.top, 4)
        }
    }

    private var episodeLine: String {
        [controller.currentEpisode.displayName, controller.context.voiceover.name]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    // MARK: - Gestures

    private var gestureLayer: some View {
        HStack(spacing: 0) {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { doubleTapSeek(forward: false) }
                .onTapGesture { toggleHUD() }
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { doubleTapSeek(forward: true) }
                .onTapGesture { toggleHUD() }
        }
        .ignoresSafeArea()
    }

    private func doubleTapSeek(forward: Bool) {
        let delta = Double(skipSeconds) * (forward ? 1 : -1)
        controller.seekBy(delta)
        Haptics.tap()

        var accumulated = Double(skipSeconds)
        if let current = seekFeedback, current.forward == forward {
            accumulated = current.seconds + Double(skipSeconds)
        }
        withAnimation(.easeOut(duration: 0.15)) {
            seekFeedback = SeekFeedback(forward: forward, seconds: accumulated)
        }
        seekFeedbackTask?.cancel()
        seekFeedbackTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.25)) {
                seekFeedback = nil
            }
        }
        if isHUDVisible { scheduleHide() }
    }

    private func seekFeedbackView(_ feedback: SeekFeedback, width: CGFloat) -> some View {
        HStack {
            if feedback.forward { Spacer() }
            VStack(spacing: 6) {
                Image(systemName: feedback.forward ? "goforward" : "gobackward")
                    .font(.system(size: 28, weight: .medium))
                Text("\(feedback.forward ? "+" : "−")\(Int(feedback.seconds)) с")
                    .font(.system(size: 14, weight: .medium).monospacedDigit())
            }
            .foregroundStyle(palette.onImage)
            .frame(width: width * 0.32, height: 140)
            .background(Capsule().fill(palette.imageVeil))
            .padding(.horizontal, 24)
            if !feedback.forward { Spacer() }
        }
    }

    // MARK: - HUD

    private var hud: some View {
        ZStack {
            palette.playerDim
                .ignoresSafeArea()
                .allowsHitTesting(false)

            VStack(spacing: 0) {
                topBar
                Spacer()
                bottomBar
            }
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, 4)

            centerControls
        }
    }

    private var topBar: some View {
        HStack(spacing: 4) {
            hudButton("arrow.left", label: "Закрыть плеер") { close() }

            VStack(alignment: .leading, spacing: 2) {
                Text(controller.context.release.displayTitle)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(palette.onImage)
                    .lineLimit(1)
                Text(episodeSubtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(palette.onImage.opacity(0.72))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if controller.isPiPPossible {
                hudButton(controller.isPiPActive ? "pip.exit" : "pip.enter", label: "Картинка в картинке") {
                    pipTrigger.toggle()
                }
            }

            AirPlayRoutePickerView(
                tintColor: UIColor(palette.onImage),
                activeTintColor: UIColor(palette.accentSolid)
            )
            .frame(width: 48, height: 48)
            .accessibilityLabel("AirPlay")

            if controller.episodes.count > 1 {
                hudButton("list.bullet", label: "Список серий") {
                    showEpisodes = true
                    showHUD(autoHide: false)
                }
            }

            settingsMenu
        }
        .frame(height: 56)
    }

    private var episodeSubtitle: String {
        let parts = [
            controller.currentEpisode.displayName,
            controller.context.voiceover.name,
            controller.selectedStream?.quality.label ?? ""
        ]
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var settingsMenu: some View {
        Menu {
            if !controller.availableStreams.isEmpty {
                Section("Качество") {
                    ForEach(controller.availableStreams) { stream in
                        Button {
                            controller.selectStream(stream)
                        } label: {
                            if stream.id == controller.selectedStream?.id {
                                Label(stream.quality.label, systemImage: "checkmark")
                            } else {
                                Text(stream.quality.label)
                            }
                        }
                    }
                }
            }

            Section {
                Button {
                    withAnimation(.easeInOut(duration: 0.25)) { isFillMode.toggle() }
                } label: {
                    Label(
                        isFillMode ? "Вписать в экран" : "Заполнить экран",
                        systemImage: isFillMode ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right"
                    )
                }
                Button {
                    rotate(toLandscape: !isLandscape)
                } label: {
                    Label(isLandscape ? "Портретная ориентация" : "Горизонтальная ориентация", systemImage: "rotate.right")
                }
            }

            if !controller.resolverName.isEmpty {
                Section {
                    Button {} label: {
                        Label("Источник: \(controller.resolverName)", systemImage: "server.rack")
                    }
                    .disabled(true)
                }
            }
        } label: {
            hudIcon("gearshape")
        }
        .accessibilityLabel("Настройки воспроизведения")
    }

    private var centerControls: some View {
        HStack(spacing: isLandscape ? 72 : 48) {
            Button {
                Haptics.tap()
                controller.seekBy(-Double(skipSeconds))
                scheduleHide()
            } label: {
                Image(systemName: "gobackward.\(validSkipSymbolSeconds)")
                    .font(.system(size: 28, weight: .regular))
                    .frame(width: 56, height: 56)
                    .contentShape(Circle())
            }
            .accessibilityLabel("Назад на \(skipSeconds) секунд")

            Button {
                Haptics.tap()
                controller.togglePlayPause()
            } label: {
                Image(systemName: controller.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 32, weight: .regular))
                    .frame(width: 72, height: 72)
                    .background(Circle().fill(palette.coverButton))
            }
            .accessibilityLabel(controller.isPlaying ? "Пауза" : "Воспроизвести")
            .opacity(controller.isBuffering ? 0 : 1)

            Button {
                Haptics.tap()
                controller.seekBy(Double(skipSeconds))
                scheduleHide()
            } label: {
                Image(systemName: "goforward.\(validSkipSymbolSeconds)")
                    .font(.system(size: 28, weight: .regular))
                    .frame(width: 56, height: 56)
                    .contentShape(Circle())
            }
            .accessibilityLabel("Вперёд на \(skipSeconds) секунд")
        }
        .buttonStyle(.plain)
        .foregroundStyle(palette.onImage)
    }

    /// SF Symbols only exist for specific skip intervals.
    private var validSkipSymbolSeconds: Int {
        let supported = [5, 10, 15, 30, 45, 60, 75, 90]
        return supported.min { abs($0 - skipSeconds) < abs($1 - skipSeconds) } ?? 10
    }

    private var bottomBar: some View {
        VStack(spacing: 0) {
            PlayerScrubber(
                currentTime: displayedTime,
                duration: controller.duration,
                bufferedTime: controller.bufferedTime,
                trackColor: palette.videoTrack,
                bufferColor: palette.videoBuffer,
                progressColor: palette.accentSolid,
                thumbColor: palette.accentSolid,
                isScrubbing: $isScrubbing,
                onScrub: { time in
                    scrubTime = time
                    showHUD(autoHide: false)
                },
                onCommit: { time in
                    controller.seek(to: time)
                    scheduleHide()
                }
            )
            .padding(.horizontal, 8)

            HStack(spacing: 4) {
                Group {
                    if controller.duration > 0 {
                        Text("\(AnixFormat.time(displayedTime)) / \(AnixFormat.time(controller.duration))")
                    } else {
                        Text(AnixFormat.time(displayedTime))
                    }
                }
                .font(.system(size: 12, weight: .medium).monospacedDigit())
                .foregroundStyle(palette.onImage)
                .padding(.leading, 8)

                Spacer(minLength: 8)

                if openingSkipSeconds > 0 {
                    openingSkipButton
                }

                speedMenu

                if controller.episodes.count > 1 {
                    hudButton("backward.end.fill", label: "Предыдущая серия") {
                        controller.playPrevious()
                    }
                    .disabled(!controller.hasPreviousEpisode)
                    .opacity(controller.hasPreviousEpisode ? 1 : 0.38)

                    hudButton("forward.end.fill", label: "Следующая серия") {
                        controller.playNext()
                    }
                    .disabled(!controller.hasNextEpisode)
                    .opacity(controller.hasNextEpisode ? 1 : 0.38)
                }
            }
            .frame(height: 48)
        }
        .padding(.bottom, 4)
    }

    private var openingSkipSeconds: Int {
        max(appState.settings.player.openingSkipSeconds, 0)
    }

    /// «Перемотка опенинга»: jumps forward by the time set in Settings → Воспроизведение.
    private var openingSkipButton: some View {
        Button {
            Haptics.tap()
            controller.seekBy(TimeInterval(openingSkipSeconds))
            scheduleHide()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "forward.fill")
                    .font(.system(size: 11, weight: .semibold))
                Text(AnixFormat.time(Double(openingSkipSeconds)))
                    .font(.system(size: 14, weight: .medium).monospacedDigit())
            }
            .foregroundStyle(palette.onImage)
            .padding(.horizontal, 12)
            .frame(minHeight: 32)
            .background(Capsule().fill(palette.coverButton))
            .frame(height: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Перемотать опенинг на \(openingSkipSeconds) секунд")
    }

    /// Text speed button: «1×», «1,25×»…
    private var speedMenu: some View {
        Menu {
            Picker("Скорость", selection: Binding(
                get: { Self.rates.min { abs($0 - controller.playbackRate) < abs($1 - controller.playbackRate) } ?? 1 },
                set: { controller.setRate($0) }
            )) {
                ForEach(Self.rates, id: \.self) { rate in
                    Text(rate == 1 ? "Обычная (1×)" : Self.rateTitle(rate)).tag(rate)
                }
            }
        } label: {
            Text(Self.rateTitle(controller.playbackRate))
                .font(.system(size: 14, weight: .medium).monospacedDigit())
                .foregroundStyle(palette.onImage)
                .padding(.horizontal, 12)
                .frame(minWidth: 48, minHeight: 32)
                .background(Capsule().fill(palette.coverButton))
                .frame(height: 48)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Скорость воспроизведения")
    }

    static func rateTitle(_ rate: Float) -> String {
        String(format: "%g", rate).replacingOccurrences(of: ".", with: ",") + "×"
    }

    private func hudIcon(_ systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 20, weight: .regular))
            .foregroundStyle(palette.onImage)
            .frame(width: 48, height: 48)
            .contentShape(Rectangle())
    }

    private func hudButton(_ systemName: String, label: String, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
            if isHUDVisible { scheduleHide() }
        } label: {
            hudIcon(systemName)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    // MARK: - Floating overlays (skip pill, auto-next card)

    private var floatingOverlays: some View {
        VStack {
            Spacer()
            HStack {
                Spacer()
                VStack(alignment: .trailing, spacing: 12) {
                    if let countdown = controller.autoNextCountdown, controller.hasNextEpisode {
                        autoNextCard(countdown)
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                    if let prompt = controller.activeSkipPrompt {
                        Button {
                            Haptics.tap()
                            controller.skipActiveSegment()
                        } label: {
                            HStack(spacing: 8) {
                                Text(prompt.title)
                                Image(systemName: "forward.end.fill")
                                    .font(.system(size: 13))
                            }
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(palette.onImage)
                            .padding(.horizontal, 20)
                            .frame(height: 40)
                            .background(Capsule().fill(palette.imageVeil))
                            .overlay(Capsule().strokeBorder(palette.onImage.opacity(0.48), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                }
            }
            .padding(.horizontal, isLandscape ? 32 : 16)
            .padding(.bottom, isHUDVisible ? 112 : 24)
        }
    }

    private func autoNextCard(_ countdown: Int) -> some View {
        let nextIndex = controller.currentEpisodeIndex + 1
        let next = controller.episodes.indices.contains(nextIndex) ? controller.episodes[nextIndex].displayName : ""
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .stroke(palette.videoTrack, lineWidth: 3)
                    Circle()
                        .trim(from: 0, to: CGFloat(countdown) / 5)
                        .stroke(palette.accentSolid, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 1), value: countdown)
                    Text("\(countdown)")
                        .font(.system(size: 14, weight: .medium).monospacedDigit())
                        .foregroundStyle(palette.text)
                }
                .frame(width: 36, height: 36)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Следующая серия через \(countdown) с")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.textSecondary)
                    Text(next)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(palette.text)
                        .lineLimit(1)
                }
            }

            HStack(spacing: 8) {
                Button {
                    controller.cancelAutoNext()
                } label: {
                    Text("Отмена")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(palette.text)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(Capsule().fill(palette.surfaceRaised))
                }
                .buttonStyle(.plain)

                Button {
                    Haptics.tap()
                    controller.cancelAutoNext()
                    controller.playNext()
                } label: {
                    Text("Смотреть")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(palette.accentOnSolid)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(Capsule().fill(palette.accentSolid))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .frame(width: 300)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(palette.surface)
        )
        .shadow(color: .black.opacity(0.4), radius: 16, y: 6)
    }

    // MARK: - Error

    private func errorOverlay(_ message: String) -> some View {
        ZStack {
            AsyncPosterImage(urlString: controller.context.release.image, showsPlaceholderIcon: false)
                .blur(radius: 32)
                .scaleEffect(1.2)
                .ignoresSafeArea()
                .clipped()
            palette.imageVeil.ignoresSafeArea()

            VStack(spacing: 16) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 30))
                    .foregroundStyle(palette.warningText)
                    .frame(width: 72, height: 72)
                    .background(Circle().fill(palette.coverButton))
                Text("Не удалось воспроизвести серию")
                    .font(.system(size: 22))
                    .foregroundStyle(palette.onImage)
                    .multilineTextAlignment(.center)
                Text(message)
                    .font(.system(size: 14))
                    .foregroundStyle(palette.onImage.opacity(0.72))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)

                HStack(spacing: 12) {
                    AnixFilledButton("Закрыть", kind: .neutral, height: 48, fullWidth: false) {
                        close()
                    }
                    AnixFilledButton("Повторить", systemImage: "arrow.clockwise", height: 48, fullWidth: false) {
                        let index = controller.currentEpisodeIndex
                        let time = controller.currentTime
                        Task { await controller.loadEpisode(at: index, resumeAt: time) }
                    }
                }
                .padding(.top, 8)

                if controller.episodes.count > 1 {
                    Button("Выбрать другую серию") {
                        showEpisodes = true
                    }
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(palette.accentText)
                }
            }
            .padding(.horizontal, 24)

            VStack {
                HStack {
                    hudButton("arrow.left", label: "Закрыть плеер") { close() }
                    Spacer()
                }
                Spacer()
            }
            .padding(.horizontal, horizontalPadding)
            .padding(.top, 4)
        }
    }

    // MARK: - HUD visibility

    private func toggleHUD() {
        if isHUDVisible {
            hideTask?.cancel()
            isHUDVisible = false
        } else {
            showHUD()
        }
    }

    private func showHUD(autoHide: Bool = true) {
        isHUDVisible = true
        if autoHide {
            scheduleHide()
        } else {
            hideTask?.cancel()
        }
    }

    private func scheduleHide() {
        hideTask?.cancel()
        hideTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            guard !Task.isCancelled else { return }
            guard controller.isPlaying, !isScrubbing, !showEpisodes, controller.errorMessage == nil else { return }
            isHUDVisible = false
        }
    }

    // MARK: - Close & orientation

    private func close() {
        controller.saveProgress(force: true)
        rotate(toLandscape: false)
        dismiss()
    }

    private func rotate(toLandscape landscape: Bool) {
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }) else { return }
        if !landscape && !scene.interfaceOrientation.isLandscape { return }
        let mask: UIInterfaceOrientationMask = landscape ? .landscapeRight : .portrait
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
    }
}

// MARK: - Seek feedback model

private struct SeekFeedback: Equatable {
    let forward: Bool
    let seconds: Double
}

// MARK: - Spinner

/// `48pt` accent ring spinning over a faint track.
private struct PlayerSpinnerRing: View {
    let color: Color
    let track: Color
    @State private var isRotating = false

    var body: some View {
        ZStack {
            Circle()
                .stroke(track, lineWidth: 4)
            Circle()
                .trim(from: 0, to: 0.28)
                .stroke(color, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(isRotating ? 360 : 0))
        }
        .frame(width: 48, height: 48)
        .onAppear {
            withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: false)) {
                isRotating = true
            }
        }
        .accessibilityLabel("Загрузка")
    }
}

// MARK: - Scrubber

/// `40pt`-tall touch scrubber: buffered range, accent progress and a thumb that grows while dragging.
private struct PlayerScrubber: View {
    let currentTime: Double
    let duration: Double
    let bufferedTime: Double
    let trackColor: Color
    let bufferColor: Color
    let progressColor: Color
    let thumbColor: Color
    @Binding var isScrubbing: Bool
    let onScrub: (Double) -> Void
    let onCommit: (Double) -> Void

    private func fraction(_ value: Double) -> CGFloat {
        guard duration > 0, value.isFinite else { return 0 }
        return CGFloat(min(max(value / duration, 0), 1))
    }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let barHeight: CGFloat = isScrubbing ? 8 : 4
            let thumb: CGFloat = isScrubbing ? 20 : 14
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(trackColor)
                    .frame(height: barHeight)
                Capsule()
                    .fill(bufferColor)
                    .frame(width: width * fraction(bufferedTime), height: barHeight)
                Capsule()
                    .fill(progressColor)
                    .frame(width: width * fraction(currentTime), height: barHeight)
                Circle()
                    .fill(thumbColor)
                    .frame(width: thumb, height: thumb)
                    .offset(x: width * fraction(currentTime) - thumb / 2)
            }
            .frame(height: 40)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard duration > 0, width > 0 else { return }
                        if !isScrubbing {
                            isScrubbing = true
                            Haptics.selection()
                        }
                        let ratio = min(max(value.location.x / width, 0), 1)
                        onScrub(Double(ratio) * duration)
                    }
                    .onEnded { value in
                        guard duration > 0, width > 0 else {
                            isScrubbing = false
                            return
                        }
                        let ratio = min(max(value.location.x / width, 0), 1)
                        onCommit(Double(ratio) * duration)
                        isScrubbing = false
                    }
            )
            .animation(.easeOut(duration: 0.15), value: isScrubbing)
        }
        .frame(height: 40)
        .accessibilityElement()
        .accessibilityLabel("Позиция воспроизведения")
        .accessibilityValue("\(AnixFormat.time(currentTime)) из \(AnixFormat.time(duration))")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onCommit(min(currentTime + 10, duration))
            case .decrement: onCommit(max(currentTime - 10, 0))
            @unknown default: break
            }
        }
    }
}

// MARK: - Episodes drawer

/// Bottom drawer with the episode list — M3 sheet, connected rows, current episode highlighted.
private struct PlayerEpisodesDrawer: View {
    @ObservedObject var controller: PlayerController
    let onClose: () -> Void

    private let palette = PlayerPalette()

    var body: some View {
        VStack(spacing: 0) {
            AnixSheetGrip()

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Серии")
                        .font(.system(size: 22))
                        .foregroundStyle(palette.text)
                    Text(controller.context.voiceover.name)
                        .font(.system(size: 12))
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(1)
                }
                Spacer()
                AnixIconButton("xmark", accessibilityLabel: "Закрыть", action: onClose)
            }
            .padding(.leading, 24)
            .padding(.trailing, 8)
            .frame(height: 56)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        let episodes = controller.episodes
                        ForEach(Array(episodes.enumerated()), id: \.element.id) { index, episode in
                            row(episode, index: index, count: episodes.count)
                                .id(index)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
                .onAppear {
                    proxy.scrollTo(controller.currentEpisodeIndex, anchor: .center)
                }
            }
        }
        .background(palette.surface.ignoresSafeArea())
    }

    private func row(_ episode: Episode, index: Int, count: Int) -> some View {
        let isCurrent = index == controller.currentEpisodeIndex
        return Button {
            Haptics.tap()
            onClose()
            Task { await controller.loadEpisode(at: index, resumeAt: 0) }
        } label: {
            HStack(spacing: 16) {
                Text("\(episode.position)")
                    .font(.system(size: 16, weight: .medium).monospacedDigit())
                    .foregroundStyle(isCurrent ? palette.accentOnSurface : palette.textSecondary)
                    .frame(minWidth: 28, alignment: .leading)
                Text(episode.displayName)
                    .font(.system(size: 16))
                    .foregroundStyle(isCurrent ? palette.accentOnSurface : palette.text)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if isCurrent {
                    Text("Сейчас")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.accentOnSurface)
                } else if episode.isWatched {
                    Text("Просмотрено")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.successText)
                }
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
            .background(
                isCurrent ? palette.accentSurface : palette.surfaceRaised,
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
        }
        .buttonStyle(.plain)
    }
}
