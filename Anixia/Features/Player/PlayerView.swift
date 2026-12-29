import SwiftUI
import UIKit
import AVKit
import AVFoundation
import AnixCore

/// Full-screen player: blurred-poster loading veil, a flat dimmed HUD, a touch scrubber with the
/// opening and ending marked on it, speed and quality panels, a touch lock and floating skip /
/// auto-next cards. Always dark, regardless of the app theme.
struct PlayerView: View {
    @StateObject private var controller: PlayerController

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var isHUDVisible = true
    @State private var hideTask: Task<Void, Never>?
    @State private var isScrubbing = false
    @State private var scrubTime: Double = 0
    @State private var seekFeedback: SeekFeedback?
    @State private var seekFeedbackTask: Task<Void, Never>?
    @State private var pipTrigger = PiPTrigger()
    @State private var scaleMode = VideoScaleMode.fit
    @State private var panel: PlayerPanel?
    @State private var isLocked = false
    @State private var isLandscape = false

    private let palette = PlayerPalette()

    init(context: PlayerLaunchContext, appState: AppState) {
        _controller = StateObject(wrappedValue: PlayerController(context: context, appState: appState))
    }

    private var skipSeconds: Int {
        max(appState.settings.player.skipForwardSeconds, 1)
    }

    private var displayedTime: Double {
        isScrubbing ? scrubTime : controller.currentTime
    }

    /// Filling and stretching make sense only in landscape: held upright, the phone shows the whole picture.
    private var appliedScale: VideoScaleMode {
        isLandscape || !isPhone ? scaleMode : .fit
    }

    private var isPhone: Bool {
        UIDevice.current.userInterfaceIdiom == .phone
    }

    private var showsControls: Bool {
        isHUDVisible && !isLocked && !controller.isLoading && controller.failure == nil
    }

    /// Keeps the controls inside the picture: a 16:9 video leaves black bars at the sides of a phone
    /// in landscape, and buttons hanging over their edge look broken.
    private func sideInset(in proxy: GeometryProxy) -> CGFloat {
        let margin: CGFloat = 16
        let safeArea = proxy.safeAreaInsets
        let width = proxy.size.width + safeArea.leading + safeArea.trailing
        let height = proxy.size.height + safeArea.top + safeArea.bottom
        guard width > height, appliedScale == .fit else { return margin }
        let bar = max(0, (width - height * controller.videoAspect) / 2)
        let inset = max(margin, bar + margin - min(safeArea.leading, safeArea.trailing))
        // A very narrow video must not squeeze the controls.
        return min(inset, max(margin, (proxy.size.width - 440) / 2))
    }

    var body: some View {
        GeometryReader { proxy in
            let inset = sideInset(in: proxy)
            ZStack {
                Color.black.ignoresSafeArea()

                AVPlayerContainerView(
                    player: controller.player,
                    enhancer: controller.enhancer,
                    videoGravity: appliedScale.gravity,
                    pipTrigger: pipTrigger,
                    onPiPPossibleChange: { possible in controller.isPiPPossible = possible },
                    onPiPActiveChange: { active in controller.isPiPActive = active }
                )
                .ignoresSafeArea()

                gestureLayer

                if let feedback = seekFeedback {
                    seekFeedbackView(feedback, sidePadding: isLandscape ? inset : 24)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }

                if controller.isLoading && controller.failure == nil {
                    loadingVeil(inset: inset)
                        .transition(.opacity)
                } else {
                    if controller.isBuffering && controller.failure == nil {
                        PlayerSpinnerRing(color: palette.accentSolid, track: palette.videoTrack)
                            .allowsHitTesting(false)
                    }

                    if isHUDVisible && panel == nil && controller.failure == nil {
                        Group {
                            if isLocked {
                                lockedOverlay(inset: inset)
                            } else {
                                hud(inset: inset)
                            }
                        }
                        .transition(.opacity)
                    }
                }

                if let failure = controller.failure {
                    errorOverlay(failure, inset: inset)
                }

                bottomArea(inset: inset)
                    .opacity(panel == nil ? 1 : 0)
                    .allowsHitTesting(panel == nil)

                if let panel {
                    panelOverlay(panel)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .anixToast($controller.notice, bottomPadding: 112)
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
        .animation(.easeInOut(duration: 0.25), value: appliedScale)
        .animation(.easeInOut(duration: 0.3), value: controller.isLoading)
        .animation(.easeInOut(duration: 0.2), value: controller.skipPrompt.segment)
        .animation(.easeInOut(duration: 0.2), value: controller.skipPrompt.showsWithoutControls)
        .animation(.spring(response: 0.35, dampingFraction: 0.9), value: panel)
        .animation(.easeInOut(duration: 0.2), value: isLocked)
        .animation(.easeInOut(duration: 0.15), value: isScrubbing)
        .animation(.easeInOut(duration: 0.15), value: seekFeedback != nil)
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
        .onChange(of: controller.failure) { failure in
            if failure != nil {
                isLocked = false
                panel = nil
            }
        }
    }

    // MARK: - Loading veil

    /// Blurred poster + `imageVeil` + `48pt` spinning ring while a stream resolves.
    private func loadingVeil(inset: CGFloat) -> some View {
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
                    backButton
                    Spacer()
                }
                Spacer()
            }
            .padding(.horizontal, inset)
            .padding(.vertical, verticalPadding)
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
        guard !isLocked else {
            showHUD()
            return
        }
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

    /// A small capsule by the edge of the picture: the jumped time and an arrow in its direction.
    private func seekFeedbackView(_ feedback: SeekFeedback, sidePadding: CGFloat) -> some View {
        HStack(spacing: 7) {
            if !feedback.forward { seekArrow("chevron.left") }
            Text(feedback.seconds < 60 ? "\(Int(feedback.seconds)) с" : AnixFormat.time(feedback.seconds))
                .font(.system(size: 15, weight: .semibold).monospacedDigit())
            if feedback.forward { seekArrow("chevron.right") }
        }
        .foregroundStyle(palette.onImage)
        .fixedSize()
        .padding(.horizontal, 14)
        .frame(height: 36)
        .playerGlass(in: Capsule())
        .padding(.horizontal, sidePadding)
        .frame(maxWidth: .infinity, alignment: feedback.forward ? .trailing : .leading)
    }

    private func seekArrow(_ systemName: String) -> some View {
        HStack(spacing: -1) {
            Image(systemName: systemName)
            Image(systemName: systemName)
        }
        .font(.system(size: 12, weight: .semibold))
        .opacity(0.75)
    }

    // MARK: - HUD

    private var verticalPadding: CGFloat {
        isLandscape ? 12 : 4
    }

    private func hud(inset: CGFloat) -> some View {
        ZStack {
            hudDim
            VStack {
                topBar
                Spacer()
            }
            .padding(.horizontal, inset)
            .padding(.vertical, verticalPadding)
            .opacity(isScrubbing ? 0 : 1)

            centerControls
                .opacity(isScrubbing || seekFeedback != nil ? 0 : 1)
        }
    }

    /// Darker at the edges, where the text is, and light in the middle, so the picture stays visible.
    private var hudDim: some View {
        LinearGradient(
            stops: [
                .init(color: .black.opacity(0.7), location: 0),
                .init(color: .black.opacity(0.25), location: 0.3),
                .init(color: .black.opacity(0.25), location: 0.6),
                .init(color: .black.opacity(0.75), location: 1)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            backButton

            VStack(alignment: .leading, spacing: 2) {
                Text(controller.context.release.displayTitle)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(palette.onImage)
                    .lineLimit(1)
                Text(episodeLine)
                    .font(.system(size: 13))
                    .foregroundStyle(palette.onImage.opacity(0.72))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            PlayerControlGroup {
                airPlayButton
                if controller.episodes.count > 1 {
                    hudButton("list.bullet", label: "Список серий") {
                        showPanel(.episodes)
                    }
                }
                hudButton("lock.open", label: "Заблокировать экран") {
                    isLocked = true
                }
            }
        }
    }

    private var backButton: some View {
        PlayerControlGroup {
            hudButton("chevron.left", label: "Закрыть плеер") { close() }
        }
    }

    /// The system picker draws a larger icon that cannot be resized, so it stays invisible and only
    /// takes the touches.
    private var airPlayButton: some View {
        hudIcon("airplayvideo", color: controller.isExternalPlaybackActive ? palette.airPlayActive : palette.onImage)
            .overlay {
                AirPlayRoutePickerView(tintColor: .clear, activeTintColor: .clear)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("AirPlay")
    }

    /// Only the unlock button: everything else ignores touches until it is pressed.
    private func lockedOverlay(inset: CGFloat) -> some View {
        VStack {
            HStack {
                Spacer()
                PlayerControlGroup {
                    hudButton("lock.fill", label: "Разблокировать экран") {
                        isLocked = false
                    }
                }
            }
            Spacer()
        }
        .padding(.horizontal, inset)
        .padding(.vertical, verticalPadding)
    }

    private var centerControls: some View {
        HStack(spacing: isLandscape ? 40 : 28) {
            if controller.episodes.count > 1 {
                roundButton(
                    "backward.end.fill",
                    label: "Предыдущая серия",
                    size: 52,
                    isEnabled: controller.hasPreviousEpisode
                ) {
                    controller.playPrevious()
                }
            }

            roundButton(
                controller.isPlaying ? "pause.fill" : "play.fill",
                label: controller.isPlaying ? "Пауза" : "Воспроизвести",
                size: 72
            ) {
                controller.togglePlayPause()
            }
            .opacity(controller.isBuffering ? 0 : 1)

            if controller.episodes.count > 1 {
                roundButton(
                    "forward.end.fill",
                    label: "Следующая серия",
                    size: 52,
                    isEnabled: controller.hasNextEpisode
                ) {
                    controller.playNext()
                }
            }
        }
    }

    private func roundButton(
        _ systemName: String,
        label: String,
        size: CGFloat,
        isEnabled: Bool = true,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Image(systemName: systemName)
                .font(.system(size: size * 0.4, weight: .medium))
                .foregroundStyle(palette.onImage.opacity(isEnabled ? 1 : 0.35))
                .frame(width: size, height: size)
                .playerGlass(in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityLabel(label)
    }

    // MARK: - Bottom area (next episode card, skip button, timeline)

    /// One column with a common trailing edge. When the controls hide, the skip button slides down
    /// to the place they have left.
    private func bottomArea(inset: CGFloat) -> some View {
        VStack(alignment: .trailing, spacing: 8) {
            Spacer(minLength: 0)
            if let countdown = controller.autoNextCountdown, controller.hasNextEpisode {
                autoNextCard(countdown)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
            if let segment = visibleSkipSegment {
                skipButton(segment.buttonTitle, systemImage: "forward.end.fill") {
                    controller.skipActiveSegment()
                }
                .transition(.opacity)
            }
            if showsControls {
                bottomBar
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.horizontal, inset)
        .padding(.vertical, verticalPadding)
    }

    private func skipButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
            if isHUDVisible { scheduleHide() }
        } label: {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 15, weight: .medium).monospacedDigit())
                Image(systemName: systemImage)
                    .font(.system(size: 13, weight: .medium))
            }
            .foregroundStyle(palette.onImage)
            .padding(.horizontal, 16)
            .frame(height: PlayerControlMetrics.height)
            .playerGlass(in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var bottomBar: some View {
        VStack(spacing: 4) {
            HStack(spacing: 12) {
                timeLabel(displayedTime)
                PlayerScrubber(
                    currentTime: displayedTime,
                    duration: controller.duration,
                    bufferedTime: controller.bufferedTime,
                    segments: controller.skipMarks?.segments.map(\.range) ?? [],
                    trackColor: palette.videoTrack,
                    bufferColor: palette.videoBuffer,
                    segmentColor: palette.warningText,
                    progressColor: palette.accentSolid,
                    thumbColor: palette.accentSolid,
                    isScrubbing: $isScrubbing,
                    onScrub: { time in
                        scrubTime = time
                        controller.storyboard.show(at: time, duration: controller.duration)
                        showHUD(autoHide: false)
                    },
                    onCommit: { time in
                        controller.seekByHand(to: time)
                        scheduleHide()
                    }
                )
                .overlay {
                    if isScrubbing {
                        ScrubPreview(
                            storyboard: controller.storyboard,
                            time: scrubTime,
                            duration: controller.duration
                        )
                    }
                }
                timeLabel(controller.duration)
            }

            buttonRow
                .opacity(isScrubbing ? 0 : 1)
        }
    }

    /// The jump over an unmarked opening stands in the row; on a narrow screen it moves above the seek bar.
    @ViewBuilder
    private var buttonRow: some View {
        if let seconds = controller.rewindJump {
            ViewThatFits(in: .horizontal) {
                bottomButtons(jump: seconds)
                bottomButtons(jump: nil)
                    .overlay(alignment: .topTrailing) {
                        rewindButton(seconds)
                            .offset(y: -(PlayerControlMetrics.height + PlayerControlMetrics.scrubber + 12))
                    }
            }
        } else {
            bottomButtons(jump: nil)
        }
    }

    private func rewindButton(_ seconds: Int) -> some View {
        PlayerControlGroup {
            Button {
                Haptics.tap()
                controller.seekBy(TimeInterval(seconds))
                scheduleHide()
            } label: {
                HStack(spacing: 6) {
                    Text(AnixFormat.time(Double(seconds)))
                        .font(.system(size: 15, weight: .medium).monospacedDigit())
                    Image(systemName: "forward.fill")
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(palette.onImage)
                .fixedSize()
                .padding(.horizontal, 11)
                .frame(height: PlayerControlMetrics.height)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Перемотать вперёд на \(seconds) с")
        }
    }

    private func bottomButtons(jump: Int?) -> some View {
        HStack(spacing: 0) {
            PlayerControlGroup {
                textButton(
                    PlayerPanelView.rateTitle(controller.playbackRate),
                    label: "Скорость воспроизведения"
                ) {
                    showPanel(.speed)
                }
                if let quality = controller.selectedStream?.quality {
                    textButton(
                        quality.label,
                        systemImage: controller.isEnhancementEnabled ? "wand.and.stars" : nil,
                        label: "Качество"
                    ) {
                        showPanel(.quality)
                    }
                }
            }

            Spacer(minLength: 8)

            if let jump {
                rewindButton(jump)
                    .padding(.trailing, 8)
            }

            PlayerControlGroup {
                hudButton(
                    "rectangle.landscape.rotate",
                    label: isLandscape ? "Портретная ориентация" : "Горизонтальная ориентация"
                ) {
                    rotate(toLandscape: !isLandscape)
                }
                if controller.isPiPPossible {
                    hudButton(controller.isPiPActive ? "pip.exit" : "pip.enter", label: "Картинка в картинке") {
                        pipTrigger.toggle()
                    }
                }
                hudButton(nextScale.icon, label: "Масштаб: \(appliedScale.title)") {
                    changeScale()
                }
            }
        }
    }

    /// Held upright, the button brings back the mode used last instead of going further.
    private var nextScale: VideoScaleMode {
        appliedScale == scaleMode ? scaleMode.next : scaleMode
    }

    private func changeScale() {
        scaleMode = nextScale
        controller.notice = scaleMode.title
        if isPhone, !isLandscape {
            rotate(toLandscape: true)
        }
    }

    private func timeLabel(_ time: Double) -> some View {
        Text(AnixFormat.time(time))
            .font(.system(size: 13, weight: .medium).monospacedDigit())
            .foregroundStyle(palette.onImage)
            .fixedSize()
    }

    private func textButton(
        _ title: String,
        systemImage: String? = nil,
        label: String,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            HStack(spacing: 5) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 13, weight: .medium))
                }
                Text(title)
                    .font(.system(size: 15, weight: .medium).monospacedDigit())
                    .lineLimit(1)
            }
            .foregroundStyle(palette.onImage)
            .padding(.horizontal, 12)
            .frame(minWidth: 48)
            .frame(height: PlayerControlMetrics.height)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(title)
    }

    // MARK: - Panels

    private func showPanel(_ newPanel: PlayerPanel) {
        panel = newPanel
        showHUD(autoHide: false)
    }

    private func closePanel() {
        panel = nil
        scheduleHide()
    }

    private func panelOverlay(_ panel: PlayerPanel) -> some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.001)
                .ignoresSafeArea()
                .onTapGesture { closePanel() }
                .accessibilityHidden(true)
            PlayerPanelView(controller: controller, panel: panel, onClose: closePanel)
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
        }
    }

    // MARK: - Buttons

    private func hudIcon(_ systemName: String, color: Color? = nil) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(color ?? palette.onImage)
            .frame(width: 46, height: PlayerControlMetrics.height)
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

    private var visibleSkipSegment: SkipSegment? {
        guard !isLocked, !isScrubbing, isHUDVisible || controller.skipPrompt.showsWithoutControls else { return nil }
        return controller.skipPrompt.segment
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
                        .background(Capsule().fill(palette.card))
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
        .playerGlass(in: RoundedRectangle(cornerRadius: 20, style: .continuous), dim: 0.5)
        .shadow(color: .black.opacity(0.4), radius: 16, y: 6)
    }

    // MARK: - Error

    private func errorButton(_ title: String, isPrimary: Bool, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(isPrimary ? palette.accentOnSolid : palette.onImage)
                .padding(.horizontal, 24)
                .frame(height: 48)
                .background(isPrimary ? palette.accentSolid : palette.coverButton, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func errorOverlay(_ failure: PlaybackFailure, inset: CGFloat) -> some View {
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
                Text(failure.title)
                    .font(.system(size: 22))
                    .foregroundStyle(palette.onImage)
                    .multilineTextAlignment(.center)
                Text(failure.hint)
                    .font(.system(size: 14))
                    .foregroundStyle(palette.onImage.opacity(0.72))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)

                HStack(spacing: 12) {
                    errorButton("Закрыть", isPrimary: false) {
                        close()
                    }
                    errorButton("Повторить", isPrimary: true) {
                        controller.retry()
                    }
                }
                .padding(.top, 8)

                if controller.episodes.count > 1 {
                    Button("Выбрать другую серию") {
                        showPanel(.episodes)
                    }
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(palette.onImage)
                }
            }
            .padding(.horizontal, 24)

            VStack {
                HStack {
                    backButton
                    Spacer()
                }
                Spacer()
            }
            .padding(.horizontal, inset)
            .padding(.vertical, verticalPadding)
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
            guard controller.isPlaying, !isScrubbing, panel == nil, controller.failure == nil else { return }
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

// MARK: - Control style

/// Buttons sharing one translucent capsule: equal cells make icons of different shape look even.
private struct PlayerControlGroup<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 0) { content }
            .padding(.horizontal, 2)
            .playerGlass(in: Capsule())
    }
}

private enum PlayerControlMetrics {
    static let height: CGFloat = 44
    static let scrubber: CGFloat = 40
}

// MARK: - Seek feedback model

private struct SeekFeedback: Equatable {
    let forward: Bool
    let seconds: Double
}

/// The picture under the finger and its time. Without pictures only the time is shown.
private struct ScrubPreview: View {
    @ObservedObject var storyboard: StoryboardPreview
    let time: Double
    let duration: Double

    private let size = CGSize(width: 176, height: 99)
    /// The time labels beside the bar leave this much room for the picture.
    private let overhang: CGFloat = 40
    private let lineHeight: CGFloat = 20

    var body: some View {
        GeometryReader { proxy in
            let fraction = duration > 0 ? min(max(time / duration, 0), 1) : 0
            let finger = proxy.size.width * CGFloat(fraction)
            let width = storyboard.isAvailable ? size.width : 64
            let reach = max(width / 2 - overhang, 0)
            let center = min(max(finger, reach), max(proxy.size.width - reach, reach))
            let height = storyboard.isAvailable ? size.height + 6 + lineHeight : lineHeight

            VStack(spacing: 6) {
                if storyboard.isAvailable {
                    picture
                }
                Text(AnixFormat.time(time))
                    .font(.system(size: 15, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.6), radius: 3)
                    .fixedSize()
                    .frame(height: lineHeight)
            }
            .frame(width: width, height: height)
            .offset(x: center - width / 2, y: -height)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var picture: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return ZStack {
            Color.black.opacity(0.6)
            if let image = storyboard.image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(shape)
        .overlay(shape.stroke(.white.opacity(0.85), lineWidth: 1))
        .shadow(color: .black.opacity(0.45), radius: 10, y: 4)
    }
}

// MARK: - Spinner

/// `48pt` ring spinning over a faint track.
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

/// `40pt`-tall touch scrubber: buffered range, played part and a thumb that grows while dragging.
private struct PlayerScrubber: View {
    let currentTime: Double
    let duration: Double
    let bufferedTime: Double
    let segments: [SkipRange]
    let trackColor: Color
    let bufferColor: Color
    let segmentColor: Color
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
                ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
                    let start = fraction(segment.start), end = fraction(segment.end)
                    Capsule()
                        .fill(segmentColor)
                        .frame(width: max(width * (end - start), 3), height: barHeight)
                        .offset(x: width * start)
                }
                .opacity(duration > 0 ? 1 : 0)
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
