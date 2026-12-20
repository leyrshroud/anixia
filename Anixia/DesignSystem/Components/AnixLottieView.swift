import SwiftUI
import UIKit
import Lottie

/// Lottie animation from the app bundle (the original Anixart stickers) or from a URL
/// (animated profile badges, `.json` or `.lottie`). Loops by default; honours
/// «Экономия ресурсов» and Reduce Motion by holding the first frame instead of playing.
struct AnixLottieView: UIViewRepresentable {
    enum Source: Equatable {
        /// File name in the bundle, without `.json`.
        case bundled(String)
        /// Remote Lottie JSON or dotLottie file.
        case remote(URL)
    }

    let source: Source
    var loops = true
    /// Called on the main thread when a remote animation can't be loaded or decoded.
    var onFailure: (() -> Void)?

    @AppStorage(AppPreferenceKeys.economyMode) private var economyMode = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(name: String, loops: Bool = true) {
        self.source = .bundled(name)
        self.loops = loops
    }

    init(url: URL, loops: Bool = true, onFailure: (() -> Void)? = nil) {
        self.source = .remote(url)
        self.loops = loops
        self.onFailure = onFailure
    }

    private var shouldPlay: Bool { !economyMode && !reduceMotion }

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = .clear
        container.clipsToBounds = false

        let animationView = LottieAnimationView(animation: nil)
        animationView.contentMode = .scaleAspectFit
        animationView.backgroundBehavior = .pauseAndRestore
        animationView.translatesAutoresizingMaskIntoConstraints = false
        // SwiftUI decides the size; the animation fills whatever frame it gets.
        for axis in [NSLayoutConstraint.Axis.horizontal, .vertical] {
            animationView.setContentCompressionResistancePriority(.defaultLow, for: axis)
            animationView.setContentHuggingPriority(.defaultLow, for: axis)
        }
        container.addSubview(animationView)
        NSLayoutConstraint.activate([
            animationView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            animationView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            animationView.topAnchor.constraint(equalTo: container.topAnchor),
            animationView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])

        context.coordinator.animationView = animationView
        load(into: context.coordinator)
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onFailure = onFailure
        if coordinator.loadedSource != source {
            load(into: coordinator)
        } else {
            applyPlayback(coordinator)
        }
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
        coordinator.loadTask?.cancel()
        coordinator.animationView?.stop()
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    // MARK: - Loading

    private func load(into coordinator: Coordinator) {
        guard let animationView = coordinator.animationView else { return }
        coordinator.loadTask?.cancel()
        coordinator.loadedSource = source
        coordinator.onFailure = onFailure
        animationView.loopMode = loops ? .loop : .playOnce

        switch source {
        case .bundled(let name):
            animationView.animation = LottieAnimation.named(name, bundle: .main)
            applyPlayback(coordinator)

        case .remote(let url):
            animationView.animation = nil
            let isDotLottie = url.pathExtension.lowercased() == "lottie"
            let playback = { [self] in applyPlayback(coordinator) }
            coordinator.loadTask = Task { @MainActor in
                var loaded = false
                if isDotLottie {
                    if let file = try? await DotLottieFile.loadedFrom(url: url), !Task.isCancelled {
                        animationView.loadAnimation(from: file)
                        loaded = animationView.animation != nil
                    }
                } else if let animation = await LottieAnimation.loadedFrom(url: url), !Task.isCancelled {
                    animationView.animation = animation
                    loaded = true
                }
                guard !Task.isCancelled else { return }
                if loaded {
                    // dotLottie files carry their own loop setting — keep ours.
                    animationView.loopMode = loops ? .loop : .playOnce
                    playback()
                } else {
                    coordinator.onFailure?()
                }
            }
        }
    }

    private func applyPlayback(_ coordinator: Coordinator) {
        guard let animationView = coordinator.animationView, animationView.animation != nil else { return }
        if shouldPlay {
            if !animationView.isAnimationPlaying { animationView.play() }
        } else {
            animationView.stop()
            animationView.currentProgress = 0
        }
    }

    final class Coordinator {
        var animationView: LottieAnimationView?
        var loadedSource: Source?
        var loadTask: Task<Void, Never>?
        var onFailure: (() -> Void)?
    }
}

extension AnixMediaURL {
    /// Lottie JSON or dotLottie URL (animated badges).
    static func isLottie(_ urlString: String) -> Bool {
        let lower = urlString.lowercased()
        let path = lower.split(separator: "?").first.map(String.init) ?? lower
        return path.hasSuffix(".json") || path.hasSuffix(".lottie")
    }
}
