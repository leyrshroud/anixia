import SwiftUI
import UIKit
import AVKit
import AVFoundation

/// Imperative handle that lets SwiftUI controls start/stop Picture in Picture
/// on the `AVPictureInPictureController` owned by `AVPlayerContainerView`.
final class PiPTrigger {
    fileprivate var handler: (() -> Void)?

    init() {}

    /// Starts PiP if inactive, stops it if active.
    func toggle() {
        handler?()
    }
}

/// `UIView` whose backing layer is an `AVPlayerLayer`.
final class PlayerLayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }

    var playerLayer: AVPlayerLayer {
        // swiftlint:disable:next force_cast
        layer as! AVPlayerLayer
    }

    let enhancedView = EnhancedVideoView(frame: .zero)

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        addSubview(enhancedView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        enhancedView.frame = bounds
    }

    var videoGravity: AVLayerVideoGravity {
        get { playerLayer.videoGravity }
        set {
            playerLayer.videoGravity = newValue
            enhancedView.videoGravity = newValue
        }
    }
}

/// Hosts an `AVPlayerLayer` + `AVPictureInPictureController`.
struct AVPlayerContainerView: UIViewRepresentable {
    let player: AVPlayer
    let enhancer: VideoEnhancer
    var videoGravity: AVLayerVideoGravity = .resizeAspect
    let pipTrigger: PiPTrigger
    var onPiPPossibleChange: (Bool) -> Void = { _ in }
    var onPiPActiveChange: (Bool) -> Void = { _ in }

    func makeCoordinator() -> Coordinator {
        Coordinator(enhancer: enhancer, onPossible: onPiPPossibleChange, onActive: onPiPActiveChange)
    }

    func makeUIView(context: Context) -> PlayerLayerView {
        let view = PlayerLayerView()
        view.playerLayer.player = player
        view.videoGravity = videoGravity
        enhancer.attach(view: view.enhancedView)

        if AVPictureInPictureController.isPictureInPictureSupported(),
           let pip = AVPictureInPictureController(playerLayer: view.playerLayer) {
            pip.delegate = context.coordinator
            pip.canStartPictureInPictureAutomaticallyFromInline = true
            context.coordinator.attach(pip)
        } else {
            let report = onPiPPossibleChange
            DispatchQueue.main.async {
                report(false)
            }
        }

        let coordinator = context.coordinator
        pipTrigger.handler = { [weak coordinator] in
            coordinator?.togglePiP()
        }
        return view
    }

    func updateUIView(_ uiView: PlayerLayerView, context: Context) {
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
        if uiView.videoGravity != videoGravity {
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.25)
            uiView.videoGravity = videoGravity
            CATransaction.commit()
        }
        context.coordinator.onPossible = onPiPPossibleChange
        context.coordinator.onActive = onPiPActiveChange
    }

    static func dismantleUIView(_ uiView: PlayerLayerView, coordinator: Coordinator) {
        coordinator.detach()
        coordinator.enhancer.detachView()
        uiView.playerLayer.player = nil
    }

    final class Coordinator: NSObject, AVPictureInPictureControllerDelegate {
        let enhancer: VideoEnhancer
        var onPossible: (Bool) -> Void
        var onActive: (Bool) -> Void

        private var pipController: AVPictureInPictureController?
        private var possibleObservation: NSKeyValueObservation?

        init(
            enhancer: VideoEnhancer,
            onPossible: @escaping (Bool) -> Void,
            onActive: @escaping (Bool) -> Void
        ) {
            self.enhancer = enhancer
            self.onPossible = onPossible
            self.onActive = onActive
        }

        func attach(_ controller: AVPictureInPictureController) {
            pipController = controller
            possibleObservation = controller.observe(
                \.isPictureInPicturePossible,
                options: [.initial, .new]
            ) { [weak self] _, change in
                let possible = change.newValue ?? false
                DispatchQueue.main.async {
                    self?.onPossible(possible)
                }
            }
        }

        func detach() {
            possibleObservation?.invalidate()
            possibleObservation = nil
            pipController?.delegate = nil
            pipController = nil
        }

        func togglePiP() {
            guard let pip = pipController else { return }
            if pip.isPictureInPictureActive {
                pip.stopPictureInPicture()
            } else if pip.isPictureInPicturePossible {
                pip.startPictureInPicture()
            }
        }

        // MARK: AVPictureInPictureControllerDelegate

        func pictureInPictureControllerDidStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
            DispatchQueue.main.async { [weak self] in
                self?.onActive(true)
            }
        }

        func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
            DispatchQueue.main.async { [weak self] in
                self?.onActive(false)
            }
        }

        func pictureInPictureController(
            _ pictureInPictureController: AVPictureInPictureController,
            failedToStartPictureInPictureWithError error: Error
        ) {
            DispatchQueue.main.async { [weak self] in
                self?.onActive(false)
            }
        }

        func pictureInPictureController(
            _ pictureInPictureController: AVPictureInPictureController,
            restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
        ) {
            completionHandler(true)
        }
    }
}

/// AirPlay route picker (`AVRoutePickerView`) for SwiftUI.
struct AirPlayRoutePickerView: UIViewRepresentable {
    var tintColor: UIColor = .white
    var activeTintColor: UIColor = .systemBlue

    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.prioritizesVideoDevices = true
        picker.backgroundColor = .clear
        picker.tintColor = tintColor
        picker.activeTintColor = activeTintColor
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {
        uiView.tintColor = tintColor
        uiView.activeTintColor = activeTintColor
    }
}
